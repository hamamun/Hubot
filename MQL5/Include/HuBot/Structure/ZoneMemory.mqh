//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Structure/ZoneMemory.mqh                      |
//| HuBot Part 2: touches, reactions, lifecycle, score, statistics   |
//| and the Location Scorecard (sections 2.5.5, 2.6; decisions D27, |
//| D54).                                                            |
//|                                                                  |
//| One master list for all timeframes (H5). Touch mechanics run on |
//| the zone's ORIGIN timeframe bars, so the per-TF parameters       |
//| (MinSeparationBars, ReactionWindowBars, FlipWindowBars) apply   |
//| exactly as the library defines them.                             |
//+------------------------------------------------------------------+
#ifndef HUBOT_ZONEMEMORY_MQH
#define HUBOT_ZONEMEMORY_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>

//+------------------------------------------------------------------+
//| CHB_ZoneMemory - owns the master zone list (H5).                 |
//+------------------------------------------------------------------+
class CHB_ZoneMemory
  {
private:
   CHB_DataManager       *m_data;
   CHB_InstrumentProfile *m_prof;
   CHB_ParamLibrary      *m_lib;
   CHB_Calibrator        *m_cal;
   CHB_Logger            *m_log;

   SHB_Zone        m_zones[HB_MAX_ZONES_TOTAL];
   int             m_zoneN;
   SHB_Zone        m_arch[HB_MAX_ARCHIVED_ZONES];
   int             m_archN;
   int             m_nextId;

   //--- parallel per-zone mechanics state (index-aligned with m_zones)
   int    m_valid[HB_MAX_ZONES_TOTAL];      // finalized touches (scoring)
   int    m_outBars[HB_MAX_ZONES_TOTAL];    // bars since price was inside
   int    m_brkPending[HB_MAX_ZONES_TOTAL]; // consecutive closes beyond edge (0 = none)
   int    m_brkBars[HB_MAX_ZONES_TOTAL];    // bars since the break candidate started
   double m_preBreak[HB_MAX_ZONES_TOTAL];   // score at the moment of the break
   int    m_reactBars[HB_MAX_ZONES_TOTAL];  // reaction window remaining (-1 = idle)
   double m_reactBest[HB_MAX_ZONES_TOTAL];  // best favorable move so far
   int    m_reactHalf[HB_MAX_ZONES_TOTAL];  // bars to reach half-median-leg (-1 = not yet)
   int    m_reactSlot[HB_MAX_ZONES_TOTAL];   // ring slot of the touch being reacted on
   datetime m_now;                            // current bar time (warm-up replays history)
   int    m_touchActive[HB_MAX_ZONES_TOTAL];// >0 while price is inside the zone
   int    m_entrySide[HB_MAX_ZONES_TOTAL];  // +1 entered from below, -1 from above
   double m_penMax[HB_MAX_ZONES_TOTAL];     // penetration during the active touch
   bool   m_touchSwept[HB_MAX_ZONES_TOTAL]; // wick beyond far edge, closed back inside
   int    m_touchStartBar[HB_MAX_ZONES_TOTAL];
   ENUM_HB_ZONE_CLASS m_pendCls[HB_MAX_ZONES_TOTAL];  // class at touch start (D54)
   int    m_pendSrc[HB_MAX_ZONES_TOTAL];
   int    m_pendTf[HB_MAX_ZONES_TOTAL];

   //--- Location Scorecard (2.6.5)
   SHB_LocationStat m_stat[4];
   bool             m_warned[4];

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

   //--- BreakBuffer of a zone's origin TF (2.4.2 formula, reused)
   double BreakBuffer(const int tfIdx) const
     {
      SHB_Params p = m_lib.Get(m_prof.Class(), TfOf(tfIdx));
      return(MathMax(p.breakMinSpreadMult * m_cal.MedSpread(tfIdx),
                     p.breakLegFrac * m_cal.MedLegAmp(tfIdx)));
     }

   //--- source prior for a FRESH zone (2.10.2 table; max over sources)
   double SourcePrior(const int sourceMask) const
     {
      double best = HB_PRIOR_ROUND;
      if((sourceMask & HB_SRC_IMPULSE_ORIGIN) != 0) best = MathMax(best, HB_PRIOR_IMPULSE);
      if((sourceMask & HB_SRC_PREV_WEEK) != 0)      best = MathMax(best, HB_PRIOR_PREV_WEEK);
      if((sourceMask & HB_SRC_PREV_DAY) != 0)       best = MathMax(best, HB_PRIOR_PREV_DAY);
      if((sourceMask & HB_SRC_SWING_CLUSTER) != 0)  best = MathMax(best, HB_PRIOR_SWING);
      if((sourceMask & HB_SRC_RANGE_EDGE) != 0)     best = MathMax(best, HB_PRIOR_RANGE_EDGE);
      if((sourceMask & HB_SRC_SESSION) != 0)        best = MathMax(best, HB_PRIOR_SESSION);
      if((sourceMask & HB_SRC_GAP) != 0)            best = MathMax(best, HB_PRIOR_GAP);
      if((sourceMask & HB_SRC_ROUND) != 0)          best = MathMax(best, HB_PRIOR_ROUND);
      return(best);
     }

   double ZoneWidth(const SHB_Zone &z) const { return(z.upper - z.lower); }

   //--- overlap share of the NARROWER zone (2.5.3: >= 50% merges)
   double OverlapShare(const SHB_Zone &a, const SHB_Zone &b) const
     {
      double inter = MathMin(a.upper, b.upper) - MathMax(a.lower, b.lower);
      double narrower = MathMin(ZoneWidth(a), ZoneWidth(b));
      if(narrower <= 0.0)
         return(0.0);
      return(inter / narrower);
     }

   int PopCount(int x) const
     {
      int c = 0;
      while(x > 0) { c += x & 1; x >>= 1; }
      return(c);
     }

   int TfMaskCount(const int tfMask) const { return(PopCount(tfMask)); }

   int TfBit(const ENUM_TIMEFRAMES tf) const
     {
      if(tf == PERIOD_M5)  return(1);
      if(tf == PERIOD_M15) return(2);
      if(tf == PERIOD_M30) return(4);
      return(0);
     }

   void RecomputeConfluence(SHB_Zone &z) const
     {
      z.confluence = PopCount(z.sourceMask) + TfMaskCount(z.tfMask) - 1;
     }

   //--- score class from the 0..100 score (2.6.3 cut-offs) -----------
   ENUM_HB_ZONE_CLASS ClassOf(const double score) const
     {
      if(score >= HB_ZCLASS_CUT_MAJOR)  return(HB_ZCLASS_MAJOR);
      if(score >= HB_ZCLASS_CUT_STRONG) return(HB_ZCLASS_STRONG);
      if(score >= HB_ZCLASS_CUT_NORMAL) return(HB_ZCLASS_NORMAL);
      return(HB_ZCLASS_WEAK);
     }

   //--- the score formula (2.6.3) ------------------------------------
   double ScoreZone(const int idx) const
     {
      const SHB_Zone z = m_zones[idx];
      if(z.state == HB_ZONE_BROKEN && !z.flipped)
         return(0.0);   // a BROKEN zone scores 0 for its old role
      SHB_Params p = m_lib.Get(m_prof.Class(), z.tfOrigin);
      int tfIdx = Tfi(z.tfOrigin);
      double barsSinceCreate = (double)((m_now - z.createdTime)
                                        / MathMax(1, PeriodSeconds(z.tfOrigin)));

      double reaction;
      if(m_valid[idx] <= 0)
         reaction = SourcePrior(z.sourceMask);   // FRESH: the source prior
      else
        {
         double wSum = 0, wScore = 0;
         int strong = 0;
         for(int i = 0; i < 8; i++)
           {
            if(i >= z.touchCount && i >= ArraySize(z.touches))
               break;
            if(z.touches[i].time == 0 || z.touches[i].pending)
               continue;
            double barsSince = (double)((m_now - z.touches[i].time)
                                        / MathMax(1, PeriodSeconds(z.tfOrigin)));
            double w = MathPow(0.5, barsSince / (double)MathMax(1, p.recencyHalfLifeBars));
            wSum += w;
            wScore += w * z.touches[i].reactionScore;
            if(z.touches[i].reactionScore >= p.strongReaction)
               strong++;
           }
         double rwMean = (wSum > 0) ? (wScore / wSum) : 0.0;
         reaction = 0.5 * rwMean + 0.5 * MathMin(strong, 3) / 3.0;
        }

      double touches = MathMin((double)m_valid[idx], 4.0) / 4.0;
      if(z.state == HB_ZONE_WEAKENED)
         touches *= 0.5;   // many weak touches are a warning, not a strength

      datetime lastEvent = z.lastTouchTime > 0 ? z.lastTouchTime : z.createdTime;
      double barsSince = (double)((m_now - lastEvent)
                                  / MathMax(1, PeriodSeconds(z.tfOrigin)));
      double recency = MathPow(0.5, barsSince / (double)MathMax(1, p.recencyHalfLifeBars));

      double conf = MathMin((double)(z.confluence - 1), 3.0) / 3.0;
      if(conf < 0) conf = 0;

      double raw = HB_W_REACTION * reaction
                   + HB_W_TOUCHES * touches
                   + HB_W_RECENCY * recency
                   + HB_W_CONFLUENCE * conf
                   + HB_W_TF * p.tfWeightScore;
      return(100.0 * HB_Clamp01(raw));
     }

   void RefreshScore(const int idx)
     {
      m_zones[idx].score = ScoreZone(idx);
      m_zones[idx].scoreClass = ClassOf(m_zones[idx].score);
     }

   //--- archive one zone (2.5.5) -------------------------------------
   void Archive(const int idx, const string reason)
     {
      if(m_archN < HB_MAX_ARCHIVED_ZONES)
        {
         m_arch[m_archN] = m_zones[idx];
         m_archN++;
        }
      else
        {
         //--- full: drop the oldest archived (by createdTime)
         int oldest = 0;
         for(int i = 1; i < m_archN; i++)
            if(m_arch[i].createdTime < m_arch[oldest].createdTime)
               oldest = i;
         m_arch[oldest] = m_zones[idx];
        }
      if(m_log != NULL)
        m_log.Info("ZONE archived id=" + IntegerToString(m_zones[idx].id)
                   + " " + reason
                   + " [" + DoubleToString(m_zones[idx].lower, m_prof.Digits())
                   + ".." + DoubleToString(m_zones[idx].upper, m_prof.Digits()) + "]");
      //--- compact the active list
      for(int i = idx; i < m_zoneN - 1; i++)
        {
         m_zones[i] = m_zones[i + 1];
         m_valid[i] = m_valid[i + 1];
         m_outBars[i] = m_outBars[i + 1];
         m_brkPending[i] = m_brkPending[i + 1];
         m_brkBars[i] = m_brkBars[i + 1];
         m_preBreak[i] = m_preBreak[i + 1];
         m_reactBars[i] = m_reactBars[i + 1];
         m_reactBest[i] = m_reactBest[i + 1];
         m_reactHalf[i] = m_reactHalf[i + 1];
         m_reactSlot[i] = m_reactSlot[i + 1];
         m_touchActive[i] = m_touchActive[i + 1];
         m_entrySide[i] = m_entrySide[i + 1];
         m_penMax[i] = m_penMax[i + 1];
         m_touchSwept[i] = m_touchSwept[i + 1];
         m_touchStartBar[i] = m_touchStartBar[i + 1];
         m_pendCls[i] = m_pendCls[i + 1];
         m_pendSrc[i] = m_pendSrc[i + 1];
         m_pendTf[i] = m_pendTf[i + 1];
        }
      m_zoneN--;
     }

   //--- Location Scorecard bookkeeping (2.6.5) -----------------------
   void RecordOutcome(const int cls, const string outcome)
     {
      if(cls < 0 || cls > 3)
         return;
      m_stat[cls].n++;
      //--- running rates: holdRate/strongRate/breakRate updated per outcome
      double prevHold = m_stat[cls].holdRate;
      double prevStr  = m_stat[cls].strongRate;
      double prevBrk  = m_stat[cls].breakRate;
      int n = m_stat[cls].n;
      m_stat[cls].holdRate = prevHold * (n - 1) / n + (outcome == "BROKE" ? 0.0 : 1.0) / n;
      m_stat[cls].strongRate = prevStr * (n - 1) / n + (outcome == "STRONG_HELD" ? 1.0 : 0.0) / n;
      m_stat[cls].breakRate  = prevBrk * (n - 1) / n + (outcome == "BROKE" ? 1.0 : 0.0) / n;

      //--- safety-only downgrade, never an upgrade (D54)
      bool wasDown = m_stat[cls].downgraded;
      if(n >= HB_SCORECARD_MIN_N && m_stat[cls].holdRate < HB_SCORECARD_MIN_HOLD)
         m_stat[cls].downgraded = true;   // latches: never upgraded automatically (D54)
      if(m_stat[cls].downgraded && !wasDown && m_log != NULL)
        {
         m_warned[cls] = true;
         m_log.Warn("SCORECARD class " + IntegerToString(cls) + " downgraded one level: N="
                    + IntegerToString(n) + " holdRate=" + DoubleToString(m_stat[cls].holdRate, 2)
                    + " < " + DoubleToString(HB_SCORECARD_MIN_HOLD, 2)
                    + " (D54 safety-only; classes are never upgraded automatically)");
        }
     }

public:
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log)
     {
      m_data = data; m_prof = prof; m_lib = lib; m_cal = cal; m_log = log;
      m_zoneN = 0;
      m_archN = 0;
      m_nextId = 1;
      m_now = TimeCurrent();
      for(int i = 0; i < 4; i++)
        {
         m_stat[i].cls = (ENUM_HB_ZONE_CLASS)i;
         m_stat[i].n = 0;
         m_stat[i].holdRate = 0;
         m_stat[i].strongRate = 0;
         m_stat[i].breakRate = 0;
         m_stat[i].downgraded = false;
         m_warned[i] = false;
        }
      return(m_data != NULL && m_prof != NULL && m_lib != NULL && m_cal != NULL && m_log != NULL);
     }

   void InitZoneSlot(SHB_Zone &z)
     {
      z.id = 0;
      z.tfOrigin = PERIOD_M5;
      z.tfMask = 0;
      z.sourceMask = 0;
      z.role = HB_ROLE_SUPPORT;
      z.lower = 0;
      z.upper = 0;
      z.state = HB_ZONE_FRESH;
      z.createdTime = 0;
      z.lastTouchTime = 0;
      z.touchCount = 0;
      z.reactionMean = 0;
      z.penetrationMedian = 0;
      z.penetrationHigh = 0;
      z.confluence = 1;
      z.score = 0;
      z.scoreClass = HB_ZCLASS_WEAK;
      z.flipped = false;
      for(int i = 0; i < 8; i++)
        {
         z.touches[i].time = 0;
         z.touches[i].barsInside = 0;
         z.touches[i].penetrationDepth = 0;
         z.touches[i].swept = false;
         z.touches[i].broke = false;
         z.touches[i].pending = false;
         z.touches[i].reactionAmp = 0;
         z.touches[i].reactionScore = 0;
        }
     }

   void InitMechanics(const int idx)
     {
      m_valid[idx] = 0;
      for(int i = 0; i < 8; i++)
         if(m_zones[idx].touches[i].time != 0 && !m_zones[idx].touches[i].pending)
            m_valid[idx]++;
      m_outBars[idx] = 1000000;
      m_brkPending[idx] = 0;
      m_brkBars[idx] = 0;
      m_preBreak[idx] = 0;
      m_reactBars[idx] = -1;
      m_reactBest[idx] = 0;
      m_reactHalf[idx] = -1;
         m_reactSlot[idx] = -1;
      m_touchActive[idx] = 0;
      m_entrySide[idx] = 0;
      m_penMax[idx] = 0;
      m_touchSwept[idx] = false;
      m_touchStartBar[idx] = 0;
      m_pendCls[idx] = m_zones[idx].scoreClass;
      m_pendSrc[idx] = m_zones[idx].sourceMask;
      m_pendTf[idx] = m_zones[idx].tfMask;
      RefreshScore(idx);
     }


   void SetNow(const datetime t) { m_now = t; }   // replay-safe clock (D30)
   int ZoneCount()    const { return(m_zoneN); }
   int ArchivedCount()const { return(m_archN); }

   string RoleName(const ENUM_HB_ZONE_ROLE r) const
     {
      if(r == HB_ROLE_SUPPORT)    return("SUP");
      if(r == HB_ROLE_RESISTANCE) return("RES");
      return("BOTH");
     }

   //--- merge touch histories, de-duplicated by time, newest 8 kept --
   void ConcatTouches(SHB_Zone &dst, const SHB_Zone &src)
     {
      SHB_ZoneTouch tmp[16];
      int k = 0;
      for(int i = 0; i < 8; i++)
        {
         if(dst.touches[i].time == 0)
            continue;
         bool dup = false;
         for(int j = 0; j < k; j++)
            if(tmp[j].time == dst.touches[i].time) { dup = true; break; }
         if(!dup && k < 16) tmp[k++] = dst.touches[i];
        }
      for(int i = 0; i < 8; i++)
        {
         if(src.touches[i].time == 0)
            continue;
         bool dup = false;
         for(int j = 0; j < k; j++)
            if(tmp[j].time == src.touches[i].time) { dup = true; break; }
         if(!dup && k < 16) tmp[k++] = src.touches[i];
        }
      //--- keep the most recent 8
      int start = (k > 8) ? k - 8 : 0;
      for(int i = 0; i < 8; i++)
         dst.touches[i] = (start + i < k) ? tmp[start + i] : tmp[0];
      for(int i = 0; i < 8; i++)
         if(start + i >= k)
           {
            dst.touches[i].time = 0;
            dst.touches[i].pending = false;
           }
     }

   //+---------------------------------------------------------------+
   //| AddZone: create or MERGE into the master list (2.5.3).        |
   //| Returns the surviving zone id.                                |
   //+---------------------------------------------------------------+
   int AddZone(const ENUM_TIMEFRAMES tfOrigin, const int sourceMask,
               const ENUM_HB_ZONE_ROLE role, const double lower, const double upper,
               const datetime createdTime)
     {
      if(upper <= lower)
         return(-1);
      SHB_Zone nz;
      nz.id           = m_nextId++;
      nz.tfOrigin     = tfOrigin;
      nz.tfMask       = TfBit(tfOrigin);
      nz.sourceMask   = sourceMask;
      nz.role         = role;
      nz.lower        = lower;
      nz.upper        = upper;
      nz.state        = HB_ZONE_FRESH;
      nz.createdTime  = createdTime;
      nz.lastTouchTime = 0;
      nz.touchCount   = 0;
      nz.reactionMean = 0;
      nz.penetrationMedian = 0;
      nz.penetrationHigh = 0;
      nz.confluence   = 1;
      nz.score        = 0;
      nz.scoreClass   = HB_ZCLASS_WEAK;
      nz.flipped      = false;
      for(int i = 0; i < 8; i++)
        {
         nz.touches[i].time = 0;
         nz.touches[i].barsInside = 0;
         nz.touches[i].penetrationDepth = 0;
         nz.touches[i].swept = false;
         nz.touches[i].broke = false;
         nz.touches[i].pending = false;
         nz.touches[i].reactionAmp = 0;
         nz.touches[i].reactionScore = 0;
        }

      //--- merge against existing active zones (overlap >= 50% of the narrower)
      int hit = -1;
      for(int i = 0; i < m_zoneN; i++)
        {
         if(OverlapShare(nz, m_zones[i]) >= 0.5)
           {
            hit = i;
            break;
           }
        }
      if(hit >= 0)
        {
         //--- survivor: higher origin TF; same TF -> lower id (2.5.3)
         bool newSurvives = (Tfi(nz.tfOrigin) > Tfi(m_zones[hit].tfOrigin))
                            || (nz.tfOrigin == m_zones[hit].tfOrigin && nz.id < m_zones[hit].id);
         if(newSurvives)
           {
            //--- absorb the old zone into the new one, then replace it
            SHB_Zone o = m_zones[hit];
            nz.sourceMask |= o.sourceMask;
            nz.tfMask     |= o.tfMask;
            nz.createdTime = MathMin(nz.createdTime, o.createdTime);
            if(nz.tfOrigin == o.tfOrigin)
              {
               double w = MathMax(ZoneWidth(nz), ZoneWidth(o));
               double c = (nz.lower + nz.upper + o.lower + o.upper) / 4.0;
               nz.lower = c - w / 2.0;
               nz.upper = c + w / 2.0;
              }
            // else: keep the new (higher-TF) bounds
            //--- concatenate touches, de-duplicated by time, last 8 win
            ConcatTouches(nz, o);
            m_zones[hit] = nz;
            m_valid[hit] = MathMax(m_valid[hit], 0);
            RefreshScore(hit);
            RecomputeConfluence(m_zones[hit]);
            if(m_log != NULL)
               m_log.Info("ZONE merged into id=" + IntegerToString(m_zones[hit].id)
                          + " sources=" + IntegerToString(m_zones[hit].sourceMask)
                          + " tfMask=" + IntegerToString(m_zones[hit].tfMask));
            return(m_zones[hit].id);
           }
         //--- the old zone survives: absorb nz into it and return - one
         //|  zone in, one zone out (2.5.3); the old walk fell through
         //|  here, re-scanned the same zone and created a duplicate
         SHB_Zone o = m_zones[hit];
         o.sourceMask |= nz.sourceMask;
         o.tfMask     |= nz.tfMask;
         if(Tfi(o.tfOrigin) == Tfi(nz.tfOrigin))
           {
            //--- same timeframe: the UNION of both bounds, limited to the
            //|  maximum width (2.5.3) - keeps touch memory as clusters grow
            double uLo = MathMin(o.lower, nz.lower);
            double uHi = MathMax(o.upper, nz.upper);
            SHB_Params pp = m_lib.Get(m_prof.Class(), o.tfOrigin);
            double maxW = pp.zoneMaxWidthLegFrac * m_cal.MedLegAmp(Tfi(o.tfOrigin));
            if(maxW <= 0)
               maxW = m_cal.MedRange(Tfi(o.tfOrigin)) * pp.zoneMaxWidthLegFrac;
            if(maxW <= 0 || (uHi - uLo) <= maxW)
              {
               o.lower = uLo;
               o.upper = uHi;
              }
            // else: union exceeds the cap - keep the survivor's bounds
           }
         ConcatTouches(o, nz);
         m_zones[hit] = o;
         RecomputeConfluence(m_zones[hit]);
         RefreshScore(hit);
         if(m_log != NULL)
            m_log.Info("ZONE merged into id=" + IntegerToString(m_zones[hit].id)
                       + " sources=" + IntegerToString(m_zones[hit].sourceMask)
                       + " tfMask=" + IntegerToString(m_zones[hit].tfMask));
         return(m_zones[hit].id);
        }

      //--- enforce the per-TF active cap (2.5.5): evict lowest score
      int tfIdx = Tfi(tfOrigin);
      SHB_Params p = m_lib.Get(m_prof.Class(), tfOrigin);
      int cnt = 0;
      for(int i = 0; i < m_zoneN; i++)
         if(m_zones[i].tfOrigin == tfOrigin)
            cnt++;
      if(cnt >= p.maxZones)
        {
         int worst = -1;
         for(int i = 0; i < m_zoneN; i++)
            if(m_zones[i].tfOrigin == tfOrigin
               && (worst < 0 || m_zones[i].score < m_zones[worst].score))
               worst = i;
         if(worst >= 0)
            Archive(worst, "active cap reached (maxZones="
                    + IntegerToString(p.maxZones) + " on " + EnumToString(tfOrigin) + ")");
        }

      if(m_zoneN >= HB_MAX_ZONES_TOTAL)
        {
         m_log.Warn("ZoneMemory: global zone cap reached - new zone rejected");
         return(-1);
        }
      int idx = m_zoneN;
      m_zones[idx] = nz;
      m_valid[idx] = 0;
      m_outBars[idx] = 1000000;      // price has been outside since creation
      m_brkPending[idx] = 0;
      m_brkBars[idx] = 0;
      m_preBreak[idx] = 0;
      m_reactBars[idx] = -1;
      m_reactBest[idx] = 0;
      m_reactHalf[idx] = -1;
         m_reactSlot[idx] = -1;
      m_touchActive[idx] = 0;
      m_entrySide[idx] = 0;
      m_penMax[idx] = 0;
      m_touchSwept[idx] = false;
      m_touchStartBar[idx] = 0;
      m_pendCls[idx] = HB_ZCLASS_WEAK;
      m_pendSrc[idx] = sourceMask;
      m_pendTf[idx] = TfBit(tfOrigin);
      m_zoneN++;
      RefreshScore(idx);
      RecomputeConfluence(m_zones[idx]);
      if(m_log != NULL)
         m_log.Info("ZONE created id=" + IntegerToString(nz.id)
                    + " " + EnumToString(tfOrigin)
                    + " role=" + RoleName(nz.role)
                    + " [" + DoubleToString(nz.lower, m_prof.Digits())
                    + ".." + DoubleToString(nz.upper, m_prof.Digits()) + "]"
                    + " src=" + IntegerToString(nz.sourceMask)
                    + " score=" + DoubleToString(m_zones[idx].score, 1)
                    + " " + TimeToString(createdTime, TIME_DATE | TIME_SECONDS));
      return(nz.id);
     }

   //--- a reaction window ended: score it, maybe TESTED/WEAKENED ----
   void FinalizeReaction(const int idx, const SHB_Params &p, const double medLeg,
                         const ENUM_TIMEFRAMES tf)
     {
      double ampRatio = (medLeg > 0) ? (m_reactBest[idx] / medLeg) : 0.0;
      double refBars = 0.5 * (double)m_cal.MedLegDur(Tfi(tf));   // half median leg duration (2.6.2)
      double barsToHalf = (m_reactHalf[idx] > 0) ? (double)m_reactHalf[idx] : refBars * 2.0;
      double speedFactor = MathMin(refBars / MathMax(1.0, barsToHalf), 1.5) / 1.5;
      double score = HB_Clamp01(0.7 * HB_Clamp01(ampRatio / 1.5) + 0.3 * speedFactor);

      int slot = m_reactSlot[idx];
      if(slot >= 0 && slot < 8)
        {
         //--- store into the ring slot captured when the window opened
         m_zones[idx].touches[slot].reactionAmp = m_reactBest[idx];
         m_zones[idx].touches[slot].reactionScore = score;
         m_zones[idx].touches[slot].pending = false;
         m_valid[idx]++;
         //--- statistics for Part 6 (2.6.4)
         double sum = m_zones[idx].reactionMean * (m_valid[idx] - 1) + score;
         m_zones[idx].reactionMean = sum / m_valid[idx];
         //--- Location Scorecard outcome (2.6.5)
         string outcome = (score >= p.strongReaction) ? "STRONG_HELD"
                          : (score >= p.reactionMinTested) ? "HELD" : "BROKE";
         RecordOutcome((int)m_pendCls[idx], outcome);
         //--- lifecycle on a real reaction (2.5.5)
         if(m_zones[idx].state == HB_ZONE_FRESH && score >= p.reactionMinTested)
           {
            m_zones[idx].state = HB_ZONE_TESTED;
            if(m_log != NULL)
               m_log.Info("ZONE state id=" + IntegerToString(m_zones[idx].id) + " -> TESTED");
           }
         else if(m_zones[idx].state == HB_ZONE_TESTED)
           {
            //--- fading reactions: TESTED -> WEAKENED (2.5.5): the last two
            //|  reactions each below 0.7 x the mean of the earlier ones, or
            //|  4+ touches with the latest below 0.30
            double sc[8];
            int ns = 0;
            int cnt = m_zones[idx].touchCount;
            int j0 = cnt - 8;
            if(j0 < 0)
               j0 = 0;
            for(int j = j0; j < cnt && ns < 8; j++)
              {
               int sl2 = j % 8;
               if(m_zones[idx].touches[sl2].time == 0 || m_zones[idx].touches[sl2].pending)
                  continue;
               sc[ns++] = m_zones[idx].touches[sl2].reactionScore;
              }
            bool fade = false;
            if(ns >= 3)
              {
               double earlier = 0;
               for(int j = 0; j < ns - 2; j++)
                  earlier += sc[j];
               earlier /= (double)(ns - 2);
               if(sc[ns - 1] < 0.7 * earlier && sc[ns - 2] < 0.7 * earlier)
                  fade = true;
              }
            if(ns >= 4 && sc[ns - 1] < 0.30)
               fade = true;
            if(fade)
              {
               m_zones[idx].state = HB_ZONE_WEAKENED;
               if(m_log != NULL)
                  m_log.Info("ZONE state id=" + IntegerToString(m_zones[idx].id) + " -> WEAKENED");
              }
           }
         //--- flip check: retest from the other side that holds (2.5.5)
         if(m_zones[idx].state == HB_ZONE_BROKEN && m_brkBars[idx] <= p.flipWindowBars
            && score >= p.reactionMinTested)
           {
            m_zones[idx].flipped = true;
            m_zones[idx].state = HB_ZONE_FLIPPED;
            m_zones[idx].role = (m_zones[idx].role == HB_ROLE_SUPPORT) ? HB_ROLE_RESISTANCE
                                : (m_zones[idx].role == HB_ROLE_RESISTANCE ? HB_ROLE_SUPPORT
                                                                           : m_zones[idx].role);
            m_zones[idx].score = m_preBreak[idx] * 0.6;   // 60% of the pre-break value
            m_zones[idx].scoreClass = ClassOf(m_zones[idx].score);
            if(m_log != NULL)
               m_log.Info("ZONE state id=" + IntegerToString(m_zones[idx].id)
                          + " -> FLIPPED role=" + RoleName(m_zones[idx].role));
           }
        }
      m_reactBars[idx] = -1;
      m_reactBest[idx] = 0;
      m_reactHalf[idx] = -1;
         m_reactSlot[idx] = -1;
      RefreshScore(idx);
     }

   //--- a touch ended: maybe start the reaction window (2.6.2) ------
   void CloseTouch(const int idx, const SHB_Params &p, const double medLeg,
                   const ENUM_TIMEFRAMES tf, const datetime t, const double cl, const double buf)
     {
      int slot = (m_zones[idx].touchCount - 1) % 8;
      if(slot < 0)
         slot = 0;
      m_zones[idx].touches[slot].time = m_zones[idx].lastTouchTime;
      m_zones[idx].touches[slot].barsInside = m_touchActive[idx];
      m_zones[idx].touches[slot].penetrationDepth = m_penMax[idx];
      m_zones[idx].touches[slot].swept = m_touchSwept[idx];
      m_zones[idx].touches[slot].broke = (m_entrySide[idx] > 0)
                                          ? (cl >= m_zones[idx].upper + buf)
                                          : (cl <= m_zones[idx].lower - buf);
      m_zones[idx].touches[slot].pending = true;   // reaction not measured yet

      //--- penetration statistics for Part 6 (2.6.4)
      if(m_penMax[idx] > 0)
        {
         int tfIdx = Tfi(tf);
         m_cal.AddPenetration(tfIdx, m_penMax[idx]);
        }

      //--- zone-level penetration stats over its stored touches (D27,
      //|  2.6.4): median and p75 high - the same percentile the
      //|  calibrator uses for the timeframe-wide high
      double pen[8];
      int np = 0;
      for(int j = 0; j < 8; j++)
         if(m_zones[idx].touches[j].time > 0)
            pen[np++] = m_zones[idx].touches[j].penetrationDepth;
      if(np > 0)
        {
         for(int a = 1; a < np; a++)
           {
            double v = pen[a];
            int b = a - 1;
            while(b >= 0 && pen[b] > v)
              {
               pen[b + 1] = pen[b];
               b--;
              }
            pen[b + 1] = v;
           }
         if(np % 2 == 1)
            m_zones[idx].penetrationMedian = pen[np / 2];
         else
            m_zones[idx].penetrationMedian = 0.5 * (pen[np / 2 - 1] + pen[np / 2]);
         int hiPen = (int)MathCeil(0.75 * (double)np) - 1;
         if(hiPen < 0)
            hiPen = 0;
         if(hiPen > np - 1)
            hiPen = np - 1;
         m_zones[idx].penetrationHigh = pen[hiPen];
        }

      //--- exited on the same side it entered = rejection -> measure the
      //|  reaction over the next ReactionWindowBars (no look-ahead)
      bool rejection = (m_entrySide[idx] > 0 && cl < m_zones[idx].lower)
                       || (m_entrySide[idx] < 0 && cl > m_zones[idx].upper);
      m_touchActive[idx] = 0;
      m_outBars[idx] = 0;
      if(rejection)
        {
         m_reactSlot[idx] = slot;
         m_reactBars[idx] = p.reactionWindowBars;
         m_reactBest[idx] = 0;
         m_reactHalf[idx] = -1;
        }
      else
        {
         //--- not a rejection: record the touch with a zero reaction
         m_zones[idx].touches[slot].reactionAmp = 0;
         m_zones[idx].touches[slot].reactionScore = 0;
         m_zones[idx].touches[slot].pending = false;
         m_valid[idx]++;
         RefreshScore(idx);
        }
     }

   //--- Location Scorecard (2.6.5) -----------------------------------
   ENUM_HB_ZONE_CLASS GetEffectiveClass(const SHB_Zone &z, bool &downgraded) const
     {
      int c = (int)z.scoreClass;
      downgraded = false;
      if(c < 0 || c > 3)
         return(z.scoreClass);
      if(!m_stat[c].downgraded)
         return(z.scoreClass);
      downgraded = true;
      if(c == (int)HB_ZCLASS_MAJOR) return(HB_ZCLASS_STRONG);
      if(c == (int)HB_ZCLASS_STRONG) return(HB_ZCLASS_NORMAL);
      return(z.scoreClass);   // NORMAL stays a downgraded NORMAL (SOFT), WEAK stays WEAK
     }

   //+---------------------------------------------------------------+
   //| One closed bar of the ORIGIN timeframe this zone belongs to.  |
   //| Touches, reactions, breaks, flips, archives, scores (2.5-2.6).|
   //+---------------------------------------------------------------+
   void OnClosedBar(const int tfIdx, const int closedShift)
     {
      if(tfIdx < 0 || tfIdx >= HB_TF_COUNT)
         return;
      ENUM_TIMEFRAMES tf = TfOf(tfIdx);
      MqlRates bar[];
      if(!m_data.GetRates(tf, closedShift, 1, bar))
         return;
      double hi = bar[0].high, lo = bar[0].low, cl = bar[0].close;
      datetime t = bar[0].time;
      SHB_Params p = m_lib.Get(m_prof.Class(), tf);
      double buf = BreakBuffer(tfIdx);
      double medLeg = m_cal.MedLegAmp(tfIdx);
      double price = cl;
      double relevance = HB_ZONE_RELEVANCE_LEGS * m_cal.MedLegAmp(2);

      for(int i = m_zoneN - 1; i >= 0; i--)
        {
         if(m_zones[i].tfOrigin != tf)
            continue;   // mechanics run on the zone's own timeframe
         bool near = (MathAbs(price - (m_zones[i].lower + m_zones[i].upper) / 2.0)
                      <= relevance + ZoneWidth(m_zones[i]));

         //--- reaction window countdown (2.6.2) ----------------------
         if(m_reactBars[i] >= 0)
           {
            m_reactBars[i]--;
            double fav = (m_zones[i].role == HB_ROLE_RESISTANCE)
                         ? (m_zones[i].upper - lo)      // fell away below the zone
                         : (hi - m_zones[i].lower);     // rose away above the zone
            if(m_zones[i].role == HB_ROLE_BOTH)
               fav = MathMax(m_zones[i].upper - lo, hi - m_zones[i].lower);
            if(fav > m_reactBest[i])
               m_reactBest[i] = fav;
            if(m_reactHalf[i] < 0 && fav >= 0.5 * medLeg)
               m_reactHalf[i] = p.reactionWindowBars - m_reactBars[i];
            if(m_reactBars[i] <= 0)
              {
               FinalizeReaction(i, p, medLeg, tf);
              }
           }

         //--- touch tracking (2.6.1) ---------------------------------
         bool inside = (hi >= m_zones[i].lower && lo <= m_zones[i].upper);
         if(m_touchActive[i] > 0)
           {
            if(inside)
              {
               m_touchActive[i]++;
               //--- penetration beyond the FAR edge (entry side opposite)
               double pen = 0;
               if(m_entrySide[i] > 0)   // entered from below -> far edge is the top
                  pen = MathMax(0.0, hi - m_zones[i].upper);
               else                     // entered from above -> far edge is the bottom
                  pen = MathMax(0.0, m_zones[i].lower - lo);
               if(pen > m_penMax[i])
                  m_penMax[i] = pen;
               if(m_entrySide[i] > 0 ? (hi > m_zones[i].upper && cl <= m_zones[i].upper)
                                     : (lo < m_zones[i].lower && cl >= m_zones[i].lower))
                  m_touchSwept[i] = true;   // wick beyond the FAR edge, close back (2.6.1)
              }
            else
              {
               CloseTouch(i, p, medLeg, tf, t, cl, buf);
              }
           }
         else if(inside)
           {
            if(m_outBars[i] >= p.minSeparationBars)
              {
               //--- new touch starts
               m_touchActive[i] = 1;
               m_touchStartBar[i] = closedShift;
               m_penMax[i] = 0;
               m_touchSwept[i] = false;
               m_entrySide[i] = (cl >= (m_zones[i].lower + m_zones[i].upper) / 2.0) ? -1 : 1;
               //--- the start bar belongs to the touch too: its wick beyond
               //|  the far edge counts toward penetration and sweep (2.6.1)
               double pen0 = 0;
               if(m_entrySide[i] > 0)   // entered from below -> far edge is the top
                  pen0 = MathMax(0.0, hi - m_zones[i].upper);
               else                     // entered from above -> far edge is the bottom
                  pen0 = MathMax(0.0, m_zones[i].lower - lo);
               m_penMax[i] = pen0;
               if(m_entrySide[i] > 0 ? (hi > m_zones[i].upper && cl <= m_zones[i].upper)
                                     : (lo < m_zones[i].lower && cl >= m_zones[i].lower))
                  m_touchSwept[i] = true;
               //--- capture class/source at touch start (D54)
               bool down = false;
               m_pendCls[i] = GetEffectiveClass(m_zones[i], down);
               m_pendSrc[i] = m_zones[i].sourceMask;
               m_pendTf[i] = m_zones[i].tfMask;
               m_zones[i].lastTouchTime = t;
               m_zones[i].touchCount++;
               if(m_log != NULL)
                  m_log.Debug("ZONETOUCH start id=" + IntegerToString(m_zones[i].id)
                              + " " + TimeToString(t, TIME_DATE | TIME_SECONDS));
              }
           }
         else
            m_outBars[i]++;

         //--- break machinery (2.5.5 BROKEN) -------------------------
         if(m_zones[i].state == HB_ZONE_FRESH || m_zones[i].state == HB_ZONE_TESTED
            || m_zones[i].state == HB_ZONE_WEAKENED)
           {
            bool beyond = false;
            if(m_zones[i].role == HB_ROLE_SUPPORT || m_zones[i].role == HB_ROLE_BOTH)
               if(cl <= m_zones[i].lower - buf && cl < m_zones[i].lower)
                  beyond = true;
            if(m_zones[i].role == HB_ROLE_RESISTANCE || m_zones[i].role == HB_ROLE_BOTH)
               if(cl >= m_zones[i].upper + buf && cl > m_zones[i].upper)
                  beyond = true;
            if(beyond)
              {
               if(m_brkPending[i] == 0)
                  m_brkBars[i] = 0;
               m_brkPending[i]++;
               m_brkBars[i]++;
               if(m_brkPending[i] >= 1 + p.breakConfirmBars)
                 {
                  //--- confirmed break: the far side was accepted
                  m_zones[i].state = HB_ZONE_BROKEN;
                  m_preBreak[i] = m_zones[i].score;
                  m_brkPending[i] = 0;
                  if(m_log != NULL)
                     m_log.Info("ZONE state id=" + IntegerToString(m_zones[i].id)
                                + " -> BROKEN close=" + DoubleToString(cl, m_prof.Digits())
                                + " edge=" + DoubleToString(m_zones[i].role == HB_ROLE_SUPPORT
                                                            ? m_zones[i].lower : m_zones[i].upper,
                                                            m_prof.Digits()));
                 }
              }
            else
               m_brkPending[i] = 0;   // came back: failed break = sweep, not a break
           }
         else if(m_zones[i].state == HB_ZONE_BROKEN)
           {
            m_brkBars[i]++;
            //--- archive: BROKEN without a flip for ArchiveAfterBars
            if(!m_zones[i].flipped && m_brkBars[i] > 10 * p.flipWindowBars)
              {
               Archive(i, "broken without flip");
               continue;
              }
           }

         //--- archive rules (2.5.5): low score for long, OR far away and
         //|  untouched for 3 half-lives (the distance condition is per spec)
         if(m_zones[i].state != HB_ZONE_BROKEN)
           {
            double barsSinceTouch = (double)((m_now - MathMax(m_zones[i].lastTouchTime,
                                             m_zones[i].createdTime))
                                             / MathMax(1, PeriodSeconds(tf)));
            if(m_zones[i].score < HB_ARCHIVE_FLOOR_SCORE
               && barsSinceTouch > (double)p.recencyHalfLifeBars)
              {
               Archive(i, "score below floor for a half-life");
               continue;
              }
            if(near == false && barsSinceTouch > 3.0 * p.recencyHalfLifeBars)
              {
               Archive(i, "far away and untouched for 3 half-lives");
               continue;
              }
           }

         //--- refresh the score when the zone is alive ---------------
         if(near && m_reactBars[i] < 0)
            RefreshScore(i);
        }
     }

   //+---------------------------------------------------------------+
   //| Queries (spec 2.9, served through CHB_StructureEngine).       |
   //+---------------------------------------------------------------+
   int GetZones(const double fromPrice, const double toPrice, const double minScore,
                SHB_Zone &out[]) const
     {
      int zoneCount = m_zoneN;
      if(zoneCount < 0)
         zoneCount = 0;
      if(zoneCount > HB_MAX_ZONES_TOTAL)
         zoneCount = HB_MAX_ZONES_TOTAL;

      // Static output arrays cannot be resized. Respect their declared capacity;
      // dynamic arrays are sized to the active-zone count before copying.
      const bool dynamicOut = ArrayIsDynamic(out);
      int outCapacity = ArraySize(out);
      if(dynamicOut)
        {
         int resized = ArrayResize(out, zoneCount);
         outCapacity = (resized >= 0) ? resized : ArraySize(out);
        }

      int k = 0;
      for(int i = 0; i < zoneCount && k < outCapacity; i++)
        {
         if(m_zones[i].score < minScore)
            continue;
         if(m_zones[i].upper < fromPrice || m_zones[i].lower > toPrice)
            continue;
         out[k++] = m_zones[i];
        }
      if(dynamicOut)
         ArrayResize(out, k);
      return(k);
     }

   bool GetZoneById(const int id, SHB_Zone &out) const
     {
      for(int i = 0; i < m_zoneN; i++)
         if(m_zones[i].id == id)
           {
            out = m_zones[i];
            return(true);
           }
      return(false);
     }

   bool GetZoneByIndex(const int i, SHB_Zone &out) const
     {
      if(i < 0 || i >= m_zoneN)
         return(false);
      out = m_zones[i];
      return(true);
     }

   //--- silent removal (source refresh): no archive entry - a replaced
   //|  prev-day/session level is not an analog worth keeping (2.5.5)
   void RemoveByIndex(const int idx)
     {
      if(idx < 0 || idx >= m_zoneN)
         return;
      for(int i = idx; i < m_zoneN - 1; i++)
        {
         m_zones[i] = m_zones[i + 1];
         m_valid[i] = m_valid[i + 1];
         m_outBars[i] = m_outBars[i + 1];
         m_brkPending[i] = m_brkPending[i + 1];
         m_brkBars[i] = m_brkBars[i + 1];
         m_preBreak[i] = m_preBreak[i + 1];
         m_reactBars[i] = m_reactBars[i + 1];
         m_reactBest[i] = m_reactBest[i + 1];
         m_reactHalf[i] = m_reactHalf[i + 1];
         m_reactSlot[i] = m_reactSlot[i + 1];
         m_touchActive[i] = m_touchActive[i + 1];
         m_entrySide[i] = m_entrySide[i + 1];
         m_penMax[i] = m_penMax[i + 1];
         m_touchSwept[i] = m_touchSwept[i + 1];
         m_touchStartBar[i] = m_touchStartBar[i + 1];
         m_pendCls[i] = m_pendCls[i + 1];
         m_pendSrc[i] = m_pendSrc[i + 1];
         m_pendTf[i] = m_pendTf[i + 1];
        }
      m_zoneN--;
     }

   bool GetZoneAtPrice(const double price, const double tolerance, SHB_Zone &out) const
     {
      int best = -1;
      double bestDist = 1e300;
      for(int i = 0; i < m_zoneN; i++)
        {
         if(price >= m_zones[i].lower - tolerance && price <= m_zones[i].upper + tolerance)
           {
            double d = 0;
            if(price < m_zones[i].lower) d = m_zones[i].lower - price;
            else if(price > m_zones[i].upper) d = price - m_zones[i].upper;
            if(d < bestDist)
              {
               bestDist = d;
               best = i;
              }
           }
        }
      if(best < 0)
         return(false);
      out = m_zones[best];
      return(true);
     }

   bool GetNearestZone(const double price, const int roleWanted, const double minScore,
                       SHB_Zone &out) const
     {
      int best = -1;
      double bestDist = 1e300;
      for(int i = 0; i < m_zoneN; i++)
        {
         if(m_zones[i].score < minScore)
            continue;
         //--- roleWanted: +1 support below price, -1 resistance above price
         if(roleWanted > 0 && m_zones[i].lower >= price)
            continue;
         if(roleWanted < 0 && m_zones[i].upper <= price)
            continue;
         double d = MathAbs(price - (m_zones[i].lower + m_zones[i].upper) / 2.0);
         if(d < bestDist)
           {
            bestDist = d;
            best = i;
           }
        }
      if(best < 0)
         return(false);
      out = m_zones[best];
      return(true);
     }

   //--- the next zone price will meet going `direction` (+1/-1) ------
   bool GetNextObstacle(const double entry, const int direction, const double minScore,
                        SHB_Zone &out) const
     {
      int best = -1;
      double bestDist = 1e300;
      for(int i = 0; i < m_zoneN; i++)
        {
         if(m_zones[i].score < minScore)
            continue;
         double edge = (direction > 0) ? m_zones[i].lower : m_zones[i].upper;
         double d = (direction > 0) ? (edge - entry) : (entry - edge);
         if(d <= 0)
            continue;   // already beyond
         if(d < bestDist)
           {
            bestDist = d;
            best = i;
           }
        }
      if(best < 0)
         return(false);
      out = m_zones[best];
      return(true);
     }

   //--- H2: qualified zone = effective class NORMAL+ AND origin M30/M15
   bool IsAtQualifiedZone(const double price) const
     {
      SHB_Zone z;
      if(!GetZoneAtPrice(price, 0.0, z))
         return(false);
      bool down = false;
      ENUM_HB_ZONE_CLASS eff = GetEffectiveClass(z, down);
      if((int)eff < (int)HB_ZCLASS_NORMAL)
         return(false);
      //--- origin from M30/M15 or a merged zone that includes them
      if((z.tfMask & 4) != 0 || (z.tfMask & 2) != 0)
         return(true);
      return(false);
     }

   bool GetLocationStats(const ENUM_HB_ZONE_CLASS cls, SHB_LocationStat &out) const
     {
      int c = (int)cls;
      if(c < 0 || c > 3)
         return(false);
      out = m_stat[c];
      return(true);
     }

   void LogScorecard() const
     {
      if(m_log == NULL)
         return;
      string names[4] = {"WEAK", "NORMAL", "STRONG", "MAJOR"};
      for(int c = 0; c < 4; c++)
        {
         m_log.Info("SCORECARD " + names[c]
                    + " N=" + IntegerToString(m_stat[c].n)
                    + " hold=" + DoubleToString(m_stat[c].holdRate, 2)
                    + " strong=" + DoubleToString(m_stat[c].strongRate, 2)
                    + " break=" + DoubleToString(m_stat[c].breakRate, 2)
                    + (m_stat[c].downgraded ? " DOWNGRADED" : ""));
        }
     }

   //--- persistence (M): zones with touches and scorecard -----------
   bool SaveState(const int handle) const
     {
      if(handle == INVALID_HANDLE)
         return(false);
      FileWriteString(handle, "zone.version=1\n");
      FileWriteString(handle, "zone.count=" + IntegerToString(m_zoneN) + "\n");
      for(int i = 0; i < m_zoneN; i++)
        {
         const SHB_Zone z = m_zones[i];
         string pre = "zone." + IntegerToString(i) + ".";
         FileWriteString(handle, pre + "id=" + IntegerToString(z.id) + "\n");
         FileWriteString(handle, pre + "tf=" + IntegerToString((int)z.tfOrigin) + "\n");
         FileWriteString(handle, pre + "tfMask=" + IntegerToString(z.tfMask) + "\n");
         FileWriteString(handle, pre + "src=" + IntegerToString(z.sourceMask) + "\n");
         FileWriteString(handle, pre + "role=" + IntegerToString((int)z.role) + "\n");
         FileWriteString(handle, pre + "lower=" + DoubleToString(z.lower, 10) + "\n");
         FileWriteString(handle, pre + "upper=" + DoubleToString(z.upper, 10) + "\n");
         FileWriteString(handle, pre + "state=" + IntegerToString((int)z.state) + "\n");
         FileWriteString(handle, pre + "created=" + IntegerToString((long)z.createdTime) + "\n");
         FileWriteString(handle, pre + "lastTouch=" + IntegerToString((long)z.lastTouchTime) + "\n");
         FileWriteString(handle, pre + "touchCount=" + IntegerToString(z.touchCount) + "\n");
         FileWriteString(handle, pre + "valid=" + IntegerToString(m_valid[i]) + "\n");
         FileWriteString(handle, pre + "reactionMean=" + DoubleToString(z.reactionMean, 10) + "\n");
         FileWriteString(handle, pre + "penMed=" + DoubleToString(z.penetrationMedian, 10) + "\n");
         FileWriteString(handle, pre + "penHigh=" + DoubleToString(z.penetrationHigh, 10) + "\n");
         FileWriteString(handle, pre + "confluence=" + IntegerToString(z.confluence) + "\n");
         FileWriteString(handle, pre + "score=" + DoubleToString(z.score, 6) + "\n");
         FileWriteString(handle, pre + "cls=" + IntegerToString((int)z.scoreClass) + "\n");
         FileWriteString(handle, pre + "flipped=" + (z.flipped ? "1" : "0") + "\n");
         for(int j = 0; j < 8; j++)
           {
            if(z.touches[j].time == 0)
               continue;
            string tp = pre + "touch." + IntegerToString(j) + ".";
            FileWriteString(handle, tp + "time=" + IntegerToString((long)z.touches[j].time) + "\n");
            FileWriteString(handle, tp + "bars=" + IntegerToString(z.touches[j].barsInside) + "\n");
            FileWriteString(handle, tp + "pen=" + DoubleToString(z.touches[j].penetrationDepth, 10) + "\n");
            FileWriteString(handle, tp + "swept=" + (z.touches[j].swept ? "1" : "0") + "\n");
            FileWriteString(handle, tp + "broke=" + (z.touches[j].broke ? "1" : "0") + "\n");
            FileWriteString(handle, tp + "react=" + DoubleToString(z.touches[j].reactionAmp, 10) + "\n");
            FileWriteString(handle, tp + "score=" + DoubleToString(z.touches[j].reactionScore, 10) + "\n");
           }
        }
      for(int c = 0; c < 4; c++)
        {
         string pre = "sc." + IntegerToString(c) + ".";
         FileWriteString(handle, pre + "n=" + IntegerToString(m_stat[c].n) + "\n");
         FileWriteString(handle, pre + "hold=" + DoubleToString(m_stat[c].holdRate, 10) + "\n");
         FileWriteString(handle, pre + "strong=" + DoubleToString(m_stat[c].strongRate, 10) + "\n");
         FileWriteString(handle, pre + "break=" + DoubleToString(m_stat[c].breakRate, 10) + "\n");
         FileWriteString(handle, pre + "down=" + (m_stat[c].downgraded ? "1" : "0") + "\n");
        }
      FileFlush(handle);
      return(true);
     }

   //--- load: zones are restored AFTER warm-up, then deduplicated by
   //|  the engine's 80% overlap merge (2.11)
   bool LoadState(const int handle, bool &foundFile)
     {
      foundFile = false;
      if(handle == INVALID_HANDLE)
         return(true);
      //--- read into a temp list first (the engine merges afterwards)
      SHB_Zone tmp[HB_MAX_ZONES_TOTAL];
      int tmpValid[HB_MAX_ZONES_TOTAL];
      int tmpN = 0;
      int tmpId[HB_MAX_ZONES_TOTAL];
      int scN[4];
      double scH[4], scS[4], scB[4];
      bool scD[4];
      for(int c = 0; c < 4; c++) { scN[c] = 0; scH[c] = 0; scS[c] = 0; scB[c] = 0; scD[c] = false; }

      int cur = -1;
      int curTouch = -1;
      while(!FileIsEnding(handle))
        {
         string line = FileReadString(handle);
         if(StringLen(line) == 0)
            continue;
         int eq = StringFind(line, "=");
         if(eq <= 0)
            continue;
         string key = StringSubstr(line, 0, eq);
         string val = StringSubstr(line, eq + 1);
         if(key == "zone.count")
           {
            foundFile = true;
            continue;
           }
         if(StringFind(key, "zone.") == 0 && StringFind(key, "touch.") < 0)
           {
            int dot1 = StringFind(key, ".");
            int dot2 = StringFind(key, ".", dot1 + 1);
            string idxS = StringSubstr(key, dot1 + 1, dot2 - dot1 - 1);
            string field = StringSubstr(key, dot2 + 1);
            int ix = (int)StringToInteger(idxS);
            if(field == "id" && ix == tmpN)
              {
               tmpN++;
               cur = tmpN - 1;
               tmpValid[cur] = 0;
               InitZoneSlot(tmp[cur]);
               tmpId[cur] = (int)StringToInteger(val);
               continue;
              }
            if(cur < 0)
               continue;
            if(field == "tf")       tmp[cur].tfOrigin = (ENUM_TIMEFRAMES)(int)StringToInteger(val);
            else if(field == "tfMask") tmp[cur].tfMask = (int)StringToInteger(val);
            else if(field == "src")    tmp[cur].sourceMask = (int)StringToInteger(val);
            else if(field == "role")   tmp[cur].role = (ENUM_HB_ZONE_ROLE)(int)StringToInteger(val);
            else if(field == "lower")  tmp[cur].lower = StringToDouble(val);
            else if(field == "upper")  tmp[cur].upper = StringToDouble(val);
            else if(field == "state")  tmp[cur].state = (ENUM_HB_ZONE_STATE)(int)StringToInteger(val);
            else if(field == "created")tmp[cur].createdTime = (datetime)StringToInteger(val);
            else if(field == "lastTouch") tmp[cur].lastTouchTime = (datetime)StringToInteger(val);
            else if(field == "touchCount") tmp[cur].touchCount = (int)StringToInteger(val);
            else if(field == "valid")  tmpValid[cur] = (int)StringToInteger(val);
            else if(field == "reactionMean") tmp[cur].reactionMean = StringToDouble(val);
            else if(field == "penMed") tmp[cur].penetrationMedian = StringToDouble(val);
            else if(field == "penHigh")tmp[cur].penetrationHigh = StringToDouble(val);
            else if(field == "confluence") tmp[cur].confluence = (int)StringToInteger(val);
            else if(field == "score")  tmp[cur].score = StringToDouble(val);
            else if(field == "cls")    tmp[cur].scoreClass = (ENUM_HB_ZONE_CLASS)(int)StringToInteger(val);
            else if(field == "flipped")tmp[cur].flipped = (StringToInteger(val) != 0);
            continue;
           }
         if(StringFind(key, "touch.") >= 0 && cur >= 0)
           {
            //--- zone.i.touch.j.field
            int p1 = StringFind(key, ".");
            int p2 = StringFind(key, ".", p1 + 1);
            int p3 = StringFind(key, ".", p2 + 1);
            int p4 = StringFind(key, ".", p3 + 1);
            int j = (int)StringToInteger(StringSubstr(key, p3 + 1, p4 - p3 - 1));
            string field = StringSubstr(key, p4 + 1);
            if(j < 0 || j > 7)
               continue;
            if(field == "time")   tmp[cur].touches[j].time = (datetime)StringToInteger(val);
            else if(field == "bars") tmp[cur].touches[j].barsInside = (int)StringToInteger(val);
            else if(field == "pen")  tmp[cur].touches[j].penetrationDepth = StringToDouble(val);
            else if(field == "swept")tmp[cur].touches[j].swept = (StringToInteger(val) != 0);
            else if(field == "broke")tmp[cur].touches[j].broke = (StringToInteger(val) != 0);
            else if(field == "react")tmp[cur].touches[j].reactionAmp = StringToDouble(val);
            else if(field == "score")tmp[cur].touches[j].reactionScore = StringToDouble(val);
            continue;
           }
         if(StringFind(key, "sc.") == 0)
           {
            int q1 = StringFind(key, ".");
            int q2 = StringFind(key, ".", q1 + 1);
            int c = (int)StringToInteger(StringSubstr(key, q1 + 1, q2 - q1 - 1));
            if(c < 0 || c > 3)
               continue;
            string field = StringSubstr(key, q2 + 1);
            if(field == "n")        scN[c] = (int)StringToInteger(val);
            else if(field == "hold") scH[c] = StringToDouble(val);
            else if(field == "strong") scS[c] = StringToDouble(val);
            else if(field == "break")  scB[c] = StringToDouble(val);
            else if(field == "down")   scD[c] = (StringToInteger(val) != 0);
           }
        }
      foundFile = (tmpN > 0);
      //--- publish into the active list (engine merges with warm-up zones)
      for(int i = 0; i < tmpN && m_zoneN < HB_MAX_ZONES_TOTAL; i++)
        {
         int idx = m_zoneN;
         m_zones[idx] = tmp[i];
         m_zones[idx].id = tmpId[i];
         m_valid[idx] = tmpValid[i];
         InitMechanics(idx);
         m_zoneN++;
         if(tmpId[i] >= m_nextId)
            m_nextId = tmpId[i] + 1;
        }
      for(int c = 0; c < 4; c++)
        {
         m_stat[c].n = scN[c];
         m_stat[c].holdRate = scH[c];
         m_stat[c].strongRate = scS[c];
         m_stat[c].breakRate = scB[c];
         m_stat[c].downgraded = scD[c];
        }
      return(true);
     }

   //--- merge helper used by the engine after a restore (2.11): a
   //|  warm-up zone overlapping a restored zone by >= 80% is absorbed
   void MergeRestoredDuplicates()
     {
      for(int i = 0; i < m_zoneN; i++)
        {
         for(int j = i + 1; j < m_zoneN; j++)
           {
            if(OverlapShare(m_zones[i], m_zones[j]) < 0.8)
               continue;
            //--- keep the one with memory (more touches / older)
            bool keepJ = (m_zones[j].touchCount > m_zones[i].touchCount)
                         || (m_zones[j].touchCount == m_zones[i].touchCount
                             && m_zones[j].createdTime < m_zones[i].createdTime);
            if(keepJ)
              {
               m_zones[i] = m_zones[j];
               m_valid[i] = m_valid[j];
               InitMechanics(i);
              }
            //--- remove j
            for(int k = j; k < m_zoneN - 1; k++)
              {
               m_zones[k] = m_zones[k + 1];
               m_valid[k] = m_valid[k + 1];
               m_outBars[k] = m_outBars[k + 1];
               m_brkPending[k] = m_brkPending[k + 1];
               m_brkBars[k] = m_brkBars[k + 1];
               m_preBreak[k] = m_preBreak[k + 1];
               m_reactBars[k] = m_reactBars[k + 1];
               m_reactBest[k] = m_reactBest[k + 1];
               m_reactHalf[k] = m_reactHalf[k + 1];
               m_reactSlot[k] = m_reactSlot[k + 1];
               m_touchActive[k] = m_touchActive[k + 1];
               m_entrySide[k] = m_entrySide[k + 1];
               m_penMax[k] = m_penMax[k + 1];
               m_touchSwept[k] = m_touchSwept[k + 1];
               m_touchStartBar[k] = m_touchStartBar[k + 1];
               m_pendCls[k] = m_pendCls[k + 1];
               m_pendSrc[k] = m_pendSrc[k + 1];
               m_pendTf[k] = m_pendTf[k + 1];
              }
            m_zoneN--;
            j--;
           }
        }
     }
  };

#endif // HUBOT_ZONEMEMORY_MQH
