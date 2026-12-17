//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Forecast/TargetPlanner.mqh                     |
//| HuBot - Part 6 (6.4): obstacles ahead of the entry and the one    |
//| achievable take profit (D64). Nearest obstacle offering at least  |
//| RRMin becomes the target; a HARD obstacle closer than that        |
//| rejects the plan; open air falls back to the analog reach cap.    |
//+------------------------------------------------------------------+
#ifndef HUBOT_FORECAST_TARGETPLANNER_MQH
#define HUBOT_FORECAST_TARGETPLANNER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>

#define HB_MAX_OBSTACLES 48

//+------------------------------------------------------------------+
//| CHB_TargetPlanner                                                 |
//+------------------------------------------------------------------+
class CHB_TargetPlanner
  {
private:
   CHB_DataManager        *m_data;
   CHB_InstrumentProfile  *m_prof;
   CHB_ParamLibrary       *m_lib;
   CHB_Calibrator         *m_cal;
   CHB_StructureEngine    *m_struct;
   CHB_Logger             *m_log;
   SHB_Params              m_p;

   //--- obstacle list (price, kind, hard flag) -----------------------
   double m_px[HB_MAX_OBSTACLES];
   int    m_kind[HB_MAX_OBSTACLES];
   bool   m_hard[HB_MAX_OBSTACLES];
   int    m_n;

   void AddObstacle(const double px, const ENUM_HB_OBST_KIND k, const bool hard)
     {
      if(m_n >= HB_MAX_OBSTACLES)
         return;
      m_px[m_n] = px;
      m_kind[m_n] = (int)k;
      m_hard[m_n] = hard;
      m_n++;
     }
   void Sort(const int dir)
     {
      //--- nearest first: bubble on the signed distance from the entry
      for(int a = 0; a < m_n; a++)
         for(int b = a + 1; b < m_n; b++)
           {
            const double da = dir * (m_px[a] - m_entryRef);
            const double db = dir * (m_px[b] - m_entryRef);
            if(db < da)
              {
               const double tp = m_px[a]; m_px[a] = m_px[b]; m_px[b] = tp;
               const int tk = m_kind[a]; m_kind[a] = m_kind[b]; m_kind[b] = tk;
               const bool th = m_hard[a]; m_hard[a] = m_hard[b]; m_hard[b] = th;
              }
           }
     }
   double m_entryRef;                          // set before Sort()

   //--- prior leg top/bottom for the Fibonacci obstacles (6.4.1) -----
   bool PriorLeg(const SHB_Setup &setup, double &top, double &bottom) const
     {
      //--- primary: the M15 main leg that ended at the extreme
      SHB_Swing sw[];
      const int nsw = m_struct.GetSwings(PERIOD_M15, HB_LAYER_MAIN, sw, 800);
      SHB_Leg lg[];
      const int nl = m_struct.GetLegs(PERIOD_M15, HB_LAYER_MAIN, lg, 800);
      const double tol = 0.10 * MathMax(m_cal.MedLegAmp(1), m_prof.Point());
      for(int i = 0; i < nl; i++)
        {
         if(setup.direction > 0 && lg[i].direction >= 0)
            continue;                          // buy: the down leg into the low
         if(setup.direction < 0 && lg[i].direction <= 0)
            continue;                          // sell: the up leg into the high
         //--- resolve the end swing (the extreme) and the start swing
         double endPx = 0.0, startPx = 0.0;
         bool haveEnd = false, haveStart = false;
         for(int k = 0; k < nsw; k++)
           {
            if(sw[k].id == lg[i].endSwingId)   { endPx = sw[k].price; haveEnd = true; }
            if(sw[k].id == lg[i].startSwingId) { startPx = sw[k].price; haveStart = true; }
           }
         if(!haveEnd || !haveStart)
            continue;
         if(MathAbs(endPx - setup.candidateExtreme) > tol)
            continue;
         top = MathMax(startPx, endPx);
         bottom = MathMin(startPx, endPx);
         if(top > bottom)
            return(true);
        }
      //--- fallback: last confirmed M15 main swing high (low) before ext
      for(int nth = 0; nth < 10; nth++)
        {
         SHB_Swing s;
         const ENUM_HB_SWING_TYPE t = (setup.direction > 0) ? HB_SWING_HIGH
                                                            : HB_SWING_LOW;
         if(!m_struct.GetLastSwing(PERIOD_M15, HB_LAYER_MAIN, t, nth, s))
            break;
         if(s.time > setup.candidateExtremeTime)
            continue;                          // must precede the extreme
         if(setup.direction > 0 && s.price > setup.candidateExtreme)
           { top = s.price; bottom = setup.candidateExtreme; return(top > bottom); }
         if(setup.direction < 0 && s.price < setup.candidateExtreme)
           { bottom = s.price; top = setup.candidateExtreme; return(top > bottom); }
        }
      return(false);
     }

public:
   CHB_TargetPlanner()
     {
      m_data = NULL; m_prof = NULL; m_lib = NULL; m_cal = NULL;
      m_struct = NULL; m_log = NULL; m_n = 0; m_entryRef = 0.0;
     }
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_StructureEngine *structure, CHB_Logger *log)
     {
      m_data = data; m_prof = prof; m_lib = lib; m_cal = cal;
      m_struct = structure; m_log = log;
      if(m_prof == NULL || m_lib == NULL || m_cal == NULL || m_struct == NULL)
         return(false);
      m_p = m_lib.Get(m_prof.Class(), PERIOD_M5);
      return(true);
     }

   //--- approachGap (6.4.1): max(1.5 x median spread, 0.25 x ZoneThicknessRef(M15))
   double ApproachGap() const
     {
      const double a = m_p.approachGapSpreadMult * m_cal.MedSpread(1);
      const double b = m_p.approachGapThickMult * m_cal.ZoneThickRef(1);
      return(MathMax(a, b));
     }

   //+---------------------------------------------------------------+
   //| collect every obstacle kind (6.4.1), nearest first            |
   //+---------------------------------------------------------------+
   int Collect(const SHB_Setup &setup, const double entry, const double horizon)
     {
      m_n = 0;
      m_entryRef = entry;
      const int dir = setup.direction;
      const double l15 = MathMax(m_cal.MedLegAmp(1), m_prof.Point());
      //--- 1) zones (incl. previous day/week sources), active only
      SHB_Zone zones[];
      double fromP, toP;
      if(dir > 0) { fromP = entry; toP = entry + horizon; }
      else        { fromP = entry - horizon; toP = entry; }
      const int nz = m_struct.GetZones(fromP, toP, 0.0, zones);
      for(int i = 0; i < nz; i++)
        {
         const SHB_Zone z = zones[i];
         if(z.state == HB_ZONE_BROKEN || z.state == HB_ZONE_ARCHIVED)
            continue;
         bool down = false;
         const ENUM_HB_ZONE_CLASS cls = m_struct.GetEffectiveClass(z, down);
         if(cls < HB_ZCLASS_NORMAL)
            continue;                          // effective class NORMAL or better
         const bool prevLevel = ((z.sourceMask & (HB_SRC_PREV_DAY | HB_SRC_PREV_WEEK)) != 0);
         const ENUM_HB_OBST_KIND k = prevLevel ? HB_OBS_PREV_DAY_WEEK : HB_OBS_ZONE;
         const bool hard = prevLevel ? true
                         : (cls >= HB_ZCLASS_STRONG);   // STRONG/MAJOR = HARD
         const bool faces = (z.role == HB_ROLE_BOTH
                            || (dir > 0 && z.role == HB_ROLE_RESISTANCE)
                            || (dir < 0 && z.role == HB_ROLE_SUPPORT));
         if(!faces)
            continue;
         const double nearEdge = (dir > 0) ? z.lower : z.upper;
         const double d = dir * (nearEdge - entry);
         if(d <= 0.0)
            continue;                          // not ahead of the entry
         AddObstacle(nearEdge, k, hard);
        }
      //--- 2) confirmed M15/M30 main swings not taken out by a close
      for(int t = 0; t < 2; t++)
        {
         const ENUM_TIMEFRAMES tf = (t == 0 ? PERIOD_M15 : PERIOD_M30);
         SHB_Swing sw[];
         const int n = m_struct.GetSwings(tf, HB_LAYER_MAIN, sw, 800);
         for(int i = 0; i < n; i++)
           {
            if(sw[i].sweptByClose)
               continue;                       // taken out by a close
            if(sw[i].type != (dir > 0 ? HB_SWING_HIGH : HB_SWING_LOW))
               continue;
            const double d = dir * (sw[i].price - entry);
            if(d <= 0.0)
               continue;
            if(sw[i].amplitudeFromPrev < m_p.swingMinAmpLegs * l15)
               continue;                       // amplitude >= 1.0 x median leg
            const bool hard = (sw[i].amplitudeFromPrev >= m_p.swingHardLegs * l15);
            AddObstacle(sw[i].price, HB_OBS_SWING, hard);
           }
        }
      //--- 3) Fibonacci retracements of the prior leg (standard, S)
      double top = 0.0, bottom = 0.0;
      if(PriorLeg(setup, top, bottom))
        {
         const double amp = top - bottom;
         double ratios[3];
         ratios[0] = m_p.fib382; ratios[1] = m_p.fib50; ratios[2] = m_p.fib618;
         for(int r = 0; r < 3; r++)
           {
            const double px = (dir > 0) ? bottom + ratios[r] * amp
                                        : top - ratios[r] * amp;
            const double d = dir * (px - entry);
            if(d > 0.0)
               AddObstacle(px, HB_OBS_FIB, false);      // FIB = SOFT
           }
        }
      //--- 4) MIDRANGE: midpoint of an M15/M30 RANGE band (RANGE only)
      for(int t = 0; t < 2; t++)
        {
         const ENUM_TIMEFRAMES tf = (t == 0 ? PERIOD_M15 : PERIOD_M30);
         SHB_PhaseInfo ph;
         if(!m_struct.GetPhase(tf, HB_LAYER_MAIN, ph) || ph.phase != HB_PHASE_RANGE)
            continue;
         double hi = 0.0, lo = 0.0;
         if(!m_struct.GetRangeBand(tf, HB_LAYER_MAIN, hi, lo) || hi <= lo)
            continue;
         const double mid = 0.5 * (hi + lo);
         const double d = dir * (mid - entry);
         if(d > 0.0)
            AddObstacle(mid, HB_OBS_MIDRANGE, false);   // SOFT
        }
      Sort(dir);
      return(m_n);
     }

   //+---------------------------------------------------------------+
   //| take-profit selection (6.4.2) + reach cap + inward tick round  |
   //+---------------------------------------------------------------+
   bool Compute(const SHB_Setup &setup, const double entry, const double S,
                const double capDist, double &tp, ENUM_HB_OBST_KIND &tpKind,
                bool &tpCapped, ENUM_HB_FORECAST_REASON &why) const
     {
      const int dir = setup.direction;
      const double gap = ApproachGap();
      const double need = m_p.rrMin * S;
      tp = 0.0;
      tpKind = HB_OBS_CAP_ONLY;
      tpCapped = false;
      why = HB_FR_OK;
      bool found = false;
      double cand = 0.0;
      ENUM_HB_OBST_KIND candKind = HB_OBS_CAP_ONLY;
      for(int i = 0; i < m_n; i++)
        {
         const ENUM_HB_OBST_KIND k = (ENUM_HB_OBST_KIND)m_kind[i];
         const double tpPx = m_px[i] - (double)dir * gap;   // short of the level
         const double d = dir * (tpPx - entry);
         if(d < need)
           {
            if(m_hard[i])
              {
               why = HB_FR_HARD_OBSTACLE;      // no acceptable reward before it
               return(false);
              }
            continue;                          // SOFT: price may pause, skip
           }
         found = true;
         cand = tpPx;
         candKind = k;
         break;                                // first obstacle offering RRMin
        }
      if(!found)
        {
         //--- open air: the reach cap alone (CAP_ONLY)
         if(capDist < need)
           {
            why = HB_FR_NO_TARGET;
            return(false);
           }
         cand = entry + (double)dir * capDist;
         candKind = HB_OBS_CAP_ONLY;
         tpCapped = true;
        }
      else if(dir * (cand - entry) > capDist)
        {
         //--- reachability cap (6.4.2): TP = entry + capDist
         if(capDist < need)
           {
            why = HB_FR_NOT_REACHABLE;
            return(false);
           }
         cand = entry + (double)dir * capDist;
         tpCapped = true;
        }
      //--- round inward (toward the entry), tick size (6.4.3)
      const double tick = m_prof.TickSize();
      const int digits = m_prof.Digits();
      if(tick > 0.0)
         cand = (dir > 0) ? MathFloor(cand / tick) * tick
                          : MathCeil(cand / tick) * tick;
      tp = NormalizeDouble(cand, digits);
      if(dir * (tp - entry) <= 0.0)
        {
         why = HB_FR_INVALID_PLAN;
         return(false);
        }
      tpKind = candKind;
      return(true);
     }
  };

#endif // HUBOT_FORECAST_TARGETPLANNER_MQH
