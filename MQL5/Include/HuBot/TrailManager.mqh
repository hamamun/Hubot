//+------------------------------------------------------------------+
//| TrailManager.mqh  -  Part 8 (8.1 picker, 8.2/8.3 floors)         |
//| Trail-stop profile picker and the five stop floors F1-F5.         |
//| HARD RULE (8.4): compute only - never sends, modifies or closes.   |
//| The TradeManager applies DesiredStop through the unchanged 7.4.2  |
//| rules (forward only, min step TrailMinStepLegs x L15, once per    |
//| bar, stops/freeze respected, take profit never moved).            |
//+------------------------------------------------------------------+
#ifndef HUBOT_TRAILMANAGER_MQH
#define HUBOT_TRAILMANAGER_MQH

#include "Config.mqh"
#include "Logger.mqh"
#include "InstrumentProfile.mqh"
#include "Calibrator.mqh"
#include "ParamLibrary.mqh"
#include "DataManager.mqh"
#include "StructureEngine.mqh"

//+------------------------------------------------------------------+
//| 8.7: profile names for logs and the trades CSV                    |
//+------------------------------------------------------------------+
string ProfileName(const ENUM_HB_TRAIL_PROFILE p)
  {
   switch(p)
     {
      case HB_TRAIL_PATIENT: return("PATIENT");
      case HB_TRAIL_GUARDED: return("GUARDED");
      case HB_TRAIL_NOTRAIL: return("NOTRAIL");
      case HB_TRAIL_NONE:    break;
     }
   return("NONE");
  }

//+------------------------------------------------------------------+
//| Part 8: trail profiles and stop floors                            |
//+------------------------------------------------------------------+
class CHB_TrailManager
  {
private:
   CHB_DataManager      *m_data;
   CHB_InstrumentProfile *m_prof;
   CHB_StructureEngine  *m_struct;
   CHB_Calibrator       *m_cal;
   CHB_ParamLibrary     *m_lib;
   CHB_Logger           *m_log;
   SHB_Params            m_p;
   string                m_pickReason;

   //--- the five floors of 8.3; fl[] is resized to 5, 0.0 = inactive;
   //| why[] (optional) gets the Describe() text of each active floor
   double ComputeFloors(const SHB_TradeState &t, double &fl[], string &why[])
     {
      ArrayResize(fl, 5);
      ArrayResize(why, 5);
      for(int i = 0; i < 5; i++)
        {
         fl[i] = 0.0;
         why[i] = "";
        }
      if(m_prof == NULL || m_cal == NULL || m_lib == NULL)
         return(0.0);
      const int digits = m_prof.Digits();
      //--- 8.2: the trail is asleep until break-even (and a profile is required)
      if(!t.beDone || t.trailProfile == HB_TRAIL_NONE)
         return(0.0);
      const int dir = (t.direction == -1 ? -1 : 1);
      const double S0 = t.plan.stopDist;
      if(S0 <= 0.0 || t.entryActual <= 0.0)
         return(0.0);
      const double entry = t.entryActual;
      const double mfe   = t.mfeR * S0;               // MFE in price units
      const double D     = dir * (t.plan.tp - entry); // planned distance to the target
      const double best  = entry + dir * mfe;         // best price reached (8.3)
      const double spread = (double)SymbolInfoInteger(m_prof.Symbol(), SYMBOL_SPREAD)
                            * m_prof.Point();
      const bool pat = (t.trailProfile == HB_TRAIL_PATIENT);
      const bool grd = (t.trailProfile == HB_TRAIL_GUARDED);

      //--- F1 break-even: entry +/- BEOffset (spread + beOffsetThickMult x ZoneThicknessRef(M5))
      const double beOff = spread + m_p.beOffsetThickMult * m_cal.ZoneThickRef(0);
      fl[0] = entry + dir * beOff;
      why[0] = "floor F1 break-even (entry + BEOffset = "
               + DoubleToString(fl[0], digits) + ")";

      //--- F2 structure trail (PATIENT, GUARDED): M5 minor swings formed after
      //| the fill plus M15 main swings beyond the current stop, best minus buffer
      if(pat || grd)
        {
         const double buf = m_cal.PenFallback(0) + spread;
         bool  have = false;
         double cand = 0.0;
         SHB_Swing sw[];
         const int ns = (m_struct != NULL)
                        ? m_struct.GetSwings(PERIOD_M5, HB_LAYER_MINOR, sw, 16, false) : 0;
         for(int k = 0; k < ns; k++)
           {
            if(sw[k].time <= t.fillTime)             // formed after the fill (rule 6)
               continue;
            if(dir > 0 && sw[k].type == HB_SWING_LOW)
              {
               if(!have || sw[k].price > cand) { cand = sw[k].price; have = true; }
              }
            if(dir < 0 && sw[k].type == HB_SWING_HIGH)
              {
               if(!have || sw[k].price < cand) { cand = sw[k].price; have = true; }
              }
           }
         SHB_Swing sw15[];
         const int n15 = (m_struct != NULL)
                         ? m_struct.GetSwings(PERIOD_M15, HB_LAYER_MAIN, sw15, 16, false) : 0;
         for(int k = 0; k < n15; k++)
           {
            //--- M15 main candidates sit beyond the current stop (tighter side)
            if(dir > 0 && sw15[k].type == HB_SWING_LOW && sw15[k].price > t.slCurrent)
              {
               if(!have || sw15[k].price > cand) { cand = sw15[k].price; have = true; }
              }
            if(dir < 0 && sw15[k].type == HB_SWING_HIGH && sw15[k].price < t.slCurrent)
              {
               if(!have || sw15[k].price < cand) { cand = sw15[k].price; have = true; }
              }
           }
         if(have)
           {
            fl[1] = cand - dir * buf;
            why[1] = "floor F2 structure trail (swing - TrailBuffer = "
                     + DoubleToString(fl[1], digits) + ")";
           }
        }

      //--- F3 leash (PATIENT, GUARDED): best - depth x S0 once the activation is reached
      if(pat || grd)
        {
         const double act = pat ? m_p.leashActivateA : m_p.leashActivateB;
         const double dep = pat ? m_p.leashDepthA    : m_p.leashDepthB;
         if(act > 0.0 && dep > 0.0 && t.mfeR >= act)
           {
            fl[2] = best - dir * dep * S0;
            why[2] = "floor F3 leash (best - " + DoubleToString(dep, 2)
                     + "R = " + DoubleToString(fl[2], digits) + ")";
           }
        }

      //--- F4 stairs (PATIENT, GUARDED): the highest reached lock keeps its value
      if(pat || grd)
        {
         double lock1, keep1, lock2, keep2, lock3, keep3;
         if(pat)
           {
            lock1 = m_p.stairLockA1; keep1 = m_p.stairKeepA1;
            lock2 = m_p.stairLockA2; keep2 = m_p.stairKeepA2;
            lock3 = 0.0;             keep3 = 0.0;
           }
         else
           {
            lock1 = m_p.stairLockB1; keep1 = m_p.stairKeepB1;
            lock2 = m_p.stairLockB2; keep2 = m_p.stairKeepB2;
            lock3 = m_p.stairLockB3; keep3 = m_p.stairKeepB3;
           }
         double keep = 0.0;
         if(lock3 > 0.0 && t.mfeR >= lock3)      { fl[3] = entry + dir * keep3 * S0; keep = keep3; }
         else if(lock2 > 0.0 && t.mfeR >= lock2) { fl[3] = entry + dir * keep2 * S0; keep = keep2; }
         else if(lock1 > 0.0 && t.mfeR >= lock1) { fl[3] = entry + dir * keep1 * S0; keep = keep1; }
         if(keep > 0.0)
            why[3] = "floor F4 stairs (keep " + DoubleToString(keep, 2)
                     + "R = " + DoubleToString(fl[3], digits) + ")";
        }

      //--- F5 near-target (all profiles): lock part of the already-proved move
      if(D > 0.0 && mfe > 0.0)
        {
         double keepShare = 0.0;
         if(mfe >= m_p.nearTargetShare2 * D)
           { fl[4] = entry + dir * m_p.nearTargetKeep2 * mfe; keepShare = m_p.nearTargetKeep2; }
         else if(mfe >= m_p.nearTargetShare1 * D)
           { fl[4] = entry + dir * m_p.nearTargetKeep1 * mfe; keepShare = m_p.nearTargetKeep1; }
         if(keepShare > 0.0)
            why[4] = "floor F5 near-target (" + DoubleToString(keepShare, 2)
                     + " x mfe = " + DoubleToString(fl[4], digits) + ")";
        }

      //--- desiredStop = max of the active floors for a buy (mirrored for a sell)
      double want = fl[0];
      for(int i = 1; i < 5; i++)
        {
         if(fl[i] <= 0.0)
            continue;
         if(dir > 0)
            want = MathMax(want, fl[i]);
         else
            want = MathMin(want, fl[i]);
        }
      return(want);
     }

public:
   CHB_TrailManager() : m_data(NULL), m_prof(NULL), m_struct(NULL), m_cal(NULL),
                        m_lib(NULL), m_log(NULL) {}
   //--- 8.4 exact interface: Init(data, profile, structure, cal, lib, log)
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof,
             CHB_StructureEngine *structure, CHB_Calibrator *cal,
             CHB_ParamLibrary *lib, CHB_Logger *log)
     {
      m_data   = data;
      m_prof   = prof;
      m_struct = structure;
      m_cal    = cal;
      m_lib    = lib;
      m_log    = log;
      if(m_lib != NULL && m_prof != NULL)
         m_p = m_lib.Get(m_prof.Class(), PERIOD_M5);
      m_pickReason = "";
      return(m_prof != NULL && m_cal != NULL && m_lib != NULL);
     }

   //--- 8.1: once at fill - M30 phase x ER rank; logged by the caller with
   //| the ticket and direction (PickProfile itself has neither)
   ENUM_HB_TRAIL_PROFILE PickProfile()
     {
      m_pickReason = "";
      if(m_prof == NULL || m_cal == NULL || m_lib == NULL)
        {
         m_pickReason = "(M30 UNDEFINED, ER rank n/a)";
         return(HB_TRAIL_GUARDED);
        }
      //--- M30 phase (Part 2 structure)
      SHB_PhaseInfo ph;
      ZeroMemory(ph);
      ENUM_HB_PHASE phase = HB_PHASE_UNDEFINED;
      if(m_struct != NULL && m_struct.GetPhase(PERIOD_M30, HB_LAYER_MAIN, ph))
         phase = ph.phase;
      //--- ER(10) on closed M30 bars, built exactly like the Calibrator's
      //| distribution (rates[0] = latest closed bar, erPeriod window)
      const int per = (m_p.erPeriod > 0 ? m_p.erPeriod : 10);
      double c[];
      ArrayResize(c, per + 1);
      bool ok = true;
      for(int i = 0; i <= per; i++)
        {
         c[i] = iClose(m_prof.Symbol(), PERIOD_M30, i + 1);   // shift 1 = closed
         if(c[i] == 0.0) { ok = false; break; }
        }
      double er = 0.0;
      if(ok)
        {
         double denom = 0.0;
         for(int k = 0; k < per; k++)
            denom += MathAbs(c[k] - c[k + 1]);
         er = (denom > 0.0) ? MathAbs(c[0] - c[per]) / denom : 0.0;
        }
      //--- rank inside the symbol's own distribution; -1 = not built (NA)
      const double rank = (ok && m_cal != NULL) ? m_cal.RankER(2, er) : -1.0;
      const string phaseName =
         phase == HB_PHASE_UPTREND    ? "M30 UPTREND" :
         phase == HB_PHASE_DOWNTREND  ? "M30 DOWNTREND" :
         phase == HB_PHASE_RANGE      ? "M30 RANGE" :
         phase == HB_PHASE_TRANSITION ? "M30 TRANSITION" : "M30 UNDEFINED";
      m_pickReason = "(" + phaseName + ", ER rank "
                     + (rank < 0.0 ? "n/a" : DoubleToString(rank, 2)) + ")";
      //--- the 8.1 table (NA ranks count as choppy -> GUARDED)
      if(phase == HB_PHASE_RANGE)
         return(HB_TRAIL_NOTRAIL);
      if(phase == HB_PHASE_UPTREND || phase == HB_PHASE_DOWNTREND)
         return((rank >= 0.0 && rank >= m_p.chopThreshold) ? HB_TRAIL_PATIENT
                                                           : HB_TRAIL_GUARDED);
      return(HB_TRAIL_GUARDED);   // TRANSITION / UNDEFINED
     }

   string PickReason() const { return(m_pickReason); }

   //--- 8.4: the stop the floors ask for right now (0.0 = nothing to do)
   double DesiredStop(const SHB_TradeState &t)
     {
      double fl[];
      string why[];
      return(ComputeFloors(t, fl, why));
     }

   //--- 8.7: the floor that governs the desired stop, e.g.
   //| "floor F5 near-target (0.60 x mfe = 1.08776)" - written to the log
   //| whenever the stop moves
   string Describe(const SHB_TradeState &t)
     {
      double fl[];
      string why[];
      const double want = ComputeFloors(t, fl, why);
      if(want <= 0.0)
         return("");
      int gov = -1;
      for(int i = 0; i < 5; i++)
         if(fl[i] > 0.0 && MathAbs(fl[i] - want) <= m_prof.Point())
            gov = i;                       // the floor equal to the desired stop
      if(gov < 0 || why[gov] == "")
         return("");
      return(why[gov]);
     }
  };

#endif // HUBOT_TRAILMANAGER_MQH
