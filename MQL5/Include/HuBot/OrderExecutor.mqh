//+------------------------------------------------------------------+
//| OrderExecutor.mqh  -  Part 7 (7.2)                                |
//| The real broker: a thin wrapper around CTrade. This is the only  |
//| class in the project that sends a real order. It applies the      |
//| pre-flight gate, the deviation rule, the retries, the fill modes  |
//| and the magic comment HB:<setupId>.                               |
//| Convention: price <= 0 means a market order; price > 0 means a    |
//| pending limit at that price (the forecast's entryType decides at  |
//| the call site, keeping the 7.1.2 interface signature exact).      |
//+------------------------------------------------------------------+
#ifndef HUBOT_ORDEREXECUTOR_MQH
#define HUBOT_ORDEREXECUTOR_MQH

#include <Trade\Trade.mqh>
#include "Config.mqh"
#include "Logger.mqh"
#include "DataManager.mqh"
#include "InstrumentProfile.mqh"
#include "Calibrator.mqh"
#include "ParamLibrary.mqh"
#include "RiskManager.mqh"
#include "Broker.mqh"

class CHB_OrderExecutor : public CHB_IBroker
  {
private:
   CTrade                m_trade;
   CHB_DataManager      *m_data;
   CHB_InstrumentProfile *m_prof;
   CHB_Calibrator       *m_cal;
   CHB_ParamLibrary     *m_lib;
   SHB_Params           m_p;             // cached Get(class, M5)
   CHB_Logger           *m_log;
   CHB_RiskManager      *m_risk;
   datetime              m_lastSendBar;    // cooldown (execCooldownBars)
   bool                  m_hedging;        // detected once per send

   //--- instrument fill mode (GTC / IOC / FOK from the symbol)
   ENUM_ORDER_TYPE_FILLING FillMode()
     {
      const long flags = SymbolInfoInteger(m_prof.Symbol(), SYMBOL_FILLING_MODE);
      if((flags & SYMBOL_FILLING_IOC) != 0)
         return(ORDER_FILLING_IOC);
      if((flags & SYMBOL_FILLING_FOK) != 0)
         return(ORDER_FILLING_FOK);
      return(ORDER_FILLING_RETURN);
     }
   bool   Hedging()
     {
      return(AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
     }
   //--- 7.2.2: deviation = max(0.10 x stop distance, 3 x spread), in points
   double DeviationPoints(const double entryPrice, const double sl)
     {
      double cur = 0.0;
      if(entryPrice > 0.0)
         cur = entryPrice;
      else
         cur = (m_prof != NULL && m_cal != NULL)
               ? SymbolInfoDouble(m_prof.Symbol(), SYMBOL_ASK) : 0.0;
      const double tick  = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_SIZE);
      const double spread = SymbolInfoInteger(m_prof.Symbol(), SYMBOL_SPREAD) * tick;
      double stopDist = 0.0;
      if(cur > 0.0 && sl > 0.0)
         stopDist = MathAbs(cur - sl);
      double dev = MathMax(m_p.deviationFracOfStop * stopDist,
                           m_p.deviationMinSpreadMult * spread);
      if(tick <= 0.0)
         return(0.0);
      return(MathCeil(dev / tick));
     }
   //--- cooldown: execCooldownBars M5 bars after the last send
   bool   InCooldown()
     {
      if(m_lastSendBar == 0)
         return(false);
      const datetime nowBar = iTime(m_prof.Symbol(), PERIOD_M5, 0);
      return(nowBar > 0 && nowBar < m_lastSendBar + m_p.execCooldownBars * 300);
     }
   //--- 7.2.2: re-check-by-comment HB:<setupId> before any retry
   bool   VerifySent(const string comment)
     {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         const ulong t = PositionGetTicket(i);
         if(t > 0 && PositionGetString(POSITION_COMMENT) == comment)
            return(true);
        }
      for(int i = OrdersTotal() - 1; i >= 0; i--)
        {
         const ulong t = OrderGetTicket(i);
         if(t > 0 && OrderGetString(ORDER_COMMENT) == comment)
            return(true);
        }
      return(false);
     }
   //--- transient-error set for retries (7.2.2)
   bool   Retriable(const uint retcode)
     {
      return(retcode == TRADE_RETCODE_REQUOTE ||
             retcode == TRADE_RETCODE_PRICE_OFF ||
             retcode == TRADE_RETCODE_NO_CHANGES);
     }
   //--- 7.2.2: retry loop with waits 250/500/1000 ms
   bool   SendWithRetries(MqlTradeRequest &req, MqlTradeResult &res, const string comment)
     {
      const int maxR = m_p.maxRetries;
      uint wait = (uint)m_p.execWaitBaseMs;
      for(int attempt = 0; attempt < MathMax(1, maxR); attempt++)
        {
         if(VerifySent(comment))
           {
            if(m_log != NULL)
               m_log.Info("order already exists (comment " + comment + ") - adopt, no resend");
            return(true);
         }
         ZeroMemory(res);
         bool ok = false;
         if(req.type == ORDER_TYPE_BUY || req.type == ORDER_TYPE_SELL)
           {
            m_trade.SetExpertMagicNumber(HB_MAGIC_BASE);
            m_trade.SetDeviationInPoints((ulong)req.deviation);
            m_trade.SetTypeFilling(FillMode());
            if(req.type == ORDER_TYPE_BUY)
               ok = m_trade.OrderBuy(req.volume, m_prof.Symbol(), req.price,
                                     req.sl, req.tp, ORDER_TIME_GTC, 0, req.comment);
            else
               ok = m_trade.OrderSell(req.volume, m_prof.Symbol(), req.price,
                                      req.sl, req.tp, ORDER_TIME_GTC, 0, req.comment);
            res.retcode = m_trade.ResultRetcode();
            res.order   = m_trade.ResultOrder();
            res.deal    = m_trade.ResultDeal();
            res.bid     = m_trade.ResultBid();
            res.ask     = m_trade.ResultAsk();
            if(!ok && res.retcode == 0)
               res.retcode = TRADE_RETCODE_ERROR;
           }
         else
           {
            //--- pending limit: raw OrderSend (CTrade wraps market orders only)
            req.action      = TRADE_ACTION_PENDING;
            req.type_time   = ORDER_TIME_GTC;
            req.type_filling= FillMode();
            if(!OrderSend(req, res))
              {
               if(res.retcode == 0)
                  res.retcode = TRADE_RETCODE_ERROR;
              }
           }
         if(res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_PLACED)
           {
            m_lastSendBar = iTime(m_prof.Symbol(), PERIOD_M5, 0);
            if(m_log != NULL)
               m_log.Info("order sent: " + comment + " type=" + IntegerToString((int)req.type)
                          + " lots=" + DoubleToString(req.volume, 2)
                          + " price=" + DoubleToString(req.price, (int)SymbolInfoInteger(m_prof.Symbol(), SYMBOL_DIGITS))
                          + " retcode=" + IntegerToString(res.retcode));
            return(true);
         }
         //--- SL/TP rejected: 7.2.2 retry once with 2x spread offset
         if(res.retcode == TRADE_RETCODE_INVALID_STOPS)
           {
            const double tick = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_SIZE);
            const double sp2  = 2.0 * SymbolInfoInteger(m_prof.Symbol(), SYMBOL_SPREAD) * tick;
            if(req.type == ORDER_TYPE_SELL || req.type == ORDER_TYPE_SELL_LIMIT)
               req.sl = req.sl + sp2;    // SELL: SL above, move up by 2x spread
            else
               req.tp = req.tp + sp2;    // BUY: TP up by 2x spread
            if(m_log != NULL)
               m_log.Warn("INVALID_STOPS - retry once with 2x spread offset (" + comment + ")");
            //--- next attempt carries the fixed stops
            continue;
           }
         if(Retriable(res.retcode))
           {
            if(m_log != NULL)
               m_log.Warn("transient retcode " + IntegerToString(res.retcode)
                          + " on " + comment + " - retry in " + IntegerToString(wait) + " ms");
            Sleep(wait);
            wait = wait * 2;             // 250, 500, 1000
            continue;
           }
         //--- permanent failure
         if(m_log != NULL)
            m_log.Error("order FAILED: " + comment + " retcode=" + IntegerToString(res.retcode)
                        + " (" + m_trade.ResultRetcodeDescription() + ")");
         m_lastSendBar = iTime(m_prof.Symbol(), PERIOD_M5, 0);
         return(false);
        }
      if(m_log != NULL)
         m_log.Error("order retries exhausted: " + comment);
      m_lastSendBar = iTime(m_prof.Symbol(), PERIOD_M5, 0);
      return(false);
     }

public:
   CHB_OrderExecutor() : m_data(NULL), m_prof(NULL), m_cal(NULL), m_lib(NULL),
                         m_log(NULL), m_risk(NULL), m_lastSendBar(0), m_hedging(false) {}
   //--- 7.9 exact Init (data, prof, cal, lib, log, risk)
   void Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_Calibrator *cal,
             CHB_ParamLibrary *lib, CHB_Logger *log, CHB_RiskManager *risk)
     {
      m_data = data;
      m_prof = prof;
      m_cal  = cal;
      m_lib  = lib;
      m_p    = m_lib.Get(prof.Class(), PERIOD_M5);
      m_log  = log;
      m_risk = risk;
      m_lastSendBar = 0;
      m_hedging = Hedging();
      m_trade.SetExpertMagicNumber(HB_MAGIC_BASE);
     }

   //--- 7.1.2: market or limit BUY (price <= 0 = market)
   bool Buy(const string comment, const double lots, const double price,
            const double sl, const double tp, const double deviationPoints)
     {
      if(m_prof == NULL || m_lib == NULL)
         return(false);
      //--- the 7.2.1 pre-flight ran at the call site (Controller); here
      //--- only the send cooldown guards the wire
      if(InCooldown())
        {
         if(m_log != NULL)
            m_log.Warn("cooldown active - send skipped: " + comment);
         return(false);
        }
      MqlTradeRequest req;
      ZeroMemory(req);
      req.symbol   = m_prof.Symbol();
      req.volume   = lots;
      req.sl       = sl;
      req.tp       = tp;
      req.comment  = comment;
      req.magic    = HB_MAGIC_BASE;
      req.deviation= (ulong)MathMax(deviationPoints,
                                   DeviationPoints(price, sl));
      if(price <= 0.0)
         req.type = ORDER_TYPE_BUY;
      else
        {
         //--- pending: normalized to market when it would fill immediately
         const double ask = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_ASK);
         if(price >= ask)
            req.type = ORDER_TYPE_BUY;
         else
           {
            req.type  = ORDER_TYPE_BUY_LIMIT;
            req.price = price;
           }
        }
      if(req.type == ORDER_TYPE_BUY)
         req.price = 0.0;
      MqlTradeResult res;
      return(SendWithRetries(req, res, comment));
     }

   //--- 7.1.2: market or limit SELL (price <= 0 = market)
   bool Sell(const string comment, const double lots, const double price,
             const double sl, const double tp, const double deviationPoints)
     {
      if(m_prof == NULL || m_lib == NULL)
         return(false);
      if(InCooldown())
        {
         if(m_log != NULL)
            m_log.Warn("cooldown active - send skipped: " + comment);
         return(false);
        }
      MqlTradeRequest req;
      ZeroMemory(req);
      req.symbol   = m_prof.Symbol();
      req.volume   = lots;
      req.sl       = sl;
      req.tp       = tp;
      req.comment  = comment;
      req.magic    = HB_MAGIC_BASE;
      req.deviation= (ulong)MathMax(deviationPoints,
                                   DeviationPoints(price, sl));
      if(price <= 0.0)
         req.type = ORDER_TYPE_SELL;
      else
        {
         const double bid = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_BID);
         if(price <= bid)
            req.type = ORDER_TYPE_SELL;
         else
           {
            req.type  = ORDER_TYPE_SELL_LIMIT;
            req.price = price;
           }
        }
      if(req.type == ORDER_TYPE_SELL)
         req.price = 0.0;
      MqlTradeResult res;
      return(SendWithRetries(req, res, comment));
     }

   //--- 7.1.2: move SL/TP (never called for a market fill)
   bool Modify(const ulong ticket, const double sl, const double tp)
     {
      if(SelectPosition(ticket))
        {
         const bool ok = m_trade.PositionModify(ticket, sl, tp);
         if(!ok && m_log != NULL)
            m_log.Warn("modify failed ticket=" + IntegerToString((long)ticket)
                       + " retcode=" + IntegerToString(m_trade.ResultRetcode()));
         return(ok);
        }
      if(SelectOrder(ticket))
        {
         //--- CTrade::OrderModify needs the (unchanged) limit price
         const double px = OrderGetDouble(ORDER_PRICE_OPEN);
         const bool ok = m_trade.OrderModify(ticket, px, sl, tp);
         if(!ok && m_log != NULL)
            m_log.Warn("order modify failed ticket=" + IntegerToString((long)ticket)
                       + " retcode=" + IntegerToString(m_trade.ResultRetcode()));
         return(ok);
        }
      return(false);
     }

   //--- 7.1.2: cancel a pending, or close a position
   bool Cancel(const ulong ticket)
     {
      if(SelectOrder(ticket))
         return(m_trade.OrderDelete(ticket));
      if(SelectPosition(ticket))
        {
         const double vol = PositionGetDouble(POSITION_VOLUME);
         if(POSITION_TYPE_BUY == (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE))
            return(m_trade.Sell(vol, m_prof.Symbol(), 0.0, 0.0, 0.0,
                                ORDER_TIME_GTC, 0, "HB_CLOSE"));
         else
            return(m_trade.Buy(vol, m_prof.Symbol(), 0.0, 0.0, 0.0,
                               ORDER_TIME_GTC, 0, "HB_CLOSE"));
        }
      return(false);
     }

   //--- 7.3.1 / 7.5.2: close every position and delete every pending
   int CloseAll(const string comment, const double deviationPoints)
     {
      int n = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         const ulong t = PositionGetTicket(i);
         if(t == 0)
            continue;
         if(PositionGetString(POSITION_SYMBOL) != m_prof.Symbol())
            continue;
         if(PositionGetInteger(POSITION_MAGIC) != HB_MAGIC_BASE)
            continue;
         bool ok = false;
         const double vol = PositionGetDouble(POSITION_VOLUME);
         if(POSITION_TYPE_BUY == (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE))
            ok = m_trade.Sell(vol, m_prof.Symbol(), 0.0, 0.0, 0.0,
                              ORDER_TIME_GTC, 0, comment);
         else
            ok = m_trade.Buy(vol, m_prof.Symbol(), 0.0, 0.0, 0.0,
                             ORDER_TIME_GTC, 0, comment);
         if(ok)
            n++;
        }
      for(int i = OrdersTotal() - 1; i >= 0; i--)
        {
         const ulong t = OrderGetTicket(i);
         if(t == 0)
            continue;
         if(OrderGetString(ORDER_SYMBOL) != m_prof.Symbol())
            continue;
         if(OrderGetInteger(ORDER_MAGIC) != HB_MAGIC_BASE)
            continue;
         if(m_trade.OrderDelete(t))
            n++;
        }
      if(m_log != NULL)
         m_log.Warn("CloseAll(" + comment + "): " + IntegerToString(n) + " closed/deleted");
      return(n);
     }

   //--- 7.1.2: the positions and pendings of this machine (facts only;
   //--- management flags live in TradeManager's memory)
   int Trades(SHB_TradeState out[])
     {
      ArrayResize(out, 0);
      //--- positions
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         const ulong t = PositionGetTicket(i);
         if(t == 0)
            continue;
         if(PositionGetString(POSITION_SYMBOL) != m_prof.Symbol())
            continue;
         if(PositionGetInteger(POSITION_MAGIC) != HB_MAGIC_BASE)
            continue;
         SHB_TradeState s;
         ZeroMemory(s);
         s.ticket       = t;
         s.kind         = HB_TK_POSITION;
         s.direction    = (POSITION_TYPE_BUY == (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE)) ? 1 : -1;
         s.lots         = PositionGetDouble(POSITION_VOLUME);
         s.entryActual  = PositionGetDouble(POSITION_PRICE_OPEN);
         s.slCurrent    = PositionGetDouble(POSITION_SL);
         s.tp           = PositionGetDouble(POSITION_TP);
         s.sentTime     = (datetime)PositionGetInteger(POSITION_TIME);
         s.fillTime     = s.sentTime;
         s.setupId      = SetupIdFromComment(PositionGetString(POSITION_COMMENT));
         s.paper        = false;
         s.adopted      = false;
         s.barsSinceFill= 0;
         s.beDone       = false;
         s.trailLevel   = 0.0;
         s.mfeR = 0.0; s.maeR = 0.0;
         s.riskMoney    = RiskFor(t);
         if(s.riskMoney <= 0.0 && s.slCurrent > 0.0)
            s.riskMoney = ExecRisk(s.entryActual, s.slCurrent, s.lots);
         s.lastModBar   = 0;
         s.plan.entryType = HB_ENTRY_MARKET;
         s.plan.entry   = s.entryActual;
         s.plan.sl      = PositionGetDouble(POSITION_SL);
         s.plan.tp      = PositionGetDouble(POSITION_TP);
         s.plan.expiryBars = 0;
         s.plan.cancelLevel = 0.0;
         s.plan.direction   = s.direction;
         s.plan.lots    = s.lots;
         s.plan.setupId = s.setupId;
         s.trailProfile = HB_TRAIL_NONE;
         const int n = ArraySize(out);
         ArrayResize(out, n + 1);
         out[n] = s;
        }
      //--- pending orders
      for(int i = OrdersTotal() - 1; i >= 0; i--)
        {
         const ulong t = OrderGetTicket(i);
         if(t == 0)
            continue;
         if(OrderGetString(ORDER_SYMBOL) != m_prof.Symbol())
            continue;
         if(OrderGetInteger(ORDER_MAGIC) != HB_MAGIC_BASE)
            continue;
         const long otype = OrderGetInteger(ORDER_TYPE);
         if(otype != ORDER_TYPE_BUY_LIMIT && otype != ORDER_TYPE_SELL_LIMIT)
            continue;
         SHB_TradeState s;
         ZeroMemory(s);
         s.ticket       = t;
         s.kind        = HB_TK_PENDING;
         s.direction    = (otype == ORDER_TYPE_BUY_LIMIT) ? 1 : -1;
         s.lots         = OrderGetDouble(ORDER_VOLUME_CURRENT);
         s.entryActual  = OrderGetDouble(ORDER_PRICE_OPEN);
         s.slCurrent    = OrderGetDouble(ORDER_SL);
         s.tp           = OrderGetDouble(ORDER_TP);
         s.sentTime     = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
         s.fillTime     = 0;
         s.setupId      = SetupIdFromComment(OrderGetString(ORDER_COMMENT));
         s.paper        = false;
         s.adopted      = false;
         s.barsSinceFill= 0;
         s.beDone       = false;
         s.trailLevel   = 0.0;
         s.mfeR = 0.0; s.maeR = 0.0;
         s.riskMoney    = RiskFor(t);
         if(s.riskMoney <= 0.0 && s.slCurrent > 0.0)
            s.riskMoney = ExecRisk(s.entryActual, s.slCurrent, s.lots);
         s.lastModBar   = 0;
         s.plan.entryType = HB_ENTRY_LIMIT;
         s.plan.entry   = s.entryActual;
         s.plan.sl      = s.slCurrent;
         s.plan.tp      = s.tp;
         s.plan.expiryBars = 0;
         s.plan.cancelLevel = 0.0;
         s.plan.direction   = s.direction;
         s.plan.lots    = s.lots;
         s.plan.setupId = s.setupId;
         s.trailProfile = HB_TRAIL_NONE;
         const int n = ArraySize(out);
         ArrayResize(out, n + 1);
         out[n] = s;
        }
      return(ArraySize(out));
     }

   //--- 7.1.2: account equity (real account in this broker)
   double Equity()
     {
      return(AccountInfoDouble(ACCOUNT_EQUITY));
     }

   //--- bar hook: the real broker's state comes from the terminal, so
   //--- there is nothing to advance here (the paper broker uses it)
   void OnNewBar()
     {
     }

   //--- 7.2.3: store money at risk at fill time (HB_R_<positionId>)
   void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request,
                           const MqlTradeResult &result)
     {
      if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
        {
         const long magic = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
         if(magic != HB_MAGIC_BASE)
            return;
         if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != m_prof.Symbol())
            return;
         const long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
         if(entry != DEAL_ENTRY_IN && entry != DEAL_ENTRY_INOUT)
            return;
         const long posId = HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
         //--- risk money = |entry - SL| in ticks x tick value x lots (SL known
         //--- from the position right after the fill; best effort here)
         double sl = 0.0, open = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
         double lots = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
         if(PositionSelectByTicket(posId))
           {
            sl   = PositionGetDouble(POSITION_SL);
            lots = PositionGetDouble(POSITION_VOLUME);
            open = PositionGetDouble(POSITION_PRICE_OPEN);
           }
         double risk = 0.0;
         const double tick = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_SIZE);
         const double tv   = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_VALUE);
         if(sl > 0.0 && tick > 0.0)
            risk = MathAbs(open - sl) / tick * tv * lots;
         GlobalVariableSet("HB_R_" + IntegerToString(posId), risk);
         if(m_log != NULL)
            m_log.Info("FILL pos=" + IntegerToString(posId)
                       + " lots=" + DoubleToString(lots, 2)
                       + " risk=" + DoubleToString(risk, 2));
        }
      if(trans.type == TRADE_TRANSACTION_REQUEST_REJECTED)
        {
         if(m_log != NULL)
            m_log.Error("request rejected retcode=" + IntegerToString((int)result.retcode));
        }
     }

   //--- helpers -----------------------------------------------------
   int SetupIdFromComment(const string comment)
     {
      if(StringFind(comment, "HB:") != 0)
         return(-1);
      return((int)StringToInteger(StringSubstr(comment, 3)));
     }
   //--- money at risk at the stop when the global is not written yet
   double ExecRisk(const double entry, const double sl, const double lots)
     {
      const double tick = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_SIZE);
      const double tv   = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_VALUE);
      if(tick <= 0.0 || tv <= 0.0 || sl <= 0.0)
         return(0.0);
      return(MathAbs(entry - sl) / tick * tv * lots);
     }
   double RiskFor(const ulong ticket)
     {
      const string key = "HB_R_" + IntegerToString((long)ticket);
      if(GlobalVariableCheck(key))
         return(GlobalVariableGet(key));
      return(0.0);
     }
   bool SelectPosition(const ulong ticket)
     {
      if(!PositionSelectByTicket(ticket))
         return(false);
      return(PositionGetString(POSITION_SYMBOL) == m_prof.Symbol() &&
             PositionGetInteger(POSITION_MAGIC) == HB_MAGIC_BASE);
     }
   bool SelectOrder(const ulong ticket)
     {
      if(!OrderSelect(ticket))
         return(false);
      return(OrderGetString(ORDER_SYMBOL) == m_prof.Symbol() &&
             OrderGetInteger(ORDER_MAGIC) == HB_MAGIC_BASE);
     }
  };

#endif // HUBOT_ORDEREXECUTOR_MQH
