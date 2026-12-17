//+------------------------------------------------------------------+
//| TradeManager.mqh  -  Part 7 (7.4, 7.5, 7.6)                       |
//| Manages what is already live: cancels, invalidation, time stop,   |
//| max hold, flat-before-closure, break-even, structure trailing,    |
//| and the excursion bookkeeping. It owns the canonical trade states |
//| (full plan + management flags); facts (prices, tickets) are       |
//| refreshed from the broker every bar and merged by setupId.        |
//| On a close it appends trades_<symbol>.csv and calls RSM           |
//| MarkClosed. No look-ahead: only closed M5 bars.                   |
//+------------------------------------------------------------------+
#ifndef HUBOT_TRADEMANAGER_MQH
#define HUBOT_TRADEMANAGER_MQH

#include "Config.mqh"
#include "Logger.mqh"
#include "InstrumentProfile.mqh"
#include "Calibrator.mqh"
#include "ParamLibrary.mqh"
#include "Broker.mqh"
#include "TradeLedger.mqh"
#include "MarketClock.mqh"
#include "StructureEngine.mqh"
#include "ReversalStateMachine.mqh"

//--- one management record per live trade (facts refreshed, flags kept)
struct SHB_TradeMem
  {
   SHB_TradeState st;       // canonical state (plan + flags + facts)
   datetime lastModBar;     // once-per-bar guard for stop changes
   bool     seen;           // merge marker for the current bar
  };

class CHB_TradeManager
  {
private:
   CHB_InstrumentProfile *m_prof;
   CHB_Calibrator       *m_cal;
   CHB_ParamLibrary     *m_lib;
   CHB_Logger           *m_log;
   CHB_IBroker          *m_broker;
   CHB_ReversalSM       *m_rsm;
   CHB_StructureEngine  *m_struct;
   CHB_TradeLedger      *m_ledger;
   CHB_MarketClock       m_clock;
   SHB_TradeMem          m_mem[];
   bool                  m_filesOn;

   //--- state lookup by setupId (one trade per setup, spec 7.1)
   int    FindState(const int setupId)
     {
      for(int i = 0; i < ArraySize(m_mem); i++)
         if(m_mem[i].st.setupId == setupId && setupId >= 0)
            return(i);
      return(-1);
     }
   //--- closed bars since an event (inclusive: the fill bar counts as 1)
   int    HeldBars(const datetime since)
     {
      if(since <= 0)
         return(0);
      const datetime bar = iTime(m_prof.symbol, PERIOD_M5, 1);
      if(bar <= 0 || bar < since)
         return(1);
      return((int)((bar - since) / 300) + 1);
     }
   double SpreadPrice()
     {
      return(SymbolInfoInteger(m_prof.symbol, SYMBOL_SPREAD)
             * SymbolInfoDouble(m_prof.symbol, SYMBOL_TRADE_TICK_SIZE));
     }
   double BEOffsetPrice()
     {
      return(MathMax(SpreadPrice(),
                     m_lib.Params().beOffsetThickMult * m_cal.ZoneThickRef(0)));
   }
   //--- current closed-bar high/low (index 1 = the bar that just closed)
   void   ClosedBar(double &high, double &low)
     {
      high = iHigh(m_prof.symbol, PERIOD_M5, 1);
      low  = iLow(m_prof.symbol, PERIOD_M5, 1);
     }

   //--- 7.6.1: append the record row and close the RSM loop
   void   FinalizeClose(const int idx, const ENUM_HB_EXIT_REASON reasonHint)
     {
      SHB_TradeState s = m_mem[idx].st;
      //--- fetch the money facts from the ledger (real history or paper)
      SHB_TradeRecord recs[];
      int found = -1;
      if(m_ledger != NULL)
        {
         const int n = m_ledger.Closed(s.fillTime > 0 ? s.fillTime - 3600 : TimeCurrent() - 86400,
                                       TimeCurrent() + 60, recs);
         for(int i = 0; i < n; i++)
            if(recs[i].ticket == s.ticket)
               found = i;
        }
      SHB_TradeRecord rec;
      if(found >= 0)
         rec = recs[found];
      else
        {
         //--- fallback: build from the state (money unknown -> 0)
         ZeroMemory(rec);
         rec.ticket      = s.ticket;
         rec.setupId     = s.setupId;
         rec.direction   = s.direction;
         rec.sentTime    = s.sentTime;
         rec.fillTime    = s.fillTime;
         rec.closeTime   = TimeCurrent();
         rec.planEntry   = s.plan.entry;
         rec.entryActual = s.entryActual;
         rec.sl0         = s.plan.sl;
         rec.tp          = s.tp;
         rec.lots        = s.lots;
         rec.riskMoney   = s.riskMoney;
         rec.paper       = s.paper;
        }
      if(rec.exitReason == HB_XR_UNKNOWN)
         rec.exitReason = reasonHint;
      rec.barsHeld = HeldBars(s.fillTime > 0 ? s.fillTime : s.sentTime);
      rec.mfeR = s.mfeR;
      rec.maeR = s.maeR;
      WriteTradeRecord(rec);
      if(m_log != NULL)
         m_log.Info("CLOSED setup=" + IntegerToString(s.setupId)
                    + " ticket=" + IntegerToString((long)s.ticket)
                    + " reason=" + HB_ExitReasonName(rec.exitReason)
                    + " R=" + DoubleToString(rec.resultR, 2)
                    + " held=" + IntegerToString(rec.barsHeld));
      //--- 7.5.1: the manager tells the RSM
      if(m_rsm != NULL)
         m_rsm.MarkClosed(s.setupId, rec.resultR, HB_ExitReasonName(rec.exitReason));
      //--- drop the record
      const int n = ArraySize(m_mem);
      for(int j = idx; j < n - 1; j++)
         m_mem[j] = m_mem[j + 1];
      ArrayResize(m_mem, n - 1);
     }

   //--- 7.6.1: trades_<symbol>.csv (created with the header)
   void   WriteTradeRecord(const SHB_TradeRecord &rec)
     {
      if(!m_filesOn)
         return;
      const string name = "trades_" + m_prof.symbol + ".csv";
      const bool exists = FileIsExist(name);
      int h = FileOpen(name, FILE_CSV | FILE_WRITE | FILE_ANSI | FILE_COMMON, ',');
      if(h == INVALID_HANDLE)
        {
         if(m_log != NULL)
            m_log.Warn("cannot open " + name);
         return;
        }
      if(!exists)
        {
         FileWrite(h, "setupId", "ticket", "entryTime", "closeTime", "direction",
                  "planEntry", "entryActual", "sl0", "tp", "lots", "closePrice",
                  "profit", "riskMoney", "resultR", "exitReason", "barsHeld",
                  "mfeR", "maeR", "tier", "confidence", "reversalClass",
                  "locationQuality", "slippagePoints", "spreadAtSend", "latencyMs",
                  "paper");
        }
      FileWrite(h, rec.setupId, (long)rec.ticket,
               (long)rec.sentTime, (long)rec.closeTime, rec.direction,
               rec.planEntry, rec.entryActual, rec.sl0, rec.tp, rec.lots,
               rec.closePrice, rec.profit, rec.riskMoney, rec.resultR,
               HB_ExitReasonName(rec.exitReason), rec.barsHeld,
               rec.mfeR, rec.maeR, (int)rec.tier, rec.confidence,
               (int)rec.reversalClass, (int)rec.locationQuality,
               rec.slippagePoints, rec.spreadAtSend, rec.latencyMs,
               (rec.paper ? 1 : 0));
      FileClose(h);
     }

   //--- stop modification with the "never widen" rule (7.4.4)
   bool   TryModify(const int idx, const double newSl)
     {
      //--- local copy: MQL5 forbids references to array elements
      const SHB_TradeState s = m_mem[idx].st;
      if(newSl <= 0.0)
         return(false);
      const bool improve = (s.direction == 1) ? (newSl > s.slCurrent + _Point * 0.5)
                                              : (newSl < s.slCurrent - _Point * 0.5 ||
                                                 s.slCurrent <= 0.0);
      if(!improve)
         return(false);
      if(m_mem[idx].lastModBar == iTime(m_prof.symbol, PERIOD_M5, 1))
         return(false);                     // once per bar
      if(!m_broker.Modify(s.ticket, newSl, s.tp))
         return(false);
      m_mem[idx].st.slCurrent = newSl;      // write back (assignment is legal)
      m_mem[idx].lastModBar = iTime(m_prof.symbol, PERIOD_M5, 1);
      if(m_log != NULL)
         m_log.Info("MODIFY setup=" + IntegerToString(s.setupId)
                    + " sl=" + DoubleToString(newSl,
                                              (int)SymbolInfoInteger(m_prof.symbol, SYMBOL_DIGITS)));
      return(true);
     }

public:
   CHB_TradeManager() : m_prof(NULL), m_cal(NULL), m_lib(NULL), m_log(NULL),
                        m_broker(NULL), m_rsm(NULL), m_struct(NULL), m_ledger(NULL),
                        m_filesOn(true) {}
   void Init(CHB_InstrumentProfile *prof, CHB_Calibrator *cal, CHB_ParamLibrary *lib,
             CHB_Logger *log, CHB_IBroker *broker)
     {
      m_prof   = prof;
      m_cal    = cal;
      m_lib    = lib;
      m_log    = log;
      m_broker = broker;
      m_clock.Init(prof, lib, log);
      ArrayResize(m_mem, 0);
      m_filesOn = true;
     }
   void SetRSM(CHB_ReversalSM *rsm)        { m_rsm = rsm; }
   void SetStructure(CHB_StructureEngine *s){ m_struct = s; }
   void SetLedger(CHB_TradeLedger *l)       { m_ledger = l; }
   void SetFilesOn(const bool on)           { m_filesOn = on; }

   //--- called right after a successful submit (7.8 step 4)
   void Register(const SHB_Forecast &plan, const double lots)
     {
      SHB_TradeMem m;
      ZeroMemory(m);
      m.st.setupId     = plan.setupId;
      m.st.kind        = HB_TK_POSITION;   // facts refresh on the next bar
      m.st.direction   = plan.direction;
      m.st.plan        = plan;
      m.st.lots        = lots;
      m.st.sentTime    = TimeCurrent();
      m.st.slCurrent   = plan.sl;
      m.st.tp          = plan.tp;
      m.st.paper       = false;
      m.st.beDone      = false;
      m.st.trailLevel  = 0.0;
      m.st.adopted     = false;
      m.lastModBar     = 0;
      const int n = ArraySize(m_mem);
      ArrayResize(m_mem, n + 1);
      m_mem[n] = m;
     }

   //--- 7.4 / 7.5: one pass per closed M5 bar (7.8 step 3)
   void OnNewBar()
     {
      if(m_broker == NULL)
         return;
      //--- (0) refresh facts from the broker, merge by setupId
      SHB_TradeState facts[];
      const int nf = m_broker.Trades(facts);
      for(int i = 0; i < ArraySize(m_mem); i++)
         m_mem[i].seen = false;
      for(int f = 0; f < nf; f++)
        {
         if(facts[f].setupId < 0)
            continue;                       // foreign or emergency comment
         const int idx = FindState(facts[f].setupId);
         if(idx < 0)
           {
            //--- orphan (restart without saved plan, 7.7): adopt it
            SHB_TradeMem m;
            ZeroMemory(m);
            m.st = facts[f];
            m.st.adopted = true;
            m.st.beDone = false;
            m.lastModBar = 0;
            const int n = ArraySize(m_mem);
            ArrayResize(m_mem, n + 1);
            m_mem[n] = m;
            if(m_log != NULL)
               m_log.Warn("ADOPT orphan setup=" + IntegerToString(facts[f].setupId)
                          + " ticket=" + IntegerToString((long)facts[f].ticket)
                          + " (no time stop, no invalidation; BE and trail from entry)");
            continue;
           }
         //--- merge facts, keep management flags and the plan (local copy:
         //--- MQL5 forbids references to array elements)
         SHB_TradeState s = m_mem[idx].st;
         s.ticket      = facts[f].ticket;
         s.kind        = facts[f].kind;
         s.slCurrent   = facts[f].slCurrent;
         s.tp          = facts[f].tp;
         s.entryActual = (s.entryActual > 0.0) ? s.entryActual : facts[f].entryActual;
         s.lots        = (s.lots > 0.0) ? s.lots : facts[f].lots;
         s.sentTime    = (s.sentTime > 0) ? s.sentTime : facts[f].sentTime;
         if(facts[f].fillTime > 0 && s.fillTime == 0)
           {
            s.fillTime = facts[f].fillTime;
            s.riskMoney = (facts[f].riskMoney > 0.0) ? facts[f].riskMoney : s.riskMoney;
           }
         m_mem[idx].st   = s;               // write the merged facts back
         m_mem[idx].seen = true;
        }
      //--- (1) closes: a state the broker no longer knows is gone
      for(int i = ArraySize(m_mem) - 1; i >= 0; i--)
         if(!m_mem[i].seen)
            FinalizeClose(i, HB_XR_UNKNOWN);

      //--- (2) management rules, in the 7.4.1 order
      for(int i = ArraySize(m_mem) - 1; i >= 0; i--)
        {
         //--- excursion bookkeeping first (7.4.3), written directly
         if(m_mem[i].st.kind == HB_TK_POSITION && m_mem[i].st.fillTime > 0)
           {
            double hi, lo;
            ClosedBar(hi, lo);
            const double riskPricePerR = MathAbs(m_mem[i].st.entryActual - m_mem[i].st.plan.sl);
            if(riskPricePerR > 0.0 && m_mem[i].st.riskMoney > 0.0)
              {
               const double mfe = (m_mem[i].st.direction == 1 ? hi - m_mem[i].st.entryActual
                                                             : m_mem[i].st.entryActual - lo) / riskPricePerR;
               const double mae = (m_mem[i].st.direction == 1 ? lo - m_mem[i].st.entryActual
                                                             : m_mem[i].st.entryActual - hi) / riskPricePerR;
               m_mem[i].st.mfeR = MathMax(m_mem[i].st.mfeR, mfe);
               m_mem[i].st.maeR = MathMin(m_mem[i].st.maeR, mae);
              }
           }
         //--- fresh local copy for the rule reads (legal: a copy, not a ref)
         SHB_TradeState s = m_mem[i].st;
         const int held = HeldBars(s.kind == HB_TK_POSITION && s.fillTime > 0
                                   ? s.fillTime : s.sentTime);
         //--- 7.4.1 (a): pending cancels
         if(s.kind == HB_TK_PENDING)
           {
            //--- expiry (the plan's entry window)
            if(s.plan.expiryBars > 0 && held > s.plan.expiryBars)
              {
               if(m_log != NULL)
                  m_log.Info("CANCEL expired setup=" + IntegerToString(s.setupId)
                             + " after " + IntegerToString(held) + " bars");
               m_broker.Cancel(s.ticket);
               if(m_rsm != NULL)
                  m_rsm.MarkClosed(s.setupId, 0.0, "CANCEL_EXPIRED");
               const int n = ArraySize(m_mem);
               for(int j = i; j < n - 1; j++)
                  m_mem[j] = m_mem[j + 1];
               ArrayResize(m_mem, n - 1);
               continue;
              }
            //--- target touched first (7.4.1)
            double hi, lo;
            ClosedBar(hi, lo);
            const bool tpTouched = (s.direction == 1) ? (s.tp > 0 && hi >= s.tp)
                                                      : (s.tp > 0 && lo <= s.tp);
            const bool entryTouched = (s.direction == 1) ? (lo <= s.entryActual)
                                                        : (hi >= s.entryActual);
            if(tpTouched && !entryTouched)
              {
               if(m_log != NULL)
                  m_log.Info("CANCEL target-first setup=" + IntegerToString(s.setupId));
               m_broker.Cancel(s.ticket);
               if(m_rsm != NULL)
                  m_rsm.MarkClosed(s.setupId, 0.0, "CANCEL_TARGET_FIRST");
               const int n = ArraySize(m_mem);
               for(int j = i; j < n - 1; j++)
                  m_mem[j] = m_mem[j + 1];
               ArrayResize(m_mem, n - 1);
               continue;
              }
           }
         //--- invalidation (7.4.1 b): the setup itself is no longer valid
         if(!s.adopted && m_rsm != NULL)
           {
            string why = "";
            if(!m_rsm.IsStillValid(s.setupId, why))
              {
               if(m_log != NULL)
                  m_log.Info((s.kind == HB_TK_PENDING ? "CANCEL invalidated setup="
                                                      : "CLOSE invalidated setup=")
                             + IntegerToString(s.setupId) + " (" + why + ")");
               m_broker.Cancel(s.ticket);
               if(m_rsm != NULL)
                  m_rsm.MarkClosed(s.setupId, 0.0,
                                   s.kind == HB_TK_PENDING ? "CANCEL_INVALIDATED"
                                                           : "INVALIDATED");
               const int n = ArraySize(m_mem);
               for(int j = i; j < n - 1; j++)
                  m_mem[j] = m_mem[j + 1];
               ArrayResize(m_mem, n - 1);
               continue;
              }
           }
         //--- flat before a long closure (7.5.2)
         int minsLeft = 0;
         if(m_clock.ClosureWindowNow(minsLeft) &&
            minsLeft <= m_lib.Params().flatBeforeClosureMin)
           {
            if(m_log != NULL)
               m_log.Info((s.kind == HB_TK_PENDING ? "CANCEL closure setup=" : "CLOSE closure setup=")
                          + IntegerToString(s.setupId) + " (" + IntegerToString(minsLeft)
                          + " min to close)");
            m_broker.Cancel(s.ticket);
            if(m_rsm != NULL)
               m_rsm.MarkClosed(s.setupId, 0.0,
                                s.kind == HB_TK_PENDING ? "CANCEL_CLOSURE" : "CLOSURE");
            const int n = ArraySize(m_mem);
            for(int j = i; j < n - 1; j++)
               m_mem[j] = m_mem[j + 1];
            ArrayResize(m_mem, n - 1);
            continue;
           }
         //--- positions only below
         if(s.kind != HB_TK_POSITION || s.fillTime == 0)
            continue;
         const double beOff = BEOffsetPrice();
         const double medLeg = m_cal.MedLegAmp(0);
         //--- (c) time stop: no progress by duration - BE offset
         if(!s.adopted && s.plan.durationBars > 0)
           {
            const double threshold = s.plan.durationBars * (1.0 - m_lib.Params().beMinLegs);
            const double riskPricePerR = MathAbs(s.entryActual - s.plan.sl);
            const double mfePrice = riskPricePerR > 0.0
                                    ? s.mfeR * riskPricePerR : 0.0;
            if(held >= threshold && mfePrice < beOff)
              {
               if(m_log != NULL)
                  m_log.Info("TIME_STOP setup=" + IntegerToString(s.setupId)
                             + " held=" + IntegerToString(held)
                             + "/" + IntegerToString(s.plan.durationBars));
               m_broker.Cancel(s.ticket);   // closes a position too
               if(m_rsm != NULL)
                  m_rsm.MarkClosed(s.setupId, s.mfeR, "TIME_STOP");
               const int n = ArraySize(m_mem);
               for(int j = i; j < n - 1; j++)
                  m_mem[j] = m_mem[j + 1];
               ArrayResize(m_mem, n - 1);
               continue;
              }
           }
         //--- (d) maximum hold (7.7 orphans: MaxHoldBars only)
         if(held >= m_lib.Params().maxHoldBars)
           {
            if(m_log != NULL)
               m_log.Info("MAX_HOLD setup=" + IntegerToString(s.setupId)
                          + " held=" + IntegerToString(held));
            m_broker.Cancel(s.ticket);
            if(m_rsm != NULL)
               m_rsm.MarkClosed(s.setupId, s.mfeR, "MAX_HOLD");
            const int n = ArraySize(m_mem);
            for(int j = i; j < n - 1; j++)
               m_mem[j] = m_mem[j + 1];
            ArrayResize(m_mem, n - 1);
            continue;
           }
         //--- (e) break-even: both triggers, stop to entry +/- BEOffset
         if(!s.beDone && medLeg > 0.0)
           {
            bool trig = false;
            //--- trigger 1: latest closed structure step >= beMinLegs legs
            SHB_Leg legs[];
            const int nl = m_struct != NULL
                           ? m_struct.GetLegs(PERIOD_M5, HB_LAYER_MINOR, legs, 8) : 0;
            if(nl > 0 && legs[nl - 1].amplitude >= m_lib.Params().beMinLegs * medLeg)
               trig = true;
            //--- trigger 2: favorable excursion >= BEOffset
            const double riskPricePerR = MathAbs(s.entryActual - s.plan.sl);
            if(riskPricePerR > 0.0 && s.mfeR * riskPricePerR >= beOff)
               trig = true;
            if(trig)
              {
               const double newSl = (s.direction == 1) ? s.entryActual - beOff
                                                       : s.entryActual + beOff;
               if(TryModify(i, newSl))
                 {
                  m_mem[i].st.beDone = true;
                  if(m_log != NULL)
                     m_log.Info("BREAK_EVEN setup=" + IntegerToString(s.setupId)
                                + " sl=" + DoubleToString(newSl,
                                       (int)SymbolInfoInteger(m_prof.symbol, SYMBOL_DIGITS)));
                 }
              }
           }
         //--- (f) structure trailing: only after break-even
         if(s.beDone && medLeg > 0.0 && m_struct != NULL)
           {
            SHB_Swing swings[];
            const int ns = m_struct.GetSwings(PERIOD_M5, HB_LAYER_MINOR, swings, 16, false);
            //--- nearest opposite structure behind the price
            double level = 0.0;
            const double buf = m_cal.PenFallback(0) + SpreadPrice();
            for(int k = ns - 1; k >= 0; k--)
              {
               if(s.direction == 1 && swings[k].type == HB_SWING_LOW &&
                  swings[k].price < s.entryActual)
                 {
                  level = swings[k].price - buf;
                  break;
                 }
               if(s.direction == -1 && swings[k].type == HB_SWING_HIGH &&
                  swings[k].price > s.entryActual)
                 {
                  level = swings[k].price + buf;
                  break;
                 }
              }
            if(level > 0.0)
              {
               //--- forward-only (write to the element; s is a stale copy)
               const bool better = (s.direction == 1) ? level > m_mem[i].st.trailLevel
                                                      : (m_mem[i].st.trailLevel == 0.0 ||
                                                         level < m_mem[i].st.trailLevel);
               if(better)
                  m_mem[i].st.trailLevel = level;
               //--- minimum step 0.10 legs beyond the current stop
               const double step = m_lib.Params().trailMinStepLegs * medLeg;
               const double curSl = m_mem[i].st.slCurrent;
               if(m_mem[i].st.trailLevel > 0.0)
                 {
                  const bool farEnough = (s.direction == 1)
                                         ? m_mem[i].st.trailLevel >= curSl + step
                                         : m_mem[i].st.trailLevel <= curSl - step;
                  if(farEnough)
                     TryModify(i, m_mem[i].st.trailLevel);
                 }
              }
           }
        }
     }

   //--- 7.7: management state survives a restart (key=value lines like
   //--- the other StateStore passes; unknown keys are ignored)
   void SaveState(const int file_h)
     {
      if(file_h == INVALID_HANDLE)
         return;
      FileWriteString(file_h, "tm.version=1\n");
      FileWriteString(file_h, "tm.count=" + IntegerToString(ArraySize(m_mem)) + "\n");
      for(int i = 0; i < ArraySize(m_mem); i++)
        {
         const SHB_TradeState s = m_mem[i].st;
         string line = "tm.rec=" +
                       IntegerToString((long)s.ticket) + "\t" +
                       IntegerToString((int)s.kind) + "\t" +
                       IntegerToString(s.setupId) + "\t" +
                       IntegerToString(s.direction) + "\t" +
                       DoubleToString(s.lots, 8) + "\t" +
                       DoubleToString(s.entryActual, 10) + "\t" +
                       DoubleToString(s.slCurrent, 10) + "\t" +
                       DoubleToString(s.tp, 10) + "\t" +
                       IntegerToString((long)s.sentTime) + "\t" +
                       IntegerToString((long)s.fillTime) + "\t" +
                       DoubleToString(s.riskMoney, 8) + "\t" +
                       DoubleToString(s.mfeR, 8) + "\t" +
                       DoubleToString(s.maeR, 8) + "\t" +
                       (s.beDone ? "1" : "0") + "\t" +
                       DoubleToString(s.trailLevel, 10) + "\t" +
                       (s.adopted ? "1" : "0") + "\t" +
                       IntegerToString((long)m_mem[i].lastModBar) + "\t" +
                       IntegerToString(s.plan.durationBars) + "\t" +
                       IntegerToString(s.plan.expiryBars) + "\t" +
                       DoubleToString(s.plan.entry, 10) + "\t" +
                       DoubleToString(s.plan.sl, 10) + "\t" +
                       DoubleToString(s.plan.cancelLevel, 10) + "\t" +
                       IntegerToString((int)s.plan.entryType) + "\t" +
                       DoubleToString(s.plan.confidence, 8);
         FileWriteString(file_h, line + "\n");
        }
     }
   bool LoadState(const int file_h)
     {
      if(file_h == INVALID_HANDLE)
         return(false);
      ArrayResize(m_mem, 0);
      while(!FileIsEnding(file_h))
        {
         string line = FileReadString(file_h);
         if(StringLen(line) == 0)
            continue;
         if(StringFind(line, "tm.rec=") != 0)
            continue;
         string parts[];
         const string payload = StringSubstr(line, 7);
         if(StringSplit(payload, '\t', parts) < 24)
            continue;
         SHB_TradeMem m;
         ZeroMemory(m);
         SHB_TradeState s;
         ZeroMemory(s);
         s.ticket        = (ulong)StringToInteger(parts[0]);
         s.kind          = (ENUM_HB_TRADE_KIND)(int)StringToInteger(parts[1]);
         s.setupId       = (int)StringToInteger(parts[2]);
         s.direction     = (int)StringToInteger(parts[3]);
         s.lots          = StringToDouble(parts[4]);
         s.entryActual   = StringToDouble(parts[5]);
         s.slCurrent     = StringToDouble(parts[6]);
         s.tp            = StringToDouble(parts[7]);
         s.sentTime      = (datetime)StringToInteger(parts[8]);
         s.fillTime      = (datetime)StringToInteger(parts[9]);
         s.riskMoney     = StringToDouble(parts[10]);
         s.mfeR          = StringToDouble(parts[11]);
         s.maeR          = StringToDouble(parts[12]);
         s.beDone        = parts[13] == "1";
         s.trailLevel    = StringToDouble(parts[14]);
         s.adopted       = parts[15] == "1";
         m.lastModBar    = (datetime)StringToInteger(parts[16]);
         s.plan.durationBars  = (int)StringToInteger(parts[17]);
         s.plan.expiryBars    = (int)StringToInteger(parts[18]);
         s.plan.entry         = StringToDouble(parts[19]);
         if(ArraySize(parts) > 23)
           {
            s.plan.sl          = StringToDouble(parts[20]);
            s.plan.cancelLevel = StringToDouble(parts[21]);
            s.plan.entryType   = (ENUM_HB_ENTRY_TYPE)(int)StringToInteger(parts[22]);
            s.plan.confidence  = StringToDouble(parts[23]);
           }
         m.st = s;
         const int n = ArraySize(m_mem);
         ArrayResize(m_mem, n + 1);
         m_mem[n] = m;
        }
      return(true);
     }
  };

#endif // HUBOT_TRADEMANAGER_MQH
