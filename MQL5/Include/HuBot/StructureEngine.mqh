//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/StructureEngine.mqh                           |
//| HuBot Part 2 facade (section 2.9): owns SwingDetector,           |
//| PhaseAnalyzer, ZoneBuilder and ZoneMemory, runs them in the      |
//| spec order (swings -> sweeps -> phase/events -> zone sources ->  |
//| touches/states -> scores), replays history on warm-up (D30) and  |
//| answers every query of section 2.9 including GetContext (2.7).   |
//+------------------------------------------------------------------+
#ifndef HUBOT_STRUCTUREENGINE_MQH
#define HUBOT_STRUCTUREENGINE_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\Structure\SwingDetector.mqh>
#include <HuBot\Structure\PhaseAnalyzer.mqh>
#include <HuBot\Structure\ZoneMemory.mqh>
#include <HuBot\Structure\ZoneBuilder.mqh>

//+------------------------------------------------------------------+
//| CHB_StructureEngine                                              |
//+------------------------------------------------------------------+
class CHB_StructureEngine
  {
private:
   CHB_DataManager       *m_data;
   CHB_InstrumentProfile *m_prof;
   CHB_ParamLibrary      *m_lib;
   CHB_Calibrator        *m_cal;
   CHB_Logger            *m_log;

   CHB_SwingDetector m_det;
   CHB_PhaseAnalyzer m_ph;
   CHB_ZoneMemory    m_zm;
   CHB_ZoneBuilder   m_build;

   //--- CSV bookkeeping (Controller calls these, deliverable 9) -----
   int  m_evCsvWritten[HB_TF_COUNT * 2];
   bool m_csvHeaderDone;
   bool m_evCsvLoaded;   // events file rows loaded for de-duplication

   //--- reload scratch + restored-event staging (2.11) -------------
   SHB_StructEvent m_pendingEv;
   SHB_StructEvent m_restEv[HB_TF_COUNT * 2][HB_MAX_STRUCT_EVENTS];
   int             m_restEvN[HB_TF_COUNT * 2];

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

   string EventName(const ENUM_HB_EVENT_TYPE t) const
     {
      switch(t)
        {
         case HB_EVT_BOS_UP:         return("BOS_UP");
         case HB_EVT_BOS_DOWN:       return("BOS_DOWN");
         case HB_EVT_CHOCH_UP:       return("CHOCH_UP");
         case HB_EVT_CHOCH_DOWN:     return("CHOCH_DOWN");
         case HB_EVT_RANGE_BREAK_UP: return("RANGE_BREAK_UP");
         default:                    return("RANGE_BREAK_DOWN");
        }
     }

   string PhaseName(const ENUM_HB_PHASE p) const
     {
      switch(p)
        {
         case HB_PHASE_UNDEFINED: return("UNDEFINED");
         case HB_PHASE_UPTREND:   return("UPTREND");
         case HB_PHASE_DOWNTREND: return("DOWNTREND");
         case HB_PHASE_RANGE:     return("RANGE");
         default:                 return("TRANSITION");
        }
     }

   //--- one shared processing step for live and warm-up (D30) -------
   void ProcessBar(const int tfIdx, const int shift)
     {
      ENUM_TIMEFRAMES tf = TfOf(tfIdx);
      MqlRates bar[];
      if(m_data.GetRates(tf, shift, 1, bar))
         m_zm.SetNow(bar[0].time);   // replay-safe clock for scoring
      m_det.OnClosedBar(tfIdx, shift);      // swings, legs, sweeps (2.3)
      m_ph.OnClosedBar(tfIdx, shift);       // phase, events (2.4)
      m_build.OnClosedBar(tfIdx, shift);    // zone sources (2.5)
      m_zm.OnClosedBar(tfIdx, shift);       // touches, states, scores (2.5.5/2.6)
     }

   //--- alignment helpers for GetContext (2.7) ----------------------
   ENUM_HB_PHASE Mirror(const ENUM_HB_PHASE p) const
     {
      if(p == HB_PHASE_UPTREND)   return(HB_PHASE_DOWNTREND);
      if(p == HB_PHASE_DOWNTREND) return(HB_PHASE_UPTREND);
      return(p);
     }

   static ENUM_HB_ALIGNMENT StepUp(const ENUM_HB_ALIGNMENT a)
     {
      if(a == HB_ALIGN_AGAINST_STRONG) return(HB_ALIGN_AGAINST);
      if(a == HB_ALIGN_AGAINST)        return(HB_ALIGN_NEUTRAL);
      if(a == HB_ALIGN_NEUTRAL)        return(HB_ALIGN_SUPPORTS);
      return(HB_ALIGN_SUPPORTS);
     }
   static ENUM_HB_ALIGNMENT StepDown(const ENUM_HB_ALIGNMENT a)
     {
      if(a == HB_ALIGN_SUPPORTS)        return(HB_ALIGN_NEUTRAL);
      if(a == HB_ALIGN_NEUTRAL)         return(HB_ALIGN_AGAINST);
      if(a == HB_ALIGN_AGAINST)         return(HB_ALIGN_AGAINST_STRONG);
      return(HB_ALIGN_AGAINST_STRONG);
     }

   //--- a zone at `price` (within tol) with role side and class >= min
   bool AtZoneWithClass(const double price, const double tol, const int tfMaskFilter,
                        const int roleWanted, const ENUM_HB_ZONE_CLASS minClass) const
     {
      SHB_Zone z;
      if(!m_zm.GetZoneAtPrice(price, tol, z))
         return(false);
      if(tfMaskFilter != 0 && (z.tfMask & tfMaskFilter) == 0)
         return(false);
      if(roleWanted > 0 && z.role == HB_ROLE_RESISTANCE)
         return(false);   // need a support-side zone
      if(roleWanted < 0 && z.role == HB_ROLE_SUPPORT)
         return(false);   // need a resistance-side zone
      bool down = false;
      ENUM_HB_ZONE_CLASS eff = m_zm.GetEffectiveClass(z, down);
      return((int)eff >= (int)minClass);
     }

   //--- fold staged file events into the rings: chronological order,
   //|  duplicates (same time+type+level already rebuilt by warm-up)
   //|  dropped, then the ring is rebuilt oldest-first (2.11)
   void MergeRestoredEvents()
     {
      for(int sl = 0; sl < HB_TF_COUNT * 2; sl++)
        {
         int tfIdx = sl % HB_TF_COUNT;
         ENUM_HB_LAYER layer = (sl < HB_TF_COUNT) ? HB_LAYER_MAIN : HB_LAYER_MINOR;
         int total = m_ph.EventCount(tfIdx, layer);
         int restN = m_restEvN[sl];
         //--- run even with nothing staged: after a deferred warm-up the
         //|  ring itself can hold duplicates (file events + replayed ones)
         if(total == 0 && restN == 0)
            continue;
         SHB_StructEvent all[];
         int cap = total + restN;
         ArrayResize(all, cap);
         int n = 0;
         for(int k = total - 1; k >= 0; k--)          // ring, oldest first
            if(m_ph.GetEventAt(tfIdx, layer, k, all[n]))
               n++;
         for(int j = 0; j < restN; j++)               // file events, oldest first
            all[n++] = m_restEv[sl][j];
         m_restEvN[sl] = 0;                           // consumed (idempotent)
         if(n <= 0)
            continue;
         //--- sort ascending by time (insertion sort; n is small)
         for(int i = 1; i < n; i++)
           {
            SHB_StructEvent key = all[i];
            int j = i - 1;
            while(j >= 0 && all[j].time > key.time)
              {
               all[j + 1] = all[j];
               j--;
              }
            all[j + 1] = key;
           }
         //--- rebuild the ring with duplicates removed
         m_ph.ClearEvents(tfIdx, layer);
         for(int i = 0; i < n; i++)
           {
            bool dup = false;
            for(int j = 0; j < i; j++)
               if(all[j].time == all[i].time
                  && (int)all[j].type == (int)all[i].type
                  && MathAbs(all[j].level - all[i].level) < 1e-9)
                 {
                  dup = true;
                  break;
                 }
            if(!dup)
               m_ph.AddEventRaw(tfIdx, layer, all[i]);
           }
        }
     }

public:
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log)
     {
      m_data = data; m_prof = prof; m_lib = lib; m_cal = cal; m_log = log;
      if(!m_det.Init(data, prof, lib, cal, log))
         return(false);
      if(!m_ph.Init(&m_det, data, lib, cal, prof, log))
         return(false);
      if(!m_zm.Init(data, prof, lib, cal, log))
         return(false);
      if(!m_build.Init(data, prof, lib, cal, log, &m_det, &m_ph, &m_zm))
         return(false);
      for(int i = 0; i < HB_TF_COUNT * 2; i++)
         m_evCsvWritten[i] = 0;
      m_csvHeaderDone = false;
      m_evCsvLoaded = false;
      for(int i = 0; i < HB_TF_COUNT * 2; i++)
         m_restEvN[i] = 0;
      return(true);
     }

   //+---------------------------------------------------------------+
   //| Warm-up (D30): replay the library windows through the SAME    |
   //| ProcessBar as live, in time order with ties M30 -> M15 -> M5. |
   //| Shifts run down to 2: the newest closed bar (shift 1) is left |
   //| for the first live new-bar event, so nothing is processed     |
   //| twice and nothing is skipped.                                 |
   //+---------------------------------------------------------------+
   bool WarmUp()
     {
      uint t0 = (uint)GetTickCount();
      m_det.LogThresholds();   // acceptance test 5: thresholds per timeframe (calibrated)
      int w[HB_TF_COUNT];
      int s[HB_TF_COUNT];
      long bars = 0;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         ENUM_TIMEFRAMES tf = TfOf(t);
         SHB_Params p = m_lib.Get(m_prof.Class(), tf);
         long avail = m_data.AvailableBars(tf) - 1;   // closed bars only
         w[t] = (int)MathMin((long)p.warmupBars, avail);
         if(w[t] < 2)
           {
            m_log.Warn("WARMUP not enough closed bars on " + EnumToString(tf)
                       + " (" + IntegerToString(w[t]) + ") - map will build live instead");
            s[t] = 1;
           }
         else
            s[t] = w[t];
        }
      //--- interleaved timeline: smallest close-time first, ties M30 -> M15 -> M5
      int guard = 0;
      while(guard++ < 400000)
        {
         int pick = -1;
         datetime pickT = 0;
         for(int t = HB_TF_COUNT - 1; t >= 0; t--)   // M30 first; strict < keeps ties
           {
            if(s[t] < 2)
               continue;
            ENUM_TIMEFRAMES tf = TfOf(t);
            datetime ct = iTime(m_prof.Symbol(), tf, s[t]);
            if(ct <= 0)
              {
               s[t] = 1;   // bar gone: stop this timeframe
               continue;
              }
            ct += (datetime)PeriodSeconds(tf);   // close time of that bar
            if(pick < 0 || ct < pickT)
              {
               pick = t;
               pickT = ct;
              }
           }
         if(pick < 0)
            break;
         ProcessBar(pick, s[pick]);
         bars++;
         s[pick]--;
        }
      //--- if a restore already ran (deferred-history path), fold the
      //|  warm-up zones into the restored memory by the 80% rule (2.11)
      m_zm.MergeRestoredDuplicates();
      MergeRestoredEvents();
      uint ms = (uint)(GetTickCount() - t0);
      m_log.Info("WARMUP bars=" + IntegerToString(bars)
                 + " ms=" + IntegerToString((long)ms)
                 + " windows M5=" + IntegerToString(w[0])
                 + " M15=" + IntegerToString(w[1])
                 + " M30=" + IntegerToString(w[2])
                 + (ms > 10000 ? " (SLOW: over the 10s budget, test 18)" : " (within 10s budget)"));
      return(true);
     }

   //--- spec 2.9 entry point: call in order M30, M15, M5 ------------
   void OnNewBar(const ENUM_TIMEFRAMES tf)
     {
      int t = Tfi(tf);
      if(t < 0)
         return;
      ProcessBar(t, 1);   // the bar that just closed (F.2)
     }

   //+---------------------------------------------------------------+
   //| Queries (spec 2.9)                                             |
   //+---------------------------------------------------------------+
   bool GetPhase(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer, SHB_PhaseInfo &out)
     { return(m_ph.GetScores(Tfi(tf), layer, out)); }
   //--- Part 6 (6.4.1 MIDRANGE): the live RANGE band of a timeframe
   bool GetRangeBand(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer,
                     double &highV, double &lowV)
     { return(m_ph.GetRangeBand(Tfi(tf), layer, highV, lowV)); }

   int GetSwings(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer, SHB_Swing &out[],
                 const int maxCount, const bool includeSuperseded = false)
     { return(m_det.GetSwings(Tfi(tf), layer, out, maxCount, includeSuperseded)); }

   bool GetLastSwing(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer,
                     const ENUM_HB_SWING_TYPE type, const int nth, SHB_Swing &out)
     { return(m_det.GetLastSwing(Tfi(tf), layer, type, nth, out)); }

   int GetLegs(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer, SHB_Leg &out[],
               const int maxCount)
     { return(m_det.GetLegs(Tfi(tf), layer, out, maxCount)); }

   bool GetLastEvent(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer,
                     const ENUM_HB_EVENT_TYPE type, SHB_StructEvent &out)
     { return(m_ph.GetLastEvent(Tfi(tf), layer, type, out)); }

   //--- Part 4: newest-first enumeration (k = 0 is the newest event)
   int GetEvents(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer,
                 SHB_StructEvent &out[], const int maxCount)
     {
      int t = Tfi(tf);
      int n = m_ph.EventCount(t, layer);
      int c = 0;
      for(int k = 0; k < n && c < maxCount; k++)
         if(m_ph.GetEventAt(t, layer, k, out[c]))
            c++;
      return(c);
     }

   int GetZones(const double fromPrice, const double toPrice, const double minScore,
                SHB_Zone &out[])
     { return(m_zm.GetZones(fromPrice, toPrice, minScore, out)); }

   bool GetZoneById(const int id, SHB_Zone &out)            { return(m_zm.GetZoneById(id, out)); }
   bool GetZoneAtPrice(const double price, const double tolerance, SHB_Zone &out)
     { return(m_zm.GetZoneAtPrice(price, tolerance, out)); }
   bool GetNearestZone(const double price, const int roleWanted, const double minScore,
                       SHB_Zone &out)
     { return(m_zm.GetNearestZone(price, roleWanted, minScore, out)); }
   bool GetNextObstacle(const double entry, const int direction, const double minScore,
                        SHB_Zone &out)
     { return(m_zm.GetNextObstacle(entry, direction, minScore, out)); }
   bool IsAtQualifiedZone(const double price)               { return(m_zm.IsAtQualifiedZone(price)); }
   bool GetLocationStats(const ENUM_HB_ZONE_CLASS cls, SHB_LocationStat &out)
     { return(m_zm.GetLocationStats(cls, out)); }
   ENUM_HB_ZONE_CLASS GetEffectiveClass(const SHB_Zone &z, bool &downgraded)
     { return(m_zm.GetEffectiveClass(z, downgraded)); }

   //+---------------------------------------------------------------+
   //| GetContext(direction): the M30-first alignment table (2.7).   |
   //| direction +1 = buy, -1 = sell. SELL mirrors the phase rows.   |
   //+---------------------------------------------------------------+
   SHB_MapContext GetContext(const int direction)
     {
      SHB_MapContext c;
      for(int i = 0; i < 3; i++)
        {
         c.phase[i] = HB_PHASE_UNDEFINED;
         c.strength[i] = 0;
         c.exhausted[i] = false;
        }
      c.alignment = HB_ALIGN_NEUTRAL;
      c.reversalClass = HB_RCLASS_UNKNOWN;
      c.inZoneId = -1;
      c.atQualifiedZone = false;
      c.nearestSupportId = -1;
      c.nearestResistanceId = -1;
      c.nearestSupportScore = 0;
      c.nearestResistanceScore = 0;
      c.distToSupport = 0;
      c.distToResistance = 0;
      c.distToSupportLegs = 0;
      c.distToResistanceLegs = 0;

      const int dir = (direction >= 0) ? 1 : -1;
      const bool mirrored = (dir < 0);

      SHB_PhaseInfo i30, i15, i5;
      m_ph.GetScores(2, HB_LAYER_MAIN, i30);
      m_ph.GetScores(1, HB_LAYER_MAIN, i15);
      m_ph.GetScores(0, HB_LAYER_MAIN, i5);
      c.phase[0] = i30.phase;  c.strength[0] = i30.strength;  c.exhausted[0] = i30.isExhausted;
      c.phase[1] = i15.phase;  c.strength[1] = i15.strength;  c.exhausted[1] = i15.isExhausted;
      c.phase[2] = i5.phase;   c.strength[2] = i5.strength;   c.exhausted[2] = i5.isExhausted;

      //--- current price = last closed M5 bar (never the forming bar)
      double price = 0;
      MqlRates r[];
      if(m_data.GetRates(PERIOD_M5, 1, 1, r))
         price = r[0].close;

      ENUM_HB_PHASE ph = mirrored ? Mirror(i30.phase) : i30.phase;
      ENUM_HB_ALIGNMENT a = HB_ALIGN_NEUTRAL;
      ENUM_HB_REVERSAL_CLASS rc = HB_RCLASS_UNKNOWN;

      if(ph == HB_PHASE_UPTREND)
        {
         a = HB_ALIGN_SUPPORTS;
         rc = HB_RCLASS_WITH_TREND;              // row 1: pullback end
        }
      else if(ph == HB_PHASE_RANGE)
        {
         double med30 = m_cal.MedLegAmp(2);
         double bandH = 0, bandL = 0;
         bool haveBand = m_ph.GetRangeBand(2, HB_LAYER_MAIN, bandH, bandL);
         if(!mirrored && haveBand && price <= bandL + 0.25 * med30)
            a = HB_ALIGN_SUPPORTS;               // row 2: near the lower edge (buy)
         else if(mirrored && haveBand && price >= bandH - 0.25 * med30)
            a = HB_ALIGN_SUPPORTS;               // row 2 mirror: near the upper edge (sell)
         else
            a = HB_ALIGN_NEUTRAL;                // row 2b
         rc = HB_RCLASS_RANGE_FADE;
        }
      else if(ph == HB_PHASE_DOWNTREND)
        {
         //--- rows 3-5 (phases already mirrored for a sell)
         double med30 = m_cal.MedLegAmp(2);
         bool atSupport  = AtZoneWithClass(price, 0.25 * med30, 4 | 2, +1, HB_ZCLASS_NORMAL);
         bool atM30Strong = AtZoneWithClass(price, 0.0, 4, 0, HB_ZCLASS_STRONG);
         if(i30.isExhausted && atSupport)
           {
            a = HB_ALIGN_SUPPORTS;               // row 3: exhausted selloff at a support
            rc = HB_RCLASS_COUNTER_TREND;
           }
         else if(i30.isStrong && !atM30Strong)
           {
            a = HB_ALIGN_AGAINST_STRONG;         // row 4
            rc = HB_RCLASS_COUNTER_TREND;
           }
         else
           {
            a = HB_ALIGN_AGAINST;                // row 5
            rc = HB_RCLASS_COUNTER_TREND;
           }
        }
      else if(ph == HB_PHASE_TRANSITION)
        {
         //--- row 6: the last M30 event decides
         SHB_StructEvent e;
         bool have = m_ph.GetLastEventAny(2, HB_LAYER_MAIN, e);
         if(have && e.type == HB_EVT_CHOCH_UP)
            a = HB_ALIGN_SUPPORTS;
         else if(have && e.type == HB_EVT_CHOCH_DOWN)
            a = HB_ALIGN_AGAINST;
         else
            a = HB_ALIGN_NEUTRAL;
         rc = HB_RCLASS_TRANSITION;
        }
      else
        {
         a = HB_ALIGN_NEUTRAL;                   // row 7: UNDEFINED
         rc = HB_RCLASS_UNKNOWN;
        }

      //--- M15 adjustment: one step up if M15 supports the direction,
      //|  one step down if M15 is against it (2.7; H1)
      bool m15Supports, m15Against;
      SHB_StructEvent e15;
      if(!mirrored)
        {
         m15Supports = (i15.phase == HB_PHASE_UPTREND);
         m15Against  = (i15.phase == HB_PHASE_DOWNTREND);
         if(i15.phase == HB_PHASE_TRANSITION && m_ph.GetLastEventAny(1, HB_LAYER_MAIN, e15))
           {
            if(e15.type == HB_EVT_CHOCH_UP)   m15Supports = true;
            if(e15.type == HB_EVT_CHOCH_DOWN) m15Against  = true;
           }
        }
      else
        {
         m15Supports = (i15.phase == HB_PHASE_DOWNTREND);
         m15Against  = (i15.phase == HB_PHASE_UPTREND);
         if(i15.phase == HB_PHASE_TRANSITION && m_ph.GetLastEventAny(1, HB_LAYER_MAIN, e15))
           {
            if(e15.type == HB_EVT_CHOCH_DOWN) m15Supports = true;
            if(e15.type == HB_EVT_CHOCH_UP)   m15Against  = true;
           }
        }
      if(m15Supports)
         a = StepUp(a);
      if(m15Against)
         a = StepDown(a);
      //--- StepUp/StepDown saturate at the ends, so AGAINST_STRONG can
      //|  never be lifted above AGAINST (2.7)

      c.alignment = a;
      c.reversalClass = rc;

      //--- zone fields ------------------------------------------------
      SHB_Zone z;
      if(m_zm.GetZoneAtPrice(price, 0.0, z))
         c.inZoneId = z.id;
      c.atQualifiedZone = m_zm.IsAtQualifiedZone(price);
      double med15 = m_cal.MedLegAmp(1);
      if(m_zm.GetNearestZone(price, +1, 0.0, z))
        {
         c.nearestSupportId = z.id;
         c.nearestSupportScore = z.score;
         c.distToSupport = price - (z.lower + z.upper) / 2.0;
         c.distToSupportLegs = (med15 > 0) ? c.distToSupport / med15 : 0;
        }
      if(m_zm.GetNearestZone(price, -1, 0.0, z))
        {
         c.nearestResistanceId = z.id;
         c.nearestResistanceScore = z.score;
         c.distToResistance = (z.lower + z.upper) / 2.0 - price;
         c.distToResistanceLegs = (med15 > 0) ? c.distToResistance / med15 : 0;
        }
      return(c);
     }

   //+---------------------------------------------------------------+
   //| Persistence (M): phase slots, event rings, zones, scorecard.  |
   //| Calibrator keys share the file and are read after a rewind.   |
   //+---------------------------------------------------------------+
   //+---------------------------------------------------------------+
   //| Persistence (2.11): zones (memory + scorecard) and structure  |
   //| events are saved. Swings, legs and PHASES are rebuilt by the |
   //| warm-up, so no phase keys are written or restored.           |
   //+---------------------------------------------------------------+
   bool SaveState(const int handle)
     {
      if(handle == INVALID_HANDLE)
         return(false);
      FileWriteString(handle, "struct.version=1\n");
      for(int sl = 0; sl < HB_TF_COUNT * 2; sl++)
        {
         int tfIdx = sl % HB_TF_COUNT;
         ENUM_HB_LAYER layer = (sl < HB_TF_COUNT) ? HB_LAYER_MAIN : HB_LAYER_MINOR;
         int n = m_ph.EventCount(tfIdx, layer);
         FileWriteString(handle, "ev." + IntegerToString(sl) + ".count="
                                  + IntegerToString(n) + "\n");
         //--- events OLDEST first so a reload rebuilds the ring in order
         for(int k = n - 1; k >= 0; k--)
           {
            SHB_StructEvent e;
            if(!m_ph.GetEventAt(tfIdx, layer, k, e))
               continue;
            string ep = "ev." + IntegerToString(sl) + "."
                        + IntegerToString(n - 1 - k) + ".";
            FileWriteString(handle, ep + "time=" + IntegerToString((long)e.time) + "\n");
            FileWriteString(handle, ep + "tf=" + IntegerToString((int)e.tf) + "\n");
            FileWriteString(handle, ep + "layer=" + IntegerToString((int)e.layer) + "\n");
            FileWriteString(handle, ep + "type=" + IntegerToString((int)e.type) + "\n");
            FileWriteString(handle, ep + "level=" + DoubleToString(e.level, 10) + "\n");
            FileWriteString(handle, ep + "close=" + DoubleToString(e.closePrice, 10) + "\n");
            FileWriteString(handle, ep + "phase=" + IntegerToString((int)e.phaseAfter) + "\n");
           }
        }
      return(m_zm.SaveState(handle));
     }

   //--- restore: file events are staged, then folded into the ring by
   //|  MergeRestoredEvents (chronological, de-duplicated against the
   //|  warm-up rebuild) - called here and again after a deferred warm-up
   bool LoadState(const int handle, bool &foundFile)
     {
      foundFile = false;
      if(handle == INVALID_HANDLE)
         return(true);
      for(int i = 0; i < HB_TF_COUNT * 2; i++)
         m_restEvN[i] = 0;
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
         if(StringFind(key, "struct.version") == 0)
           {
            foundFile = true;
            continue;
           }
         if(StringFind(key, "ev.") != 0)
            continue;   // cal.* and zone.* keys are handled elsewhere
         //--- ev.<sl>.<n>.<field> (ev.<sl>.count is informational)
         int d1 = StringFind(key, ".");
         int d2 = StringFind(key, ".", d1 + 1);
         int sl = (int)StringToInteger(StringSubstr(key, d1 + 1, d2 - d1 - 1));
         string field = StringSubstr(key, d2 + 1);
         if(sl < 0 || sl >= HB_TF_COUNT * 2)
            continue;
         if(StringFind(field, ".") < 0)
            continue;   // "count" line
         int d3 = StringFind(field, ".");
         int d4 = StringFind(field, ".", d3 + 1);
         string f2 = StringSubstr(field, d4 + 1);
         if(f2 == "time")
           {
            m_pendingEv.time = (datetime)StringToInteger(val);
            m_pendingEv.tf = TfOf(sl % HB_TF_COUNT);
            m_pendingEv.layer = (sl < HB_TF_COUNT) ? HB_LAYER_MAIN : HB_LAYER_MINOR;
           }
         else if(f2 == "tf")     m_pendingEv.tf = (ENUM_TIMEFRAMES)(int)StringToInteger(val);
         else if(f2 == "layer")  m_pendingEv.layer = (ENUM_HB_LAYER)(int)StringToInteger(val);
         else if(f2 == "type")   m_pendingEv.type = (ENUM_HB_EVENT_TYPE)(int)StringToInteger(val);
         else if(f2 == "level")  m_pendingEv.level = StringToDouble(val);
         else if(f2 == "close")  m_pendingEv.closePrice = StringToDouble(val);
         else if(f2 == "phase")
           {
            m_pendingEv.phaseAfter = (ENUM_HB_PHASE)(int)StringToInteger(val);
            if(m_restEvN[sl] < HB_MAX_STRUCT_EVENTS)
              {
               m_restEv[sl][m_restEvN[sl]] = m_pendingEv;
               m_restEvN[sl]++;
              }
           }
        }
      //--- zones append after the warm-up list, then the 80% dedupe (2.11)
      FileSeek(handle, 0, SEEK_SET);
      bool zoneFound = false;
      m_zm.LoadState(handle, zoneFound);
      if(zoneFound)
         foundFile = true;
      m_zm.MergeRestoredDuplicates();
      MergeRestoredEvents();
      return(true);
     }

   //+---------------------------------------------------------------+
   //| Verification output (2.12): the two CSV files, written on the |
   //| Controller's calls (deliverable 9).                           |
   //+---------------------------------------------------------------+
   void WriteZonesCsv()
     {
      if(m_data == NULL || m_prof == NULL)
         return;   // engine not initialised (Init failed path)
      string path = HB_FILES_DIR + "zones_" + HB_SanitizeName(m_prof.Symbol()) + ".csv";
      int h = FileOpen(path, FILE_WRITE | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
      if(h == INVALID_HANDLE)
        {
         m_log.Warn("zones CSV cannot be written: " + path);
         return;
        }
      FileWriteString(h, "id,tfMask,sourceMask,role,lower,upper,state,score,class,"
                         "touchCount,lastTouchTime,reactionMean,penetrationMedian\n");
      SHB_Zone all[];
      int n = m_zm.GetZones(-1e300, 1e300, -1.0, all);
      for(int i = 0; i < n; i++)
        {
         FileWriteString(h, IntegerToString(all[i].id) + ","
                            + IntegerToString(all[i].tfMask) + ","
                            + IntegerToString(all[i].sourceMask) + ","
                            + IntegerToString((int)all[i].role) + ","
                            + DoubleToString(all[i].lower, m_prof.Digits()) + ","
                            + DoubleToString(all[i].upper, m_prof.Digits()) + ","
                            + IntegerToString((int)all[i].state) + ","
                            + DoubleToString(all[i].score, 1) + ","
                            + IntegerToString((int)all[i].scoreClass) + ","
                            + IntegerToString(all[i].touchCount) + ","
                            + IntegerToString((long)all[i].lastTouchTime) + ","
                            + DoubleToString(all[i].reactionMean, 4) + ","
                            + DoubleToString(all[i].penetrationMedian, m_prof.Digits()) + "\n");
        }
      FileClose(h);
     }

   //--- append structure events not yet written (oldest first).
   //|  On a restart the file already exists: its rows are loaded once
   //|  for de-duplication, so an event is never written twice (2.12).
   void AppendNewEventsCsv()
     {
      if(m_data == NULL || m_prof == NULL)
         return;   // engine not initialised (Init failed path)
      //--- cheap guard: after the first call, open the file only when a
      //|  new event actually exists (this runs every M5 cycle)
      if(m_evCsvLoaded)
        {
         bool anyNew = false;
         for(int sl = 0; sl < HB_TF_COUNT * 2 && !anyNew; sl++)
           {
            int tfIdx = sl % HB_TF_COUNT;
            ENUM_HB_LAYER layer = (sl < HB_TF_COUNT) ? HB_LAYER_MAIN : HB_LAYER_MINOR;
            if(m_ph.EventCount(tfIdx, layer) > m_evCsvWritten[sl])
               anyNew = true;
           }
         if(!anyNew)
            return;
        }
      string path = HB_FILES_DIR + "structure_events_" + HB_SanitizeName(m_prof.Symbol()) + ".csv";

      //--- de-dup set of existing rows (populated only on first call)
      bool loaded = m_evCsvLoaded;
      string seen[];
      int seenN = 0;
      int h = FileOpen(path, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
      bool existed = (h != INVALID_HANDLE);
      if(!existed)
        {
         h = FileOpen(path, FILE_WRITE | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
         if(h == INVALID_HANDLE)
           {
            m_log.Warn("structure_events CSV cannot be written: " + path);
            return;
           }
        }
      if(!loaded)
        {
         if(existed && FileSize(h) > 0)
           {
            FileSeek(h, 0, SEEK_SET);
            while(!FileIsEnding(h))
              {
               string ln = FileReadString(h);
               if(StringLen(ln) == 0 || StringFind(ln, "time,") == 0)
                  continue;
               if(seenN >= ArraySize(seen))
                  ArrayResize(seen, seenN + 256, 256);
               seen[seenN++] = ln;
              }
            FileSeek(h, 0, SEEK_END);
           }
         else
           {
            FileWriteString(h, "time,tf,layer,event,level,close,phaseAfter\n");
            FileSeek(h, 0, SEEK_END);
           }
         loaded = true;
         m_evCsvLoaded = true;
        }
      else
         FileSeek(h, 0, SEEK_END);

      for(int sl = 0; sl < HB_TF_COUNT * 2; sl++)
        {
         int tfIdx = sl % HB_TF_COUNT;
         ENUM_HB_LAYER layer = (sl < HB_TF_COUNT) ? HB_LAYER_MAIN : HB_LAYER_MINOR;
         int total = m_ph.EventCount(tfIdx, layer);
         int have = m_evCsvWritten[sl];
         int freshN = total - have;              // new events sit at k = 0..freshN-1
         for(int k = freshN - 1; k >= 0; k--)    // oldest of the new first
           {
            SHB_StructEvent e;
            if(!m_ph.GetEventAt(tfIdx, layer, k, e))
               continue;
            string row = IntegerToString((long)e.time) + ","
                         + EnumToString(e.tf) + ","
                         + IntegerToString((int)e.layer) + ","
                         + EventName(e.type) + ","
                         + DoubleToString(e.level, m_prof.Digits()) + ","
                         + DoubleToString(e.closePrice, m_prof.Digits()) + ","
                         + PhaseName(e.phaseAfter);
            bool dup = false;
            for(int j = 0; j < seenN; j++)
               if(seen[j] == row)
                 {
                  dup = true;
                  break;
                 }
            if(!dup)
               FileWriteString(h, row + "\n");
           }
         m_evCsvWritten[sl] = total;
        }
      FileClose(h);
     }

   //--- daily scorecard log (test 22) --------------------------------
   void LogScorecard()
     {
      if(m_data == NULL)
         return;
      m_zm.LogScorecard();
     }

   int ZoneCount() const { return(m_zm.ZoneCount()); }
  };

#endif // HUBOT_STRUCTUREENGINE_MQH
