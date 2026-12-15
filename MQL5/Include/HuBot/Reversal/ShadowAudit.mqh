//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Reversal/ShadowAudit.mqh                              |
//| HuBot - Part 4, section 4.7.5 (D53): shadow trades. When a setup  |
//| passes G1..G3 and reaches the BASE confirm score but is held back |
//| only by a wait or by caution, HuBot records a paper result: entry |
//| = the bar close, R = |entry - candidateExtreme| (at least 3 x     |
//| median spread), tracked for ShadowWindowBars closed M5 bars with  |
//| no look-ahead: WIN (+1.5R before -1.0R), LOSS (adverse first),    |
//| else TIMEOUT. If both bounds are touched inside one bar the       |
//| adverse side is counted first (conservative). Shadow trades NEVER |
//| place orders - they exist to answer "do the blocks protect money  |
//| or just cost opportunities?" (decision guide: >50% win at 30+     |
//| samples = block too hard, <35% = protective). Output: Experts log |
//| at each daily calibration and at the end of a run, plus           |
//| shadow_<symbol>.csv (one row per resolved shadow).                |
//+------------------------------------------------------------------+
#ifndef HUBOT_REVERSAL_SHADOWAUDIT_MQH
#define HUBOT_REVERSAL_SHADOWAUDIT_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\Reversal\SetupBook.mqh>

#define HB_SHADOW_SLOTS 64
#define HB_SH_OPEN   0
#define HB_SH_WIN    1
#define HB_SH_LOSS   2
#define HB_SH_TIMEOUT 3

//+------------------------------------------------------------------+
//| CHB_ShadowAudit                                                    |
//+------------------------------------------------------------------+
class CHB_ShadowAudit
  {
private:
   struct SShadow
     {
      int      setupId;
      int      dir;
      datetime entryTime;
      double   entry;
      double   r;              // risk unit (>= 3 x median spread)
      int      waitMask;
      int      cautionMask;
      int      barsLeft;
      double   bestExcursionR; // best favorable excursion in R
      int      result;         // HB_SH_*
      datetime endTime;
      string   reasons;
      //--- Part 5 (5.12): reference-trade extras (every CONFIRMED setup)
      bool     ref;
      double   s[7];           // indicator scores at confirmation
      double   ind;            // IND at confirmation
      double   pa;             // PA at confirmation
     };

   SShadow    m_sh[HB_SHADOW_SLOTS];
   int        m_n;             // slots used (grows to the cap)
   int        m_rot;           // overwrite cursor once the ring is full
   int        m_seenId[HB_SHADOW_SLOTS];   // one shadow per setup id
   int        m_seenN;
   int        m_seenRefId[HB_SHADOW_SLOTS]; // one reference per setup id (5.12)
   int        m_seenRefN;
   CHB_Calibrator *m_cal;
   CHB_ParamLibrary *m_p;
   CHB_Logger *m_log;
   string     m_symbol;
   string     m_csvPath;
   string     m_auditPath;    // indicators_audit_<symbol>.csv (5.12)
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   SHB_Params m_p5;            // M5 params (thresholds, window)

   int Tfi(const ENUM_TIMEFRAMES tf) const
     {
      if(tf == PERIOD_M15) return(1);
      if(tf == PERIOD_M30) return(2);
      return(0);
     }

   bool AlreadySeen(const int setupId) const
     {
      int n = m_seenN;
      if(n > HB_SHADOW_SLOTS)
         n = HB_SHADOW_SLOTS;
      for(int i = 0; i < n; i++)
         if(m_seenId[i] == setupId)
            return(true);
      return(false);
     }

   bool AlreadySeenRef(const int setupId) const
     {
      int n = m_seenRefN;
      if(n > HB_SHADOW_SLOTS)
         n = HB_SHADOW_SLOTS;
      for(int i = 0; i < n; i++)
         if(m_seenRefId[i] == setupId)
            return(true);
      return(false);
     }

   //--- Part 5 (5.12): one row per resolved reference trade, with s1..s7
   void AppendAuditCsv(const SShadow &s)
     {
      int h = FileOpen(m_auditPath, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI,
                       '\n', CP_ACP);
      if(h == INVALID_HANDLE)
         return;
      FileSeek(h, 0, SEEK_END);
      if(FileSize(h) == 0)
         FileWriteString(h, "setupId,dir,entryTime,entry,R,exitTime,result,bestR,"
                            "ind,pa,s1,s2,s3,s4,s5,s6,s7,reasons\n");
      string res = (s.result == HB_SH_WIN) ? "WIN"
                   : (s.result == HB_SH_LOSS) ? "LOSS" : "TIMEOUT";
      string line = IntegerToString(s.setupId) + ","
                    + IntegerToString(s.dir) + ","
                    + TimeToString(s.entryTime, TIME_DATE | TIME_SECONDS) + ","
                    + DoubleToString(s.entry, 5) + ","
                    + DoubleToString(s.r, 5) + ","
                    + TimeToString(s.endTime, TIME_DATE | TIME_SECONDS) + ","
                    + res + ","
                    + DoubleToString(s.bestExcursionR, 3) + ","
                    + DoubleToString(s.ind, 1) + ","
                    + DoubleToString(s.pa, 1);
      for(int i = 0; i < 7; i++)
         line += "," + DoubleToString(s.s[i], 2);
      line += "," + s.reasons + "\n";
      FileWriteString(h, line);
      FileClose(h);
     }

   void AppendCsv(const SShadow &s)
     {
      if(s.ref)
        {
         AppendAuditCsv(s);
         return;
        }
      int h = FileOpen(m_csvPath, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI,
                       '\n', CP_ACP);
      if(h == INVALID_HANDLE)
         return;
      FileSeek(h, 0, SEEK_END);
      if(FileSize(h) == 0)
         FileWriteString(h, "setupId,dir,entryTime,entry,R,exitTime,result,"
                            "bestR,waitMask,cautionMask,reasons\n");
      string res = (s.result == HB_SH_WIN) ? "WIN"
                   : (s.result == HB_SH_LOSS) ? "LOSS" : "TIMEOUT";
      FileWriteString(h, IntegerToString(s.setupId) + ","
                         + IntegerToString(s.dir) + ","
                         + TimeToString(s.entryTime, TIME_DATE | TIME_SECONDS) + ","
                         + DoubleToString(s.entry, 5) + ","
                         + DoubleToString(s.r, 5) + ","
                         + TimeToString(s.endTime, TIME_DATE | TIME_SECONDS) + ","
                         + res + ","
                         + DoubleToString(s.bestExcursionR, 3) + ","
                         + IntegerToString(s.waitMask) + ","
                         + IntegerToString(s.cautionMask) + ","
                         + s.reasons + "\n");
      FileClose(h);
     }



public:
   CHB_ShadowAudit()
     {
      m_n = 0; m_seenN = 0; m_seenRefN = 0; m_rot = 0; m_cal = NULL; m_p = NULL; m_log = NULL;
      m_symbol = "";
     }

   bool Init(CHB_Calibrator *cal, CHB_ParamLibrary *lib,
             const ENUM_HB_INSTRUMENT_CLASS cls, const string symbol,
             CHB_Logger *log)
     {
      m_cal = cal; m_p = lib; m_log = log; m_symbol = symbol; m_cls = cls;
      m_p5 = m_libGet(cls);
      m_csvPath = HB_FILES_DIR + "shadow_" + symbol + ".csv";
      m_auditPath = HB_FILES_DIR + "indicators_audit_" + symbol + ".csv";
      m_n = 0; m_seenN = 0; m_seenRefN = 0;
      return(m_cal != NULL && m_p != NULL);
     }

   SHB_Params m_libGet(const ENUM_HB_INSTRUMENT_CLASS cls)
     { return(m_p.Get(cls, PERIOD_M5)); }

   //+------------------------------------------------------------------+
   //| Consider: record a shadow when the block rule of 4.7.5 holds      |
   //|  g123Pass  = gates G1..G3 all pass                                |
   //|  confidence= the setup's blended score (0..100)                   |
   //+------------------------------------------------------------------+
   void Consider(const SHB_Setup &s, const bool g123Pass, const double confidence,
                 const datetime now, const double close)
     {
      if(!g123Pass)
         return;
      if(confidence < m_p5.confirmThreshold)
         return;                                          // score below the BASE line
      bool held = (s.waitMask != 0)
                  || (confidence < s.confirmThresholdEff)
                  || (s.extraProofs > 0)
                  || (s.thresholdAdd > 0);
      if(!held)
         return;                                          // nothing held it back
      if(AlreadySeen(s.id))
         return;
      if(m_seenN < HB_SHADOW_SLOTS)
         m_seenId[m_seenN++] = s.id;
      else
        {
         m_seenId[m_seenN % HB_SHADOW_SLOTS] = s.id;       // ring: oldest id forgotten
         m_seenN++;
        }
      //--- shadow slots: fill, then rotate (fixed memory, documented)
      int slot;
      if(m_n < HB_SHADOW_SLOTS)
         slot = m_n++;
      else
         slot = (m_rot++) % HB_SHADOW_SLOTS;

      double medSpread = m_cal.MedSpread(Tfi(PERIOD_M5));
      double r = MathAbs(close - s.candidateExtreme);
      if(r < 3.0 * medSpread)
         r = 3.0 * medSpread;
      if(r <= 0)
         return;
      m_sh[slot].setupId       = s.id;
      m_sh[slot].dir           = s.direction;
      m_sh[slot].entryTime     = now;
      m_sh[slot].entry         = close;
      m_sh[slot].r             = r;
      m_sh[slot].waitMask      = s.waitMask;
      m_sh[slot].cautionMask   = s.cautionMask;
      m_sh[slot].barsLeft      = m_p5.shadowWindowBars;
      m_sh[slot].bestExcursionR = 0;
      m_sh[slot].result        = HB_SH_OPEN;
      m_sh[slot].endTime       = 0;
      m_sh[slot].reasons       = "wait=" + IntegerToString(s.waitMask)
                                 + " caution=" + IntegerToString(s.cautionMask);
      if(m_log != NULL)
         m_log.Info("SHADOW open setup=" + IntegerToString(s.id)
                    + " entry=" + DoubleToString(close, 5)
                    + " R=" + DoubleToString(r, 5)
                    + " " + m_sh[slot].reasons);
     }

   //+------------------------------------------------------------------+
   //| Part 5 (5.12): every CONFIRMED setup is also tracked as a         |
   //| reference trade - same entry reference, R, window and win/loss   |
   //| levels as shadows, plus the indicator scores at the time.        |
   //| Paper only: a reference NEVER creates an order.                  |
   //+------------------------------------------------------------------+
   void RecordReference(const SHB_Setup &s, const SHB_IndicatorResult &ind,
                        const datetime now, const double close)
     {
      if(AlreadySeenRef(s.id))
         return;
      if(m_seenRefN < HB_SHADOW_SLOTS)
         m_seenRefId[m_seenRefN++] = s.id;
      else
        {
         m_seenRefId[m_seenRefN % HB_SHADOW_SLOTS] = s.id;
         m_seenRefN++;
        }
      int slot;
      if(m_n < HB_SHADOW_SLOTS)
         slot = m_n++;
      else
         slot = (m_rot++) % HB_SHADOW_SLOTS;
      double medSpread = m_cal.MedSpread(Tfi(PERIOD_M5));
      double r = MathAbs(close - s.candidateExtreme);
      if(r < 3.0 * medSpread)
         r = 3.0 * medSpread;
      if(r <= 0)
         return;
      m_sh[slot].setupId        = s.id;
      m_sh[slot].dir            = s.direction;
      m_sh[slot].entryTime      = now;
      m_sh[slot].entry          = close;
      m_sh[slot].r              = r;
      m_sh[slot].waitMask       = s.waitMask;
      m_sh[slot].cautionMask    = s.cautionMask;
      m_sh[slot].barsLeft       = m_p5.shadowWindowBars;
      m_sh[slot].bestExcursionR = 0;
      m_sh[slot].result         = HB_SH_OPEN;
      m_sh[slot].endTime        = 0;
      m_sh[slot].ref            = true;
      m_sh[slot].ind            = ind.score;
      m_sh[slot].pa             = s.paScore;
      for(int i = 0; i < 7; i++)
         m_sh[slot].s[i] = ind.s[i];
      m_sh[slot].reasons        = "REF conf=" + DoubleToString(s.confidence, 1);
      if(m_log != NULL)
        {
         string sc = "";
         for(int i = 0; i < 7; i++)
            sc += (i > 0 ? "/" : "") + DoubleToString(ind.s[i], 2);
         m_log.Info("REF open setup=" + IntegerToString(s.id)
                    + " entry=" + DoubleToString(close, 5)
                    + " R=" + DoubleToString(r, 5)
                    + " IND=" + DoubleToString(ind.score, 1)
                    + " s=[" + sc + "]");
        }
     }

   //+------------------------------------------------------------------+
   //| OnNewBar: advance every open shadow by one closed M5 bar         |
   //+------------------------------------------------------------------+
   void OnNewBar(const SHB_Candle &c, const datetime now)
     {
      for(int i = 0; i < m_n; i++)
        {
         if(m_sh[i].result != HB_SH_OPEN)
            continue;
         double r = m_sh[i].r;
         bool win = false, loss = false;
         if(m_sh[i].dir > 0)
           {
            if(c.low <= m_sh[i].entry - 1.0 * r) loss = true;   // adverse first
            else if(c.high >= m_sh[i].entry + 1.5 * r) win = true;
            m_sh[i].bestExcursionR = MathMax(m_sh[i].bestExcursionR,
                                             (c.high - m_sh[i].entry) / r);
           }
         else
           {
            if(c.high >= m_sh[i].entry + 1.0 * r) loss = true;
            else if(c.low <= m_sh[i].entry - 1.5 * r) win = true;
            m_sh[i].bestExcursionR = MathMax(m_sh[i].bestExcursionR,
                                             (m_sh[i].entry - c.low) / r);
           }
         if(loss)
            m_sh[i].result = HB_SH_LOSS;
         else if(win)
            m_sh[i].result = HB_SH_WIN;
         else
           {
            m_sh[i].barsLeft--;
            if(m_sh[i].barsLeft <= 0)
               m_sh[i].result = HB_SH_TIMEOUT;
           }
         if(m_sh[i].result != HB_SH_OPEN)
           {
            m_sh[i].endTime = now;
            AppendCsv(m_sh[i]);
            if(m_log != NULL)
               m_log.Info((m_sh[i].ref ? "REF close " : "SHADOW close ") + "setup=" + IntegerToString(m_sh[i].setupId)
                          + " " + ResultName(m_sh[i].result)
                          + " best=" + DoubleToString(m_sh[i].bestExcursionR, 2) + "R");
           }
        }
     }

   string ResultName(const int res) const
     {
      if(res == HB_SH_WIN) return("WIN");
      if(res == HB_SH_LOSS) return("LOSS");
      if(res == HB_SH_TIMEOUT) return("TIMEOUT");
      return("OPEN");
     }

   //+------------------------------------------------------------------+
   //| Report: per wait and caution type - count, win/loss/timeout %,   |
   //| average best excursion in R (4.7.5). Logged at daily            |
   //| calibration and at the end of a run.                            |
   //+------------------------------------------------------------------+
   void Report(const string tag)
     {
      if(m_log == NULL)
         return;
      //--- aggregate per bit over wait bits (W1..W5) and caution bits
      int wCnt[5], wWin[5], wLoss[5], wTo[5];
      double wBest[5];
      int cCnt[8], cWin[8], cLoss[8], cTo[8];
      double cBest[8];
      for(int i = 0; i < 5; i++)
        { wCnt[i] = 0; wWin[i] = 0; wLoss[i] = 0; wTo[i] = 0; wBest[i] = 0; }
      for(int i = 0; i < 8; i++)
        { cCnt[i] = 0; cWin[i] = 0; cLoss[i] = 0; cTo[i] = 0; cBest[i] = 0; }
      int total = 0;
      for(int i = 0; i < m_n; i++)
        {
         if(m_sh[i].result == HB_SH_OPEN || m_sh[i].ref)
            continue;
         total++;
         for(int b = 0; b < 5; b++)
            if((m_sh[i].waitMask & (1 << b)) != 0)
              {
               wCnt[b]++;
               wBest[b] += m_sh[i].bestExcursionR;
               if(m_sh[i].result == HB_SH_WIN) wWin[b]++;
               else if(m_sh[i].result == HB_SH_LOSS) wLoss[b]++;
               else wTo[b]++;
              }
         for(int b = 0; b < 8; b++)
            if((m_sh[i].cautionMask & (1 << b)) != 0)
              {
               cCnt[b]++;
               cBest[b] += m_sh[i].bestExcursionR;
               if(m_sh[i].result == HB_SH_WIN) cWin[b]++;
               else if(m_sh[i].result == HB_SH_LOSS) cLoss[b]++;
               else cTo[b]++;
              }
        }
      m_log.Info("SHADOW " + tag + " resolved=" + IntegerToString(total)
                 + " (decision guide: >50% win at 30+ samples = block too hard, "
                 + "<35% = protective)");
      string wNames[5] = {"SPIKE", "NEWS", "CONFLICT", "REPEAT_FAIL", "INDICATOR"};
      for(int b = 0; b < 5; b++)
         if(wCnt[b] > 0)
            m_log.Info("SHADOW " + tag + " wait=" + wNames[b]
                       + " n=" + IntegerToString(wCnt[b])
                       + " win=" + DoubleToString(100.0 * wWin[b] / wCnt[b], 0) + "%"
                       + " loss=" + DoubleToString(100.0 * wLoss[b] / wCnt[b], 0) + "%"
                       + " to=" + DoubleToString(100.0 * wTo[b] / wCnt[b], 0) + "%"
                       + " avgBest=" + DoubleToString(wBest[b] / wCnt[b], 2) + "R");
      string cNames[8] = {"ALIGN_STRONG", "ALIGN", "LOCATION", "BREAKRISK",
                          "CLUTTER", "FAILURE", "INDICATOR", "ACCOUNT"};
      for(int b = 0; b < 8; b++)
         if(cCnt[b] > 0)
            m_log.Info("SHADOW " + tag + " caution=" + cNames[b]
                       + " n=" + IntegerToString(cCnt[b])
                       + " win=" + DoubleToString(100.0 * cWin[b] / cCnt[b], 0) + "%"
                       + " loss=" + DoubleToString(100.0 * cLoss[b] / cCnt[b], 0) + "%"
                       + " to=" + DoubleToString(100.0 * cTo[b] / cCnt[b], 0) + "%"
                       + " avgBest=" + DoubleToString(cBest[b] / cCnt[b], 2) + "R");
      //--- Part 5 (5.12): indicator report over reference trades (no look-ahead:
      //| only resolved references enter the rates; open ones are counted apart)
      int    rN[7], rSupN[7], rSupW[7], rOppN[7], rOppW[7], rNeuN[7], rNeuW[7];
      double rBest[7];
      int    rOpen = 0, rTotal = 0;
      for(int i = 0; i < 7; i++)
        {
         rN[i] = 0; rSupN[i] = 0; rSupW[i] = 0; rOppN[i] = 0; rOppW[i] = 0;
         rNeuN[i] = 0; rNeuW[i] = 0; rBest[i] = 0.0;
        }
      for(int i = 0; i < m_n; i++)
        {
         if(!m_sh[i].ref)
            continue;
         rTotal++;
         if(m_sh[i].result == HB_SH_OPEN)
           {
            rOpen++;
            continue;
           }
         for(int k = 0; k < 7; k++)
           {
            rN[k]++;
            rBest[k] += m_sh[i].bestExcursionR;
            const double sk = m_sh[i].s[k];
            if(sk >= 0.3)
              {
               rSupN[k]++;
               if(m_sh[i].result == HB_SH_WIN) rSupW[k]++;
              }
            else if(sk <= -0.3)
              {
               rOppN[k]++;
               if(m_sh[i].result == HB_SH_WIN) rOppW[k]++;
              }
            else
              {
               rNeuN[k]++;
               if(m_sh[i].result == HB_SH_WIN) rNeuW[k]++;
              }
           }
        }
      string iNames[7] = {"Vol", "EMA", "Z", "RSIDiv", "Regime", "RelVol", "Squeeze"};
      m_log.Info("IND AUDIT " + tag + " refs=" + IntegerToString(rTotal)
                 + " resolved=" + IntegerToString(rN[0])
                 + " open=" + IntegerToString(rOpen)
                 + " (guide: useful if sup-win - opp-win >= 10pp at 30+ each)");
      for(int k = 0; k < 7; k++)
        {
         const string sup = (rSupN[k] > 0
                             ? DoubleToString(100.0 * rSupW[k] / rSupN[k], 0) + "%"
                             : "n/a");
         const string opp = (rOppN[k] > 0
                             ? DoubleToString(100.0 * rOppW[k] / rOppN[k], 0) + "%"
                             : "n/a");
         const string neu = (rNeuN[k] > 0
                             ? DoubleToString(100.0 * rNeuW[k] / rNeuN[k], 0) + "%"
                             : "n/a");
         const double avgBest = (rN[k] > 0 ? rBest[k] / rN[k] : 0.0);
         m_log.Info("IND AUDIT " + tag + " " + iNames[k]
                    + " n=" + IntegerToString(rN[k])
                    + " sup=" + sup + "(" + IntegerToString(rSupN[k]) + ")"
                    + " opp=" + opp + "(" + IntegerToString(rOppN[k]) + ")"
                    + " neu=" + neu + "(" + IntegerToString(rNeuN[k]) + ")"
                    + " avgBest=" + DoubleToString(avgBest, 2) + "R");
         if(rSupN[k] >= 30 && rOppN[k] >= 30)
           {
            const double dpp = 100.0 * (rSupW[k] / (double)rSupN[k]
                                        - rOppW[k] / (double)rOppN[k]);
            m_log.Info("IND AUDIT " + tag + " " + iNames[k]
                       + (dpp >= 10.0 ? " USEFUL" : " not-useful")
                       + " sup-opp=" + DoubleToString(dpp, 1) + "pp (guide +10pp)");
           }
        }
     }
  };

#endif // HUBOT_REVERSAL_SHADOWAUDIT_MQH
