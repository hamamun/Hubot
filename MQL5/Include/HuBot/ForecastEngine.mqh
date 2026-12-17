//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/ForecastEngine.mqh                             |
//| HuBot - Part 6 facade: turns one CONFIRMED setup into one trade   |
//| plan (entry, stop, single take profit, odds, size, duration) or   |
//| says "not tradable, because..." with a coded reason (6.1).        |
//| Build never sends or modifies an order (builder rule, D48 too).   |
//+------------------------------------------------------------------+
#ifndef HUBOT_FORECASTENGINE_MQH
#define HUBOT_FORECASTENGINE_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\CandleReader.mqh>
#include <HuBot\AnalogStats.mqh>
#include <HuBot\Forecast\StopPlanner.mqh>
#include <HuBot\Forecast\TargetPlanner.mqh>
#include <HuBot\Forecast\EntryPlanner.mqh>
#include <HuBot\Forecast\LotSizer.mqh>

//--- one candidate plan's evaluation (gates F1..F5) ------------------
struct SHB_PlanEval
  {
   bool     pass;
   ENUM_HB_FORECAST_REASON why;
   double   sl, S, tp, D, rr, p, ev;
   ENUM_HB_OBST_KIND tpKind;
   bool     tpCapped;
   SHB_AnalogQuery q;
   double   capDist;
   double   penBuf, spreadBuf;
   double   entryPx;
  };

//+------------------------------------------------------------------+
//| CHB_ForecastEngine                                                |
//+------------------------------------------------------------------+
class CHB_ForecastEngine
  {
private:
   CHB_DataManager        *m_data;
   CHB_InstrumentProfile  *m_prof;
   CHB_ParamLibrary       *m_lib;
   CHB_Calibrator         *m_cal;
   CHB_StructureEngine    *m_struct;
   CHB_CandleReader       *m_candles;
   CHB_AnalogStats        *m_analogs;
   CHB_Logger             *m_log;
   SHB_Params              m_p;
   CHB_StopPlanner         m_stop;
   CHB_TargetPlanner       m_target;
   CHB_EntryPlanner        m_entry;
   CHB_LotSizer            m_lot;

   //+---------------------------------------------------------------+
   //| gates F1..F5 for one candidate entry price (6.6)               |
   //+---------------------------------------------------------------+
   SHB_PlanEval EvalPlan(const SHB_Setup &setup, const double entryPx,
                         const double spread, const double sl0,
                         const double l15)
     {
      SHB_PlanEval e;
      e.pass = false; e.why = HB_FR_OK;
      e.sl = sl0; e.S = 0.0; e.tp = 0.0; e.D = 0.0; e.rr = 0.0;
      e.p = 0.0; e.ev = 0.0;
      e.tpKind = HB_OBS_CAP_ONLY; e.tpCapped = false;
      e.capDist = 0.0; e.penBuf = 0.0; e.spreadBuf = 0.0;
      e.entryPx = entryPx;
      e.q.n = 0; e.q.level = 4; e.q.p = 0.0; e.q.pEmp = 0.0;
      e.q.capLegs65 = 0.0; e.q.durationBars = 0; e.q.coldStart = true;
      //--- F1: stop at the invalidation point, stops level, min/max
      e.sl = sl0;
      m_stop.PushToStopsLevel(entryPx, e.sl);
      e.S = MathAbs(entryPx - e.sl);
      if(e.S <= 0.0)        { e.why = HB_FR_INVALID_PLAN; return(e); }
      if(e.S > m_stop.MaxStop())  { e.why = HB_FR_STOP_TOO_WIDE; return(e); }
      if(e.S < m_stop.MinStop(spread)) { e.why = HB_FR_STOP_TOO_TIGHT; return(e); }
      //--- F2: spread (fraction of S + the symbol's percentile)
      if(spread > m_p.spreadMaxFracOfStop * e.S) { e.why = HB_FR_SPREAD_HIGH; return(e); }
      const double sprPct = m_cal.SpreadPercentile(1, m_p.spreadPctLimit);
      if(sprPct > 0.0 && spread > sprPct) { e.why = HB_FR_SPREAD_HIGH; return(e); }
      //--- probe query: level / cold start / reach cap are independent
      //|  of D (the sample set depends on similarity only, 6.2.3)
      const double sQ = MathMax((e.S - spread) / l15, 1e-9);
      e.q = m_analogs.Query(setup, 1.0, sQ);          // D probe = 1.0 leg
      e.capDist = e.q.capLegs65 * l15;
      //--- F3: obstacles + the one take profit (6.4), with the cap
      const double horizon = MathMax(3.0 * e.S, e.capDist + m_target.ApproachGap());
      m_target.Collect(setup, entryPx, horizon);
      if(!m_target.Compute(setup, entryPx, e.S, e.capDist,
                           e.tp, e.tpKind, e.tpCapped, e.why))
         return(e);                                   // HARD_OBSTACLE/NO_TARGET/NOT_REACHABLE
      e.D = (double)setup.direction * (e.tp - entryPx);
      if(e.D < m_p.rrMin * e.S) { e.why = HB_FR_RR_LOW; return(e); }   // after inward rounding
      e.rr = e.D / e.S;
      //--- odds (6.6): spread-aware chart distances, conservative grids
      const double dQ = (e.D + spread) / l15;
      if(dQ > m_p.favGrid[7]) { e.why = HB_FR_NOT_REACHABLE; return(e); }  // > 3.0 legs (6.2.3)
      e.q = m_analogs.Query(setup, dQ, sQ);
      e.p = e.q.p;
      e.ev = e.p * e.rr - (1.0 - e.p);
      //--- F5: expected value
      if(e.ev < m_p.evMin) { e.why = HB_FR_EV_LOW; return(e); }
      e.penBuf = m_stop.PenBuffer(setup);
      e.spreadBuf = MathAbs(spread);
      e.pass = true;
      return(e);
     }

public:
   CHB_ForecastEngine()
     {
      m_data = NULL; m_prof = NULL; m_lib = NULL; m_cal = NULL;
      m_struct = NULL; m_candles = NULL; m_analogs = NULL; m_log = NULL;
     }

   //+---------------------------------------------------------------+
   //| Init (6.11): exact signature                                   |
   //+---------------------------------------------------------------+
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *profile, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_StructureEngine *structure, CHB_CandleReader *candles,
             CHB_AnalogStats *analogs, CHB_Logger *log)
     {
      m_data = data; m_prof = profile; m_lib = lib; m_cal = cal;
      m_struct = structure; m_candles = candles; m_analogs = analogs; m_log = log;
      if(m_data == NULL || m_prof == NULL || m_lib == NULL || m_cal == NULL
         || m_struct == NULL || m_candles == NULL || m_analogs == NULL || m_log == NULL)
         return(false);
      m_p = m_lib.Get(m_prof.Class(), PERIOD_M5);
      if(!m_stop.Init(m_data, m_prof, m_lib, m_cal, m_struct, m_log))   return(false);
      if(!m_target.Init(m_data, m_prof, m_lib, m_cal, m_struct, m_log)) return(false);
      if(!m_entry.Init(m_data, m_prof, m_lib, m_cal, m_log))            return(false);
      if(!m_lot.Init(m_data, m_prof, m_lib, m_log))                     return(false);
      return(true);
     }

   //+---------------------------------------------------------------+
   //| Build (6.1): one plan or one coded rejection                  |
   //+---------------------------------------------------------------+
   bool Build(const SHB_Setup &setup, SHB_Forecast &out, ENUM_HB_FORECAST_REASON &why)
     {
      //--- fresh record with the setup identity (6.10)
      out.setupId      = setup.id;
      out.direction    = setup.direction;
      out.confidence   = setup.confidence;
      out.tier         = setup.tier;
      out.zoneId       = (setup.anchorKind == HB_ANCHOR_ZONE ? setup.anchorId : -1);
      out.entryType    = HB_ENTRY_MARKET;
      out.entry = 0.0; out.sl = 0.0; out.tp = 0.0;
      out.stopDist = 0.0; out.penBuf = 0.0; out.spreadBuf = 0.0;
      out.tpKind = HB_OBS_CAP_ONLY; out.tpCapped = false;
      out.rr = 0.0; out.p = 0.0; out.ev = 0.0;
      out.analogN = 0; out.analogLevel = 4; out.coldStart = true;
      out.riskPct = 0.0; out.riskMoney = 0.0; out.riskMult = setup.riskMult;
      out.lots = 0.0;
      out.durationBars = 0; out.timeStopBars = 0; out.progressLevel = 0.0;
      out.expiryBars = 0; out.expiry = 0; out.cancelLevel = 0.0;
      out.reasons = "";
      why = HB_FR_OK;
      //--- step 1: reference prices (6.1)
      m_entry.BeginSession();
      const double spread = m_entry.Spread();
      const int dir = setup.direction;
      const double l15 = m_cal.MedLegAmp(1);
      if(l15 <= 0.0 || spread < 0.0)          { why = HB_FR_INVALID_PLAN; return(false); }
      //--- step 2: the stop from the invalidation point (6.3, D63)
      const double sl0 = m_stop.SlFromExtreme(setup, spread);
      //--- step 3: entry candidates (6.5)
      const double marketPx = m_entry.MarketEntry(dir);
      if(marketPx <= 0.0)                     { why = HB_FR_INVALID_PLAN; return(false); }
      double limitPx = 0.0;
      const bool limitAvail = m_entry.LimitCandidate(setup, spread, limitPx);
      //--- steps 4-5: obstacles/TP + odds for each candidate (6.4/6.6)
      SHB_PlanEval evM = EvalPlan(setup, marketPx, spread, sl0, l15);
      SHB_PlanEval evL;
      evL.pass = false; evL.why = HB_FR_NO_TARGET; evL.tp = 0.0;
      evL.sl = 0.0; evL.S = 0.0; evL.D = 0.0; evL.rr = 0.0; evL.p = 0.0; evL.ev = 0.0;
      evL.tpKind = HB_OBS_CAP_ONLY; evL.tpCapped = false; evL.capDist = 0.0;
      evL.penBuf = 0.0; evL.spreadBuf = 0.0; evL.entryPx = 0.0;
      evL.q.n = 0; evL.q.level = 4; evL.q.p = 0.0; evL.q.pEmp = 0.0;
      evL.q.capLegs65 = 0.0; evL.q.durationBars = 0; evL.q.coldStart = true;
      if(limitAvail)
         evL = EvalPlan(setup, limitPx, spread, sl0, l15);
      if(!evM.pass && evM.why == HB_FR_OK) evM.why = HB_FR_INVALID_PLAN;
      if(!evL.pass && evL.why == HB_FR_OK) evL.why = HB_FR_INVALID_PLAN;
      //--- step 3 choice: the table of 6.5 (F6)
      const double ext = m_entry.Extension(setup, marketPx);
      ENUM_HB_ENTRY_TYPE type = HB_ENTRY_MARKET;
      if(!m_entry.Choose(evM.pass, evM.why, ext, limitAvail, evL.pass,
                         setup.retestHeld, type, why))
        {
         FillPartial(setup, out, evM, spread, why);
         return(false);                        // CHASING or the market's reason
        }
      SHB_PlanEval ch = (type == HB_ENTRY_MARKET ? evM : evL);   // copy
      out.entryType = type;
      out.entry = ch.entryPx;
      out.sl = ch.sl; out.tp = ch.tp;
      out.stopDist = ch.S;
      out.penBuf = ch.penBuf; out.spreadBuf = ch.spreadBuf;
      out.tpKind = ch.tpKind; out.tpCapped = ch.tpCapped;
      out.rr = ch.rr; out.p = ch.p; out.ev = ch.ev;
      out.analogN = ch.q.n; out.analogLevel = ch.q.level;
      out.coldStart = ch.q.coldStart;
      //--- step 8: lot size (6.8, F7 - before F8 by the gate table)
      ENUM_HB_FORECAST_REASON lotWhy = HB_FR_OK;
      if(!m_lot.Size(setup, ch.entryPx, ch.sl, ch.q.coldStart,
                     out.riskPct, out.riskMoney, out.lots, lotWhy))
        {
         why = lotWhy;
         return(false);                        // tp is set: geometry is valid
        }
      //--- F8: cold start needs the extra confidence
      if(ch.q.coldStart
         && setup.confidence < setup.confirmThresholdEff + m_p.coldStartAdd)
        {
         why = HB_FR_COLD_START_CONFIDENCE;
         return(false);
        }
      //--- F9: sanity - SL on the loss side, TP on the profit side
      const double dSl = (double)dir * (ch.entryPx - ch.sl);
      const double dTp = (double)dir * (ch.tp - ch.entryPx);
      if(dSl <= 0.0 || dTp <= 0.0 || ch.sl <= 0.0 || ch.tp <= 0.0)
        {
         why = HB_FR_INVALID_PLAN;
         return(false);
        }
      //--- step 7: duration and time stop (6.7)
      out.durationBars = ch.q.durationBars;
      out.timeStopBars = ch.q.durationBars;
      out.progressLevel = NormalizeDouble(ch.entryPx + 0.5 * (double)dir * ch.D,
                                          m_prof.Digits());
      //--- limit order terms (6.5)
      if(type == HB_ENTRY_LIMIT)
        {
         out.expiryBars = m_p.limitExpiryBars;
         out.expiry = (datetime)(TimeCurrent() + (long)out.expiryBars * PeriodSeconds(PERIOD_M5));
        }
      else
        {
         out.expiryBars = 0;
         out.expiry = 0;
        }
      out.cancelLevel = ch.tp;
      //--- step 9: compose the reasons text (6.10)
      out.reasons = Explain(out);
      why = HB_FR_OK;
      return(true);
     }

   //--- copy a post-TP evaluation into the record for the audit ------
   void FillPartial(const SHB_Setup &setup, SHB_Forecast &out,
                    const SHB_PlanEval &e, const double spread,
                    const ENUM_HB_FORECAST_REASON why)
     {
      if(e.tp <= 0.0 || e.entryPx <= 0.0)
         return;                               // no valid geometry yet
      out.entryType = HB_ENTRY_MARKET;
      out.entry = e.entryPx;
      out.sl = e.sl; out.tp = e.tp;
      out.stopDist = e.S;
      out.penBuf = m_stop.PenBuffer(setup);                      // still valid
      out.spreadBuf = MathAbs(spread);
      out.tpKind = e.tpKind; out.tpCapped = e.tpCapped;
      out.rr = e.rr; out.p = e.p; out.ev = e.ev;
      out.analogN = e.q.n; out.analogLevel = e.q.level;
      out.coldStart = e.q.coldStart;
      out.durationBars = e.q.durationBars;
      out.timeStopBars = e.q.durationBars;
      out.reasons = HB_ForecastReasonName(why);
     }

   //+---------------------------------------------------------------+
   //| Explain (6.11): the human-readable reasons text                |
   //+---------------------------------------------------------------+
   string Explain(const SHB_Forecast &f)
     {
      const string dirS = (f.direction > 0 ? "BUY" : "SELL");
      const string entS = (f.entryType == HB_ENTRY_MARKET ? "MARKET" : "LIMIT");
      string kindS;
      switch(f.tpKind)
        {
         case HB_OBS_ZONE:          kindS = "zone"; break;
         case HB_OBS_PREV_DAY_WEEK: kindS = "previous day/week level"; break;
         case HB_OBS_SWING:         kindS = "swing extreme"; break;
         case HB_OBS_FIB:           kindS = "Fibonacci retracement of the prior leg"; break;
         case HB_OBS_MIDRANGE:      kindS = "range midpoint"; break;
         default:                   kindS = "analog reach cap"; break;
        }
      if(f.tpCapped && f.tpKind != HB_OBS_CAP_ONLY)
         kindS += ", capped by the analog reach cap";
      const string tierS = (f.tier == HB_TIER_APLUS ? "A+"
                           : f.tier == HB_TIER_A ? "A"
                           : f.tier == HB_TIER_B ? "B" : "-");
      const int digits = m_prof.Digits();
      string s = dirS + " " + entS + " " + DoubleToString(f.entry, digits)
                 + ": SL " + DoubleToString(f.sl, digits)
                 + " (poke " + DoubleToString(f.penBuf, digits)
                 + " + spread " + DoubleToString(f.spreadBuf, digits) + ")"
                 + "; TP " + DoubleToString(f.tp, digits) + " (" + kindS + ")"
                 + "; RR " + DoubleToString(f.rr, 2)
                 + "; p(TP before SL) " + DoubleToString(f.p, 2)
                 + " from " + IntegerToString(f.analogN) + " analogs (level "
                 + IntegerToString(f.analogLevel) + ")"
                 + ", EV " + (f.ev >= 0.0 ? "+" : "") + DoubleToString(f.ev, 2) + "R"
                 + "; about " + IntegerToString(f.durationBars) + " M5 bars"
                 + "; risk " + DoubleToString(f.riskPct, 2) + "% (tier " + tierS + ")"
                 + ", " + DoubleToString(f.lots, 2) + " lots";
      if(f.coldStart)
         s += " [cold start]";
      return(s);
     }
  };

#endif // HUBOT_FORECASTENGINE_MQH
