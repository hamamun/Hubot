//+------------------------------------------------------------------+
//| TradeManager.mqh  -  Parts 7-8 (management + trail floors)       |
//| Manages what is already live: cancels, invalidation, time stop,   |
//| max hold, flat-before-closure, break-even and trail floors,       |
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
#include "TrailManager.mqh"

//--- one management record per live trade (facts refreshed, flags kept)
struct SHB_TradeMem
  {
   SHB_TradeState st;       // canonical state (plan + flags + facts)
   datetime lastModBar;     // once-per-bar guard for stop changes
   bool     seen;           // merge marker for the current bar
   string   stopMoveReason; // Part 8 (8.7): BE / F2..F5 of the last stop move
  };

class CHB_TradeManager
  {
private:
   CHB_InstrumentProfile *m_prof;
   CHB_Calibrator       *m_cal;
   CHB_ParamLibrary     *m_lib;
   SHB_Params           m_p;             // cached Get(class, M5)
   CHB_Logger           *m_log;
   CHB_IBroker          *m_broker;
   CHB_ReversalSM       *m_rsm;
   CHB_StructureEngine  *m_struct;
   CHB_TradeLedger      *m_ledger;
   CHB_TrailManager     *m_trail;        // Part 8 (8.4): floors, compute only
   CHB_MarketClock       m_clock;
   SHB_TradeMem          m_mem[];
   bool                  m_filesOn;
   //--- Part 8 (8.7): closed trades per trail profile, for the deinit summary
   int                   m_profCnt[4];
   double                m_profSumR[4];

   //--- Part 8 (8.1): pick the profile once at fill (or at adoption)
   void PickProfileFor(SHB_TradeState &s)
     {
      if(m_trail == NULL || s.trailProfile != HB_TRAIL_NONE)
         return;                          // locked for the trade (never re-picked)
      s.trailProfile = m_trail.PickProfile();
      if(m_log != NULL)
        {
         const string side = (s.direction > 0 ? "BUY" : "SELL");
         m_log.Info("TRAIL PROFILE " + side
                    + " ticket " + IntegerToString((long)s.ticket) + ": "
                    + ProfileName(s.trailProfile) + " " + m_trail.PickReason());
        }
     }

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
      const datetime bar = iTime(m_prof.Symbol(), PERIOD_M5, 1);
      if(bar <= 0 || bar < since)
         return(1);
      return((int)((bar - since) / 300) + 1);
     }
   double SpreadPrice()
     {
      return((double)SymbolInfoInteger(m_prof.Symbol(), SYMBOL_SPREAD) * m_prof.Point());
     }
   double BEOffsetPrice()
     {
      //--- 7.4.2 rule 5: BEOffset = spread + beOffsetThickMult x ZoneThicknessRef(M5)
      return(SpreadPrice() + m_p.beOffsetThickMult * m_cal.ZoneThickRef(0));
     }
   //--- current closed-bar high/low (index 1 = the bar that just closed)
   void   ClosedBar(double &high, double &low)
     {
      high = iHigh(m_prof.Symbol(), PERIOD_M5, 1);
      low  = iLow(m_prof.Symbol(), PERIOD_M5, 1);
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
        {
         //--- the deal history cannot say WHY; infer it from the close
         //|  price against the plan (7.6.1 wants the exact reason)
         const double tick = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_SIZE);
         const double tol  = 2.0 * MathMax(tick, _Point);
         if(found >= 0 && s.tp > 0.0 && MathAbs(rec.closePrice - s.tp) <= tol)
            rec.exitReason = HB_XR_TP;
         else if(found >= 0 && s.slCurrent > 0.0 &&
                 MathAbs(rec.closePrice - s.slCurrent) <= tol)
           {
            if(s.beDone && s.trailLevel > 0.0)
               rec.exitReason = HB_XR_SL_TRAIL;
            else if(s.beDone)
               rec.exitReason = HB_XR_SL_BREAKEVEN;
            else
               rec.exitReason = HB_XR_SL;
           }
         else
            rec.exitReason = reasonHint;
        }
      rec.trailProfile = s.trailProfile;
      rec.barsHeld = HeldBars(s.fillTime > 0 ? s.fillTime : s.sentTime);
      rec.mfeR = s.mfeR;
      rec.maeR = s.maeR;
      const string stopReason = m_mem[idx].stopMoveReason;
      WriteTradeRecord(rec, stopReason);
      const int profIdx = (int)s.trailProfile;
      if(profIdx > (int)HB_TRAIL_NONE && profIdx < 4)
        {
         m_profCnt[profIdx]++;
         m_profSumR[profIdx] += rec.resultR;
        }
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
   void   WriteTradeRecord(const SHB_TradeRecord &rec, const string stopReason)
     {
      if(!m_filesOn)
         return;
      const string name = "trades_" + m_prof.Symbol() + ".csv";
      const bool exists = FileIsExist(name, FILE_COMMON);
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
                  "paper", "trailProfile", "stopMoveReason");
        }
      FileWrite(h, rec.setupId, (long)rec.ticket,
               (long)rec.sentTime, (long)rec.closeTime, rec.direction,
               rec.planEntry, rec.entryActual, rec.sl0, rec.tp, rec.lots,
               rec.closePrice, rec.profit, rec.riskMoney, rec.resultR,
               HB_ExitReasonName(rec.exitReason), rec.barsHeld,
               rec.mfeR, rec.maeR, (int)rec.tier, rec.confidence,
               (int)rec.reversalClass, (int)rec.locationQuality,
               rec.slippagePoints, rec.spreadAtSend, rec.latencyMs,
               (rec.paper ? 1 : 0), ProfileName(rec.trailProfile), stopReason);
      FileClose(h);
     }

   //--- stop modification with the "never widen" rule (7.4.4)
   bool   TryModify(const int idx, const double newSl, const string why="")
     {
      //--- local copy: MQL5 forbids references to array elements
      const SHB_TradeState s = m_mem[idx].st;
      if(newSl <= 0.0 || m_broker == NULL || m_prof == NULL)
         return(false);
      const double point = m_prof.Point();
      if(point <= 0.0)
         return(false);
      const double px = NormalizeDouble(newSl, m_prof.Digits());
      if(px <= 0.0)
         return(false);
      const bool improve = (s.direction > 0) ? (px > s.slCurrent + point * 0.5)
                                             : (px < s.slCurrent - point * 0.5 ||
                                                s.slCurrent <= 0.0);
      if(!improve)
         return(false);
      const datetime bar = iTime(m_prof.Symbol(), PERIOD_M5, 1);
      if(bar <= 0 || m_mem[idx].lastModBar == bar)
         return(false);                     // once per closed bar
      //--- respect both stops and freeze levels; fail closed and retry next bar
      const long stopsLv = m_prof.StopsLevel();
      const long freezeLv = m_prof.FreezeLevel();
      const long minPts = (stopsLv > freezeLv ? stopsLv : freezeLv);
      const double minDist = (double)minPts * point;
      const double bid = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_BID);
      const double ask = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_ASK);
      if((s.direction > 0 && (bid <= 0.0 || px > bid - minDist)) ||
         (s.direction < 0 && (ask <= 0.0 || px < ask + minDist)))
         return(false);
      if(!m_broker.Modify(s.ticket, px, s.tp))
         return(false);
      m_mem[idx].st.slCurrent = px;         // write back (assignment is legal)
      m_mem[idx].lastModBar = bar;
      if(why != "")
        {
         if(why == "BE")
            m_mem[idx].stopMoveReason = "BE";
         else if(StringFind(why, "floor ") == 0)
           {
            const string floorText = StringSubstr(why, 6);
            const int end = StringFind(floorText, " ");
            const string floorId = (end > 0) ? StringSubstr(floorText, 0, end) : floorText;
            m_mem[idx].stopMoveReason = (floorId == "F1") ? "BE" : floorId;
           }
         else
            m_mem[idx].stopMoveReason = why;
        }
      if(m_log != NULL)
        {
         const int digits = m_prof.Digits();
         m_log.Info("MODIFY setup=" + IntegerToString(s.setupId)
                    + " sl=" + DoubleToString(px, digits));
         if(StringFind(why, "floor ") == 0)
            m_log.Info("STOP " + DoubleToString(px, digits) + " " + why
                       + ", profile " + ProfileName(s.trailProfile));
        }
      return(true);
     }

public:
   CHB_TradeManager() : m_prof(NULL), m_cal(NULL), m_lib(NULL), m_log(NULL),
                        m_broker(NULL), m_rsm(NULL), m_struct(NULL), m_ledger(NULL),
                        m_trail(NULL), m_filesOn(true)
     {
      for(int i = 0; i < 4; i++) { m_profCnt[i] = 0; m_profSumR[i] = 0.0; }
     }
   void Init(CHB_InstrumentProfile *prof, CHB_Calibrator *cal, CHB_ParamLibrary *lib,
             CHB_Logger *log, CHB_IBroker *broker, CHB_TrailManager *trail)
     {
      m_prof   = prof;
      m_cal    = cal;
      m_lib    = lib;
      m_p      = m_lib.Get(prof.Class(), PERIOD_M5);
      m_log    = log;
      m_broker = broker;
      m_trail  = trail;
      m_clock.Init(prof, lib, log);
      ArrayResize(m_mem, 0);
      m_filesOn = true;
      for(int i = 0; i < 4; i++) { m_profCnt[i] = 0; m_profSumR[i] = 0.0; }
     }
   void SetRSM(CHB_ReversalSM *rsm)        { m_rsm = rsm; }
   void SetStructure(CHB_StructureEngine *s){ m_struct = s; }
   void SetLedger(CHB_TradeLedger *l)       { m_ledger = l; }
   void SetFilesOn(const bool on)           { m_filesOn = on; }

   //--- Part 9 read-only dashboard snapshot; no state is changed.
   bool GetStateBySetup(const int setupId, SHB_TradeState &out) const
     {
      if(setupId < 0)
         return(false);
      for(int i = 0; i < ArraySize(m_mem); i++)
         if(m_mem[i].st.setupId == setupId)
           {
            out = m_mem[i].st;
            return(true);
           }
      return(false);
     }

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
            //--- an orphan has no saved forecast: use broker facts as the
            //| conservative plan fallback (progressLevel is midpoint below)
            m.st.plan.entry = m.st.entryActual;
            m.st.plan.sl    = m.st.slCurrent;
            m.st.plan.tp    = m.st.tp;
            if(m.st.plan.stopDist <= 0.0 && m.st.entryActual > 0.0 && m.st.slCurrent > 0.0)
               m.st.plan.stopDist = MathAbs(m.st.entryActual - m.st.slCurrent);
            m.lastModBar = 0;
            PickProfileFor(m.st);          // Part 8 (8.1): adopted orphan fills late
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
            PickProfileFor(s);             // Part 8 (8.1): once at fill, then locked
           }
         m_mem[idx].st   = s;               // write the merged facts back
         m_mem[idx].seen = true;
        }
      //--- Part 8 (8.1) safety net: a restored position whose profile was never
      //| saved (old state files) gets picked on the first bar with live structure
      for(int i = 0; i < ArraySize(m_mem); i++)
         if(m_mem[i].st.kind == HB_TK_POSITION && m_mem[i].st.fillTime > 0 &&
            m_mem[i].st.trailProfile == HB_TRAIL_NONE)
           {
            SHB_TradeState tmp = m_mem[i].st;   // no references to array elements
            PickProfileFor(tmp);
            m_mem[i].st = tmp;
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
                  FinalizeClose(i, HB_XR_CANCEL_EXPIRED);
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
                  FinalizeClose(i, HB_XR_CANCEL_TARGET_FIRST);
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
               FinalizeClose(i, s.kind == HB_TK_PENDING ? HB_XR_CANCEL_INVALIDATED
                                                        : HB_XR_INVALIDATED);
               continue;
              }
           }
         //--- flat before a long closure (7.5.2)
         int minsLeft = 0;
         if(m_clock.ClosureWindowNow(minsLeft) &&
            minsLeft <= m_p.flatBeforeClosureMin)
           {
            if(m_log != NULL)
               m_log.Info((s.kind == HB_TK_PENDING ? "CANCEL closure setup=" : "CLOSE closure setup=")
                          + IntegerToString(s.setupId) + " (" + IntegerToString(minsLeft)
                          + " min to close)");
            m_broker.Cancel(s.ticket);
            FinalizeClose(i, s.kind == HB_TK_PENDING ? HB_XR_CANCEL_CLOSURE
                                                     : HB_XR_CLOSURE);
            continue;
           }
         //--- positions only below
         if(s.kind != HB_TK_POSITION || s.fillTime == 0)
            continue;
         const double beOff = BEOffsetPrice();
         //--- (c) time stop: no progress by duration - BE offset
         if(!s.adopted && s.plan.durationBars > 0)
           {
            const double threshold = s.plan.durationBars * (1.0 - m_p.beMinLegs);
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
                  FinalizeClose(i, HB_XR_TIME_STOP);
               continue;
              }
           }
         //--- (d) maximum hold (7.7 orphans: MaxHoldBars only)
         if(held >= m_p.maxHoldBars)
           {
            if(m_log != NULL)
               m_log.Info("MAX_HOLD setup=" + IntegerToString(s.setupId)
                          + " held=" + IntegerToString(held));
            m_broker.Cancel(s.ticket);
            if(m_rsm != NULL)
               FinalizeClose(i, HB_XR_MAX_HOLD);
            continue;
           }
         //--- (e) break-even (7.4.2 rule 5 + 8.2): three triggers, stop to
         //| entry +/- BEOffset; (a) a confirmed M5 minor swing formed after the
         //| fill with price at least BEMinLegs x L15 beyond the entry, (b) a
         //| closed bar beyond progressLevel, (c) profit >= beTriggerR (new)
         if(!s.beDone)
           {
            bool   trig = false;
            string via  = "";
            const double l15 = m_cal.MedLegAmp(1);      // L15 = median M15 leg
            SHB_Swing sw[];
            const int ns = (m_struct != NULL && l15 > 0.0)
                           ? m_struct.GetSwings(PERIOD_M5, HB_LAYER_MINOR, sw, 16, false) : 0;
            const double beyond = m_p.beMinLegs * l15;
            for(int k = 0; k < ns && !trig; k++)
              {
               if(sw[k].time <= s.fillTime)             // formed after the fill
                  continue;
               if(s.direction > 0 && sw[k].price >= s.entryActual + beyond)
                  { trig = true; via = "swing-step"; }
               else if(s.direction < 0 && sw[k].price <= s.entryActual - beyond)
                  { trig = true; via = "swing-step"; }
              }
            if(!trig && s.tp > 0.0)
              {
               //--- 7.4.2 rule 5 trigger (b): a closed bar beyond progressLevel
               //| (the plan's own value; midpoint fallback for adopted states)
               double progress = s.plan.progressLevel;
               if(progress <= 0.0)
                  progress = 0.5 * (s.entryActual + s.tp);
               const double close1 = iClose(m_prof.Symbol(), PERIOD_M5, 1);
               if(close1 > 0.0 &&
                  ((s.direction > 0 && close1 >= progress) ||
                   (s.direction < 0 && close1 <= progress)))
                  { trig = true; via = "progressLevel"; }
              }
            if(!trig && s.mfeR >= m_p.beTriggerR)
              { trig = true; via = "profit1R"; }
            if(trig)
              {
               const double newSl = s.entryActual + s.direction * beOff;
               if(TryModify(i, newSl, "BE"))
                 {
                  m_mem[i].st.beDone = true;
                  if(m_log != NULL)
                     m_log.Info("BREAK_EVEN setup=" + IntegerToString(s.setupId)
                                + " sl=" + DoubleToString(newSl,
                                       (int)SymbolInfoInteger(m_prof.Symbol(), SYMBOL_DIGITS))
                                + " via=" + via);
                 }
              }
           }
         //--- (f) trailing floors (8.3): TrailManager computes the desired stop,
         //| we apply it with the unchanged rules (forward only, min step
         //| TrailMinStepLegs x L15, once per bar; TP is never moved)
         if(s.beDone && m_trail != NULL)
           {
            const double desired = m_trail.DesiredStop(s);
            if(desired > 0.0)
              {
               const double l15 = m_cal.MedLegAmp(1);
               const double step = m_p.trailMinStepLegs * l15;
               const double curSl = m_mem[i].st.slCurrent;
               const bool farEnough = (s.direction > 0) ? desired >= curSl + step
                                                        : desired <= curSl - step;
               if(farEnough && TryModify(i, desired, m_trail.Describe(s)))
                  m_mem[i].st.trailLevel = desired;     // status mirror
              }
           }
        }
     }

   //--- 7.7: management state survives a restart (key=value lines like
   //--- the other StateStore passes; unknown keys are ignored)
   bool SaveState(const int file_h)
     {
      if(file_h == INVALID_HANDLE)
         return(false);
      if(FileWriteString(file_h, "tm.version=1\n") == 0)
         return(false);
      if(FileWriteString(file_h, "tm.count=" + IntegerToString(ArraySize(m_mem)) + "\n") == 0)
         return(false);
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
                       DoubleToString(s.plan.confidence, 8) + "\t" +
                       IntegerToString((int)s.trailProfile) + "\t" +
                       (m_mem[i].stopMoveReason == "" ? "-" : m_mem[i].stopMoveReason) + "\t" +
                       DoubleToString(s.plan.progressLevel, 10);
         if(FileWriteString(file_h, line + "\n") == 0)
            return(false);
        }
      return(true);
     }
   string ProfileSummary() const
     {
      bool any = false;
      string out = "TRAIL PROFILE SUMMARY: ";
      for(int i = (int)HB_TRAIL_PATIENT; i <= (int)HB_TRAIL_NOTRAIL; i++)
        {
         if(m_profCnt[i] <= 0)
            continue;
         if(any)
            out += "; ";
         const double avg = m_profSumR[i] / m_profCnt[i];
         out += ProfileName((ENUM_HB_TRAIL_PROFILE)i) + " "
                + IntegerToString(m_profCnt[i]) + " trades avg R "
                + (avg >= 0.0 ? "+" : "") + DoubleToString(avg, 2);
         any = true;
        }
      if(!any)
         out += "no closed trades";
      return(out);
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
            s.plan.tp          = s.tp;
            s.plan.stopDist    = MathAbs(s.plan.entry - s.plan.sl);
           }
         if(ArraySize(parts) > 24)
            s.trailProfile = (ENUM_HB_TRAIL_PROFILE)(int)StringToInteger(parts[24]);
         if(ArraySize(parts) > 25 && parts[25] != "-")
            m.stopMoveReason = parts[25];
         if(ArraySize(parts) > 26)
            s.plan.progressLevel = StringToDouble(parts[26]);
         m.st = s;
         const int n = ArraySize(m_mem);
         ArrayResize(m_mem, n + 1);
         m_mem[n] = m;
        }
      return(true);
     }
  };

#endif // HUBOT_TRADEMANAGER_MQH
