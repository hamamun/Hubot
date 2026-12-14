//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Structure/ZoneBuilder.mqh                     |
//| HuBot Part 2: zone sources, geometry, clustering and round       |
//| numbers (section 2.5; decision D26).                             |
//|                                                                  |
//| The builder only CREATES/REFRESHES zones in the master list      |
//| (CHB_ZoneMemory owns them and merges by the 50% rule). Sources  |
//| that describe a moving fact (prev day, sessions, range edges,    |
//| round levels, clusters) are replaced wholesale when that fact    |
//| changes, so the list never accumulates stale duplicates.         |
//+------------------------------------------------------------------+
#ifndef HUBOT_ZONEBUILDER_MQH
#define HUBOT_ZONEBUILDER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\Structure\SwingDetector.mqh>
#include <HuBot\Structure\PhaseAnalyzer.mqh>
#include <HuBot\Structure\ZoneMemory.mqh>

//+------------------------------------------------------------------+
//| CHB_ZoneBuilder                                                  |
//+------------------------------------------------------------------+
class CHB_ZoneBuilder
  {
private:
   CHB_DataManager       *m_data;
   CHB_InstrumentProfile *m_prof;
   CHB_ParamLibrary      *m_lib;
   CHB_Calibrator        *m_cal;
   CHB_Logger            *m_log;
   CHB_SwingDetector     *m_sw;
   CHB_PhaseAnalyzer     *m_ph;
   CHB_ZoneMemory        *m_zones;

   //--- change trackers ----------------------------------------------
   int    m_lastSwN[HB_TF_COUNT];      // MAIN swing count per TF
   int    m_lastEvN[HB_TF_COUNT];      // MAIN event count per TF
   int    m_lastDaySeen;               // day-of-year of the newest M30 bar
   double m_roundStep;                 // hysteresis state (2.5.4)
   double m_rngH[HB_TF_COUNT];         // last built RANGE band (unchanged = skip)
   double m_rngL[HB_TF_COUNT];

   int Tfi(const ENUM_TIMEFRAMES tf) const
     {
      if(tf == PERIOD_M5)  return(0);
      if(tf == PERIOD_M15) return(1);
      if(tf == PERIOD_M30) return(2);
      return(-1);
     }
   ENUM_TIMEFRAMES TfOf(const int idx) const
     {
      if(idx == 0) return(PERIOD_M5);
      if(idx == 1) return(PERIOD_M15);
      return(PERIOD_M30);
     }
   int TfBit(const ENUM_TIMEFRAMES tf) const
     {
      if(tf == PERIOD_M5)  return(1);
      if(tf == PERIOD_M15) return(2);
      if(tf == PERIOD_M30) return(4);
      return(0);
     }

   //--- thin-source band: t = max(ZoneThicknessRef, 3 x medSpread) --
   double ThinThickness(const int tfIdx) const
     {
      return(MathMax(m_cal.ZoneThickRef(tfIdx), 3.0 * m_cal.MedSpread(tfIdx)));
     }

   //--- swing zone geometry: wick tip to body edge (2.5.2) ----------
   void SwingZoneBounds(const SHB_Swing &s, double &lower, double &upper) const
     {
      if(s.type == HB_SWING_HIGH)
        {
         lower = MathMin(s.bodyEdge, s.price);
         upper = MathMax(s.bodyEdge, s.price);
        }
      else
        {
         lower = MathMin(s.bodyEdge, s.price);
         upper = MathMax(s.bodyEdge, s.price);
        }
      if(upper <= lower)
        upper = lower + m_prof.TickSize();
     }

   //--- drop zones whose sourceMask is EXACTLY this one bit (replace)
   void RemoveExactSource(const int srcBit, const int tfMaskFilter)
     {
      for(int i = m_zones.ZoneCount() - 1; i >= 0; i--)
        {
         SHB_Zone z;
         if(!m_zones.GetZoneByIndex(i, z))
            continue;
         if(z.sourceMask != srcBit)
            continue;
         if(tfMaskFilter != 0 && (z.tfMask & tfMaskFilter) == 0)
            continue;
         m_zones.RemoveByIndex(i);
        }
     }

   //--- SWING_CLUSTER: chain same-price-nearby swing zones (2.5.2) --
   void BuildSwingClusters(const int tfIdx, const datetime t)
     {
      ENUM_TIMEFRAMES tf = TfOf(tfIdx);
      SHB_Params p = m_lib.Get(m_prof.Class(), tf);
      double tol = p.clusterTolFactor * m_cal.ZoneThickRef(tfIdx);
      double maxW = p.zoneMaxWidthLegFrac * m_cal.MedLegAmp(tfIdx);
      if(maxW <= 0)
         maxW = m_cal.MedRange(tfIdx) * p.zoneMaxWidthLegFrac;

      //--- swing zones from the newest swings (accepted + superseded)
      SHB_Swing sw[];
      int n = m_sw.GetSwings(tfIdx, HB_LAYER_MAIN, sw, 60, true);
      if(n < 2)
        {
         RemoveExactSource(HB_SRC_SWING_CLUSTER, TfBit(tf));
         return;
        }
      double lo[];
      double up[];
      int type[];   // +1 high, -1 low
      int m = 0;
      ArrayResize(lo, n);
      ArrayResize(up, n);
      ArrayResize(type, n);
      for(int i = 0; i < n; i++)
        {
         double l, u;
         SwingZoneBounds(sw[i], l, u);
         lo[m] = l;
         up[m] = u;
         type[m] = (sw[i].type == HB_SWING_HIGH) ? 1 : -1;
         m++;
        }
      //--- sort ascending by lower bound (small insertion sort, m <= 60)
      for(int i = 1; i < m; i++)
        {
         double bl = lo[i], bu = up[i]; int bt = type[i];
         int j = i - 1;
         while(j >= 0 && lo[j] > bl)
           {
            lo[j + 1] = lo[j]; up[j + 1] = up[j]; type[j + 1] = type[j];
            j--;
           }
         lo[j + 1] = bl; up[j + 1] = bu; type[j + 1] = bt;
        }

      //--- re-add the current clusters; the 50% merge absorbs them into
      //|  the existing zone (same id, touch memory kept) as they grow
      int i = 0;
      while(i < m)
        {
         //--- chain members whose gap to the chain head is <= tol
         int j = i;
         double cHi = up[i];
         while(j + 1 < m && (lo[j + 1] - cHi) <= tol)
           {
            j++;
            cHi = MathMax(cHi, up[j]);
           }
         if(j == i)
           {
            //--- a lone swing is not a cluster (2.5.1: two or more)
            i++;
            continue;
           }
         //--- emit the chain; when it is wider than maxW the densest
         //|  sub-cluster becomes one zone and the remaining members
         //|  form separate zones (2.5.2), each checked against maxW
         int sFrom[128];
         int sTo[128];
         int sp = 0;
         sFrom[0] = i;
         sTo[0]   = j;
         sp       = 1;
         while(sp > 0)
           {
            sp--;
            int rFrom = sFrom[sp], rTo = sTo[sp];
            if(rTo <= rFrom)
               continue;   // a lone member is not a cluster (2.5.1)
            double rLo = lo[rFrom], rHi = up[rFrom];
            for(int k = rFrom + 1; k <= rTo; k++)
              {
               rLo = MathMin(rLo, lo[k]);
               rHi = MathMax(rHi, up[k]);
              }
            if(maxW > 0 && (rHi - rLo) > maxW)
              {
               //--- densest sub-cluster inside this range (2.5.2)
               int bestA = rFrom, bestB = rFrom, bestCnt = 0;
               for(int a = rFrom; a <= rTo; a++)
                 {
                  int cnt = 0;
                  for(int b = a; b <= rTo; b++)
                    {
                     if(lo[b] - up[a] > maxW)
                        break;
                     cnt++;
                    }
                  if(cnt > bestCnt)
                    {
                     bestCnt = cnt;
                     bestA = a;
                     bestB = a + cnt - 1;   // last member of the window
                    }
                 }
               //--- the sub-cluster's own bounds, capped to max width
               double wLo = lo[bestA], wHi = up[bestA];
               for(int b = bestA + 1; b <= bestB; b++)
                  wHi = MathMax(wHi, up[b]);
               if(wHi - wLo > maxW)
                  wHi = wLo + maxW;
               bool hasH = false, hasL = false;
               for(int k = bestA; k <= bestB; k++)
                 {
                  if(type[k] > 0) hasH = true;
                  else            hasL = true;
                 }
               ENUM_HB_ZONE_ROLE role = (hasH && hasL) ? HB_ROLE_BOTH
                                        : (hasH ? HB_ROLE_RESISTANCE : HB_ROLE_SUPPORT);
               m_zones.AddZone(tf, HB_SRC_SWING_CLUSTER, role, wLo, wHi, t);
               //--- the remaining members form separate zones (2.5.2)
               if(bestA > rFrom)
                 {
                  sFrom[sp] = rFrom;
                  sTo[sp]   = bestA - 1;
                  sp++;
                 }
               if(bestB < rTo)
                 {
                  sFrom[sp] = bestB + 1;
                  sTo[sp]   = rTo;
                  sp++;
                 }
              }
            else
              {
               bool hasH = false, hasL = false;
               for(int k = rFrom; k <= rTo; k++)
                 {
                  if(type[k] > 0) hasH = true;
                  else            hasL = true;
                 }
               ENUM_HB_ZONE_ROLE role = (hasH && hasL) ? HB_ROLE_BOTH
                                        : (hasH ? HB_ROLE_RESISTANCE : HB_ROLE_SUPPORT);
               m_zones.AddZone(tf, HB_SRC_SWING_CLUSTER, role, rLo, rHi, t);
              }
           }
         i = j + 1;
        }
     }

   //--- IMPULSE_ORIGIN: the base behind a qualifying impulse that
   //|  caused a BOS/CHoCH (2.5.1; M30/M15 only) ----------------------
   void CheckImpulseOrigin(const int tfIdx, const int fromEv, const datetime t)
     {
      if(tfIdx == 0)
         return;   // M5 excluded (2.5.1)
      ENUM_TIMEFRAMES tf = TfOf(tfIdx);
      SHB_Params p = m_lib.Get(m_prof.Class(), tf);
      if(p.impulseAmpPct <= 0)
         return;
      double ampMin = m_cal.LegAmpPercentile(tfIdx, p.impulseAmpPct);
      double spdMin = m_cal.LegSpeedPercentile(tfIdx, p.impulseSpeedPct);
      int total = m_ph.EventCount(tfIdx, HB_LAYER_MAIN);
      //--- oldest new event first (GetEventAt: k=0 newest)
      for(int k = total - 1 - fromEv; k >= 0; k--)
        {
         SHB_StructEvent e;
         if(!m_ph.GetEventAt(tfIdx, HB_LAYER_MAIN, k, e))
            continue;
         int dir = 0;
         if(e.type == HB_EVT_BOS_UP || e.type == HB_EVT_CHOCH_UP) dir = +1;
         if(e.type == HB_EVT_BOS_DOWN || e.type == HB_EVT_CHOCH_DOWN) dir = -1;
         if(dir == 0)
            continue;
         //--- newest leg in the event direction
         SHB_Leg legs[];
         int nl = m_sw.GetLegs(tfIdx, HB_LAYER_MAIN, legs, 12);
         int hit = -1;
         for(int i = nl - 1; i >= 0; i--)
            if(legs[i].direction == dir)
              {
               hit = i;
               break;
              }
         if(hit < 0)
            continue;
         if(legs[hit].amplitude < ampMin || legs[hit].speed < spdMin)
            continue;   // not a qualifying impulse (percentile gate)
         //--- the origin swing = the start of that leg
         SHB_Swing sw[];
         int n = m_sw.GetSwings(tfIdx, HB_LAYER_MAIN, sw, 60, true);
         int orgId = legs[hit].startSwingId;
         for(int i = 0; i < n; i++)
           {
            if(sw[i].id != orgId)
               continue;
            double l, u;
            SwingZoneBounds(sw[i], l, u);
            m_zones.AddZone(tf, HB_SRC_IMPULSE_ORIGIN,
                            (sw[i].type == HB_SWING_HIGH) ? HB_ROLE_RESISTANCE : HB_ROLE_SUPPORT,
                            l, u, t);
            break;
           }
        }
     }

   //--- PREV_DAY / PREV_WEEK from closed M30 bars (2.5.1, D29) ------
   void BuildPrevLevels(const int tfIdx, const datetime t)
     {
      if(tfIdx != 2)
         return;   // built on M30 only
      MqlRates r[];
      int want = 1300;   // ~5 weeks of M30 bars
      if(!m_data.GetRates(PERIOD_M30, 1, want, r))
        {
         int have = ArraySize(r);
         if(have < 100)
            return;
         want = have;
        }
      int size = ArraySize(r);
      if(size < 100)
         return;

      //--- day buckets: r is series (0 = newest closed). Walk old->new.
      int dayKey[2000];
      int nDay = 0;
      double dHi[2000];
      double dLo[2000];
      for(int i = size - 1; i >= 0; i--)
        {
         MqlDateTime dt;
         TimeToStruct(r[i].time, dt);
         int key = dt.year * 10000 + dt.mon * 100 + dt.day;
         if(nDay == 0 || dayKey[nDay - 1] != key)
           {
            if(nDay >= 2000)
               break;
            dayKey[nDay] = key;
            dHi[nDay] = r[i].high;
            dLo[nDay] = r[i].low;
            nDay++;
           }
         else
           {
            dHi[nDay - 1] = MathMax(dHi[nDay - 1], r[i].high);
            dLo[nDay - 1] = MathMin(dLo[nDay - 1], r[i].low);
           }
        }
      if(nDay < 3)
         return;
      //--- day nDay-1 = current (incomplete), nDay-2 = previous day
      int prev = nDay - 2;
      if(prev < 1)
         return;
      //--- replace this source family, then add fresh levels
      RemoveExactSource(HB_SRC_PREV_DAY, 4);
      double th = ThinThickness(2);
      m_zones.AddZone(PERIOD_M30, HB_SRC_PREV_DAY, HB_ROLE_RESISTANCE,
                      dHi[prev] - th / 2.0, dHi[prev] + th / 2.0, t);
      m_zones.AddZone(PERIOD_M30, HB_SRC_PREV_DAY, HB_ROLE_SUPPORT,
                      dLo[prev] - th / 2.0, dLo[prev] + th / 2.0, t);

      //--- previous completed WEEK (Monday 00:00 server boundary, D29)
      MqlDateTime ndt;
      TimeToStruct(r[0].time, ndt);
      datetime newest = r[0].time - (datetime)(ndt.hour * 3600 + ndt.min * 60 + ndt.sec);
      int dow = ndt.day_of_week;   // 0 = Sunday ... 6 = Saturday
      int back = (dow == 0) ? 6 : (dow - 1);   // days since Monday
      datetime curWeekStart = newest - (datetime)(back * 86400);
      datetime prevWeekStart = curWeekStart - (datetime)(7 * 86400);
      double wHi = -1e300, wLo = 1e300;
      int wBars = 0;
      for(int i = 0; i < size; i++)
        {
         if(r[i].time >= prevWeekStart && r[i].time < curWeekStart)
           {
            wHi = MathMax(wHi, r[i].high);
            wLo = MathMin(wLo, r[i].low);
            wBars++;
           }
        }
      if(wBars >= 10)
        {
         RemoveExactSource(HB_SRC_PREV_WEEK, 4);
         m_zones.AddZone(PERIOD_M30, HB_SRC_PREV_WEEK, HB_ROLE_RESISTANCE,
                         wHi - th / 2.0, wHi + th / 2.0, t);
         m_zones.AddZone(PERIOD_M30, HB_SRC_PREV_WEEK, HB_ROLE_SUPPORT,
                         wLo - th / 2.0, wLo + th / 2.0, t);
        }
     }

   //--- SESSION: last completed Asia / London / New York (2.5.1) ----
   void BuildSessions(const int tfIdx, const datetime t)
     {
      if(tfIdx != 2)
         return;   // built on M30 only
      MqlRates r[];
      if(!m_data.GetRates(PERIOD_M30, 1, 480, r))   // ~10 days
        {
         if(ArraySize(r) < 50)
            return;
        }
      int size = ArraySize(r);
      if(size < 50)
         return;

      ENUM_HB_SESSION want[3];
      want[0] = HB_SESSION_ASIA;
      want[1] = HB_SESSION_LONDON;
      want[2] = HB_SESSION_NEWYORK;
      double sHi[3];
      double sLo[3];
      bool have[3];
      have[0] = false;
      have[1] = false;
      have[2] = false;
      for(int w = 0; w < 3; w++)
        {
         //--- series walk: skip the OPEN run at the newest end, then the
         //|  next run of this session is the last COMPLETED occurrence
         int i = 0;
         while(i < size && m_prof.GetSession(r[i].time) == want[w])
            i++;                      // open run still forming on bar 0
         if(i >= size)
            continue;                 // only the open run exists
         while(i < size && m_prof.GetSession(r[i].time) != want[w])
            i++;                      // gap between occurrences
         if(i >= size)
            continue;                 // no completed run found
         int firstBar = i;
         while(i < size && m_prof.GetSession(r[i].time) == want[w])
            i++;
         int runEnd = i;              // bars [firstBar, runEnd) = the run
         double hi = -1e300, lo = 1e300;
         for(int k = firstBar; k < runEnd; k++)
           {
            hi = MathMax(hi, r[k].high);
            lo = MathMin(lo, r[k].low);
           }
         if(runEnd > firstBar)
           {
            sHi[w] = hi;
            sLo[w] = lo;
            have[w] = true;
           }
        }
      RemoveExactSource(HB_SRC_SESSION, 4);
      double th = ThinThickness(2);
      for(int w = 0; w < 3; w++)
        {
         if(!have[w])
            continue;
         m_zones.AddZone(PERIOD_M30, HB_SRC_SESSION, HB_ROLE_RESISTANCE,
                         sHi[w] - th / 2.0, sHi[w] + th / 2.0, t);
         m_zones.AddZone(PERIOD_M30, HB_SRC_SESSION, HB_ROLE_SUPPORT,
                         sLo[w] - th / 2.0, sLo[w] + th / 2.0, t);
        }
     }

   //--- RANGE_EDGE: upper and lower boundary of a live RANGE (2.5.1)
   //|  m_rngH/m_rngL remember the last built band so an unchanged range
   //|  does not churn the zone (and lose its touch memory) every bar
   void BuildRangeEdges(const int tfIdx, const datetime t)
     {
      if(tfIdx == 0)
         return;   // M30 and M15 only
      ENUM_TIMEFRAMES tf = TfOf(tfIdx);
      SHB_PhaseInfo info;
      if(!m_ph.GetInfo(tfIdx, HB_LAYER_MAIN, info) || info.phase != HB_PHASE_RANGE)
        {
         RemoveExactSource(HB_SRC_RANGE_EDGE, TfBit(tf));
         m_rngH[tfIdx] = -1;
         m_rngL[tfIdx] = -1;
         return;
        }
      //--- band from the analyzer's stored range (queried via swings)
      SHB_Swing sw[];
      int n = m_sw.GetSwings(tfIdx, HB_LAYER_MAIN, sw, 12, false);
      if(n < 4)
         return;
      double mxH = -1e300, mnL = 1e300;
      for(int i = 0; i < n; i++)
        {
         if(sw[i].type == HB_SWING_HIGH) mxH = MathMax(mxH, sw[i].price);
         else                            mnL = MathMin(mnL, sw[i].price);
        }
      if(mxH <= mnL)
         return;
      double th = ThinThickness(tfIdx);
      if(m_rngH[tfIdx] > 0
         && MathAbs(mxH - m_rngH[tfIdx]) < th / 2.0
         && MathAbs(mnL - m_rngL[tfIdx]) < th / 2.0)
         return;   // band unchanged: keep the zones and their touch memory
      RemoveExactSource(HB_SRC_RANGE_EDGE, TfBit(tf));
      m_zones.AddZone(tf, HB_SRC_RANGE_EDGE, HB_ROLE_RESISTANCE,
                      mxH - th / 2.0, mxH + th / 2.0, t);
      m_zones.AddZone(tf, HB_SRC_RANGE_EDGE, HB_ROLE_SUPPORT,
                      mnL - th / 2.0, mnL + th / 2.0, t);
      m_rngH[tfIdx] = mxH;
      m_rngL[tfIdx] = mnL;
     }

   //--- ROUND: auto step from the median daily range (2.5.4) --------
   void BuildRoundLevels(const int tfIdx, const datetime t)
     {
      if(tfIdx != 2)
         return;
      double medDay = m_cal.MedDailyRange();
      if(medDay <= 0)
         return;
      //--- step = largest {1,2,5}x10^k <= medDay / divisor, with hysteresis
      double target = medDay / (double)HB_ROUND_STEP_DIVISOR;
      double step = 0.0;
      double mag = MathPow(10.0, MathFloor(MathLog10(MathMax(target, 1e-12))));
      double cand[3];
      cand[0] = mag;
      cand[1] = 2.0 * mag;
      cand[2] = 5.0 * mag;
      for(int i = 2; i >= 0; i--)
         if(cand[i] <= target)
           {
            step = cand[i];
            break;
           }
      if(step <= 0)
         step = mag * 0.1;
      //--- hysteresis: keep the old step unless medDay moved by > 2x
      if(m_roundStep > 0
         && medDay <= 2.0 * m_roundStep * HB_ROUND_STEP_DIVISOR
         && medDay >= 0.5 * m_roundStep * HB_ROUND_STEP_DIVISOR)
         step = m_roundStep;
      m_roundStep = step;

      //--- price window: relevance range around the current M30 close
      MqlRates bar[];
      if(!m_data.GetRates(PERIOD_M30, 1, 1, bar))
         return;
      double price = bar[0].close;
      double reach = HB_ZONE_RELEVANCE_LEGS * m_cal.MedLegAmp(2);
      double th = ThinThickness(2);
      double loLevel = MathFloor((price - reach) / step) * step;
      double hiLevel = MathCeil((price + reach) / step) * step;
      double want[200];
      int nWant = 0;
      double lv = loLevel;
      int guard = 0;
      for(; lv <= hiLevel + 1e-9 && guard < 200; lv += step, guard++)
        {
         double v = NormalizeDouble(lv, m_prof.Digits());
         if(MathAbs(v - price) < th)
            continue;   // do not stack a band on top of the current price
         if(nWant < 200)
            want[nWant++] = v;
        }
      //--- drop ROUND-only zones whose level fell out of the relevance set
      for(int i = m_zones.ZoneCount() - 1; i >= 0; i--)
        {
         SHB_Zone z;
         if(!m_zones.GetZoneByIndex(i, z))
            continue;
         if(z.sourceMask != HB_SRC_ROUND)
            continue;
         double c = (z.lower + z.upper) / 2.0;
         bool covered = false;
         for(int j = 0; j < nWant; j++)
            if(MathAbs(c - want[j]) <= th / 2.0)
              {
               covered = true;
               break;
              }
         if(!covered)
            m_zones.RemoveByIndex(i);
        }
      //--- add wanted levels that do not have a ROUND zone yet (ids stable)
      for(int j = 0; j < nWant; j++)
        {
         bool have = false;
         for(int i = 0; i < m_zones.ZoneCount(); i++)
           {
            SHB_Zone z;
            if(!m_zones.GetZoneByIndex(i, z))
               continue;
            if(z.sourceMask != HB_SRC_ROUND)
               continue;
            double c = (z.lower + z.upper) / 2.0;
            if(MathAbs(c - want[j]) <= th / 2.0)
              {
               have = true;
               break;
              }
           }
         if(have)
            continue;
         ENUM_HB_ZONE_ROLE role = (want[j] > price) ? HB_ROLE_RESISTANCE : HB_ROLE_SUPPORT;
         m_zones.AddZone(PERIOD_M30, HB_SRC_ROUND, role,
                         want[j] - th / 2.0, want[j] + th / 2.0, t);
        }
     }

   //--- GAP: opening gap beyond the 90th percentile (M30/M15, classes)
   void BuildGap(const int tfIdx, const int closedShift, const datetime t)
     {
      if(tfIdx == 0)
         return;
      SHB_Params p = m_lib.Get(m_prof.Class(), TfOf(tfIdx));
      if(!p.gapAware)
         return;
      ENUM_TIMEFRAMES tf = TfOf(tfIdx);
      MqlRates r[];
      if(!m_data.GetRates(tf, closedShift, 2, r) || ArraySize(r) < 2)
         return;
      double gap = MathAbs(r[0].open - r[1].close);
      double p90 = m_cal.GapPercentile(tfIdx, 90.0);
      if(p90 <= 0 || gap < p90 || gap <= 0)
         return;   // no new gap; existing gap levels stay until lifecycle
      double gLo = MathMin(r[0].open, r[1].close);
      double gHi = MathMax(r[0].open, r[1].close);
      m_zones.AddZone(tf, HB_SRC_GAP, HB_ROLE_BOTH, gLo, gHi, t);
     }

public:
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log, CHB_SwingDetector *sw,
             CHB_PhaseAnalyzer *ph, CHB_ZoneMemory *zones)
     {
      m_data = data; m_prof = prof; m_lib = lib; m_cal = cal; m_log = log;
      m_sw = sw; m_ph = ph; m_zones = zones;
      for(int i = 0; i < HB_TF_COUNT; i++)
        {
         m_lastSwN[i] = -1;
         m_lastEvN[i] = -1;
        }
      m_lastDaySeen = -1;
      m_roundStep = 0;
      for(int i = 0; i < HB_TF_COUNT; i++)
        {
         m_rngH[i] = -1;
         m_rngL[i] = -1;
        }
      return(m_data != NULL && m_prof != NULL && m_lib != NULL && m_cal != NULL
             && m_log != NULL && m_sw != NULL && m_ph != NULL && m_zones != NULL);
     }

   //--- one closed bar of tfIdx (spec 2.9 step: zone sources) --------
   void OnClosedBar(const int tfIdx, const int closedShift)
     {
      if(tfIdx < 0 || tfIdx >= HB_TF_COUNT || closedShift < 1)
         return;
      ENUM_TIMEFRAMES tf = TfOf(tfIdx);
      MqlRates bar[];
      if(!m_data.GetRates(tf, closedShift, 1, bar))
         return;
      datetime t = bar[0].time;

      //--- 1) swing clusters when a swing was confirmed (2.5.1 trigger)
      int swN = m_sw.SwingCount(tfIdx, HB_LAYER_MAIN);
      if(swN != m_lastSwN[tfIdx])
        {
         m_lastSwN[tfIdx] = swN;
         BuildSwingClusters(tfIdx, t);
        }

      //--- 2) impulse origins when new structure events appeared
      int evN = m_ph.EventCount(tfIdx, HB_LAYER_MAIN);
      if(evN != m_lastEvN[tfIdx])
        {
         int from = m_lastEvN[tfIdx];
         m_lastEvN[tfIdx] = evN;
         if(from < 0)
            from = 0;
         CheckImpulseOrigin(tfIdx, from, t);
        }

      //--- 3) day-driven sources on M30 close: prev day/week, sessions
      if(tfIdx == 2)
        {
         MqlDateTime dt;
         TimeToStruct(bar[0].time, dt);
         int key = dt.year * 10000 + dt.mon * 100 + dt.day;
         if(key != m_lastDaySeen)
           {
            m_lastDaySeen = key;
            BuildPrevLevels(tfIdx, t);
            BuildSessions(tfIdx, t);
           }
         //--- round levels: every M30 close; the step hysteresis (2.5.4)
         //|  keeps it from flipping, the wanted-set keeps touch memory
         BuildRoundLevels(tfIdx, t);
        }

      //--- 4) range edges while a RANGE is live (M30/M15)
      BuildRangeEdges(tfIdx, t);

      //--- 5) gaps (M30/M15, gap-aware classes only)
      BuildGap(tfIdx, closedShift, t);
     }

   double RoundStep() const { return(m_roundStep); }
  };

#endif // HUBOT_ZONEBUILDER_MQH
