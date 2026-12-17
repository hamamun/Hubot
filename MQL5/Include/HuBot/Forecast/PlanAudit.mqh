//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Forecast/PlanAudit.mqh                         |
//| HuBot - Part 6 (6.13): forecast calibration - the honest check    |
//| (D70). Records the FIRST plan with valid geometry per setup       |
//| (accepted or rejected), tracks it over the next AnalogWindowBars  |
//| closed M5 bars without look-ahead and labels TP_FIRST / SL_FIRST  |
//| / TIMEOUT (same-bar tie = SL_FIRST). Never creates orders.        |
//+------------------------------------------------------------------+
#ifndef HUBOT_FORECAST_PLANAUDIT_MQH
#define HUBOT_FORECAST_PLANAUDIT_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>

//+------------------------------------------------------------------+
//| CHB_PlanAudit                                                     |
//+------------------------------------------------------------------+
class CHB_PlanAudit
  {
private:
   struct PlanRec
     {
      int      setupId;
      int      dir;
      double   entry, sl, tp;
      double   p, ev, rr, dur;
      int      reason;                 // ENUM_HB_FORECAST_REASON
      datetime anchor;                 // setup confirm time
      int      bars;                   // window bars seen so far
      int      outcome;                // 0 pending, 1 TP, 2 SL, 3 TIMEOUT
     };
   PlanRec    m_recs[];
   int        m_n;
   CHB_InstrumentProfile *m_prof;
   CHB_ParamLibrary      *m_lib;
   CHB_Logger            *m_log;
   SHB_Params             m_p;
   string                 m_path;      // forecast_audit_<symbol>.csv
   bool                   m_fileOn;

   static string OutcomeName(const int o)
     {
      if(o == 1) return("TP_FIRST");
      if(o == 2) return("SL_FIRST");
      if(o == 3) return("TIMEOUT");
      return("PENDING");
     }

public:
   CHB_PlanAudit()
     {
      m_prof = NULL; m_lib = NULL; m_log = NULL;
      m_n = 0; m_fileOn = false;
     }
   ~CHB_PlanAudit() { ArrayFree(m_recs); }

   bool Init(CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib, CHB_Logger *log)
     {
      m_prof = prof; m_lib = lib; m_log = log;
      if(m_prof == NULL || m_lib == NULL)
         return(false);
      m_p      = m_lib.Get(m_prof.Class(), PERIOD_M5);
      m_path   = HB_FILES_DIR + "forecast_audit_" + HB_SanitizeName(m_prof.Symbol()) + ".csv";
      m_fileOn = true;                        // the CSV is allowed in the tester
      m_n      = 0;
      return(true);
     }

   //+---------------------------------------------------------------+
   //| first plan with valid geometry (a TP was determined) per setup |
   //+---------------------------------------------------------------+
   void RecordPlan(const SHB_Setup &setup, const SHB_Forecast &f,
                   const ENUM_HB_FORECAST_REASON why)
     {
      if(f.tp <= 0.0 || f.entry <= 0.0 || f.sl <= 0.0)
         return;                              // geometry not valid yet
      for(int i = 0; i < m_n; i++)
         if(m_recs[i].setupId == setup.id)
            return;                           // first plan only (6.13)
      PlanRec r;
      r.setupId = setup.id;
      r.dir     = setup.direction;
      r.entry   = f.entry;
      r.sl      = f.sl;
      r.tp      = f.tp;
      r.p       = f.p;
      r.ev      = f.ev;
      r.rr      = f.rr;
      r.dur     = (double)f.durationBars;
      r.reason  = (int)why;
      r.anchor  = setup.confirmTime;
      r.bars    = 0;
      r.outcome = 0;
      const int k = m_n;
      ArrayResize(m_recs, m_n + 1);
      m_recs[k] = r;
      m_n++;
      if(m_log != NULL)
         m_log.Debug("PLAN AUDIT recorded setup=" + IntegerToString(r.setupId)
                     + " reason=" + HB_ForecastReasonName(why)
                     + " rr=" + DoubleToString(r.rr, 2)
                     + " p=" + DoubleToString(r.p, 3));
     }

   //+---------------------------------------------------------------+
   //| closed M5 bar: advance every pending plan (no look-ahead)      |
   //+---------------------------------------------------------------+
   void OnNewBar(const ENUM_TIMEFRAMES tf)
     {
      if(tf != PERIOD_M5 || m_n == 0)
         return;
      const string sym = m_prof.Symbol();
      const datetime t = iTime(sym, PERIOD_M5, 1);          // newest closed bar
      const double barHi = iHigh(sym, PERIOD_M5, 1);
      const double barLo = iLow(sym, PERIOD_M5, 1);
      if(t == 0 || t == INVALID_HANDLE)
         return;
      for(int i = 0; i < m_n; i++)
        {
         PlanRec rec = m_recs[i];              // local copy (no element refs)
         if(rec.outcome != 0)
            continue;
         if(t <= rec.anchor)
            continue;                         // window starts on the next bar
         rec.bars++;
         //--- adverse checked first: a same-bar tie counts as SL_FIRST
         bool hitSL, hitTP;
         if(rec.dir > 0)
           {
            hitSL = (barLo <= rec.sl);
            hitTP = (barHi >= rec.tp);
           }
         else
           {
            hitSL = (barHi >= rec.sl);
            hitTP = (barLo <= rec.tp);
           }
         if(hitSL)
            rec.outcome = 2;
         else if(hitTP)
            rec.outcome = 1;
         else if(rec.bars >= m_p.analogWindowBars)
            rec.outcome = 3;                  // window closed: TIMEOUT
         m_recs[i] = rec;                     // write back
        }
     }
   //+---------------------------------------------------------------+
   //| calibration report (6.13): buckets vs observed + reject funnel |
   //+---------------------------------------------------------------+
   void Report(const string tag)
     {
      if(m_log == NULL)
         return;
      //--- predicted-odds buckets over records that carry an odds value
      const int NB = 5;
      string bName[5];                        // MQL5 needs a literal size
      bName[0] = "below 0.30"; bName[1] = "0.30-0.40"; bName[2] = "0.40-0.50";
      bName[3] = "0.50-0.60";  bName[4] = "above 0.60";
      int bN[5], bTP[5];
      for(int i = 0; i < NB; i++) { bN[i] = 0; bTP[i] = 0; }
      int rejN[13];
      for(int i = 0; i < 13; i++) rejN[i] = 0;
      double sumRR = 0.0, sumP = 0.0, sumEV = 0.0, sumDur = 0.0;
      int nRR = 0, nP = 0, nEV = 0, nDur = 0, nDone = 0, nPending = 0;
      for(int i = 0; i < m_n; i++)
        {
         const PlanRec r = m_recs[i];         // copy: no element refs
         if(r.outcome == 0) nPending++; else nDone++;
         if(r.p > 0.0)
           {
            int b = 4;
            if(r.p < 0.30) b = 0;
            else if(r.p < 0.40) b = 1;
            else if(r.p < 0.50) b = 2;
            else if(r.p < 0.60) b = 3;
            bN[b]++;
            if(r.outcome == 1) bTP[b]++;
            sumP += r.p; nP++;
           }
         if(r.reason != (int)HB_FR_OK && r.reason >= 0 && r.reason < 13)
            rejN[r.reason]++;
         if(r.rr > 0.0) { sumRR += r.rr; nRR++; }
         if(r.ev != 0.0) { sumEV += r.ev; nEV++; }
         if(r.dur > 0.0) { sumDur += r.dur; nDur++; }
        }
      m_log.Info("FORECAST AUDIT [" + tag + "] plans=" + IntegerToString(m_n)
                 + " done=" + IntegerToString(nDone)
                 + " pending=" + IntegerToString(nPending));
      for(int i = 0; i < NB; i++)
         if(bN[i] > 0)
            m_log.Info("FORECAST AUDIT [" + tag + "] bucket " + bName[i]
                       + " n=" + IntegerToString(bN[i])
                       + " tpFirst=" + IntegerToString(bTP[i])
                       + " share=" + DoubleToString(100.0 * bTP[i] / bN[i], 1) + "%");
      for(int i = 1; i < 13; i++)
         if(rejN[i] > 0)
            m_log.Info("FORECAST AUDIT [" + tag + "] rejected "
                       + HB_ForecastReasonName((ENUM_HB_FORECAST_REASON)i)
                       + " n=" + IntegerToString(rejN[i]));
      string pStr = "-";
      if(nP > 0)
         pStr = DoubleToString(sumP / nP, 3);
      string durStr = "-";
      if(nDur > 0)
         durStr = DoubleToString(sumDur / nDur, 1);
      if(nRR > 0)
         m_log.Info("FORECAST AUDIT [" + tag + "] avg rr=" + DoubleToString(sumRR / nRR, 2)
                    + " p=" + pStr
                    + " ev=" + DoubleToString(nEV > 0 ? sumEV / nEV : 0.0, 3) + "R"
                    + " duration=" + durStr
                    + " bars");
      WriteCsv();
     }

   //--- the CSV snapshot (6.13) --------------------------------------
   void WriteCsv()
     {
      if(!m_fileOn)
         return;
      int h = FileOpen(m_path, FILE_WRITE | FILE_TXT | FILE_ANSI, ',', CP_ACP);
      if(h == INVALID_HANDLE)
        {
         if(m_log != NULL)
            m_log.Error("PlanAudit: cannot write " + m_path);
         return;
        }
      FileWrite(h, "setupId", "direction", "entry", "sl", "tp", "p", "ev", "rr",
                "durationBars", "reason", "outcome", "barsSeen", "confirmTime");
      for(int i = 0; i < m_n; i++)
        {
         const PlanRec r = m_recs[i];         // copy: no element refs
         FileWrite(h, IntegerToString(r.setupId), IntegerToString(r.dir),
                   DoubleToString(r.entry, 8), DoubleToString(r.sl, 8),
                   DoubleToString(r.tp, 8), DoubleToString(r.p, 4),
                   DoubleToString(r.ev, 4), DoubleToString(r.rr, 3),
                   IntegerToString((int)r.dur),
                   HB_ForecastReasonName((ENUM_HB_FORECAST_REASON)r.reason),
                   OutcomeName(r.outcome), IntegerToString(r.bars),
                   TimeToString(r.anchor, TIME_DATE | TIME_SECONDS));
        }
      FileClose(h);
     }
  };

#endif // HUBOT_FORECAST_PLANAUDIT_MQH
