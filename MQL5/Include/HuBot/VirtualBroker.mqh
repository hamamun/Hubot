//+------------------------------------------------------------------+
//| VirtualBroker.mqh  -  Part 7 (7.1.3)                              |
//| Paper trading: the same CHB_IBroker as the real broker, but       |
//| every fill and every exit happens inside the EA, on closed bars:   |
//|   market orders  - fill immediately at the current price           |
//|   limit orders   - fill on the next bar's touch                    |
//|   exits          - closed-bar high/low; stop first on a tie        |
//| The virtual account starts from the real equity and accumulates    |
//| closed paper results plus the floating result (7.1.3).             |
//| No chart drawings, no real orders.                                 |
//+------------------------------------------------------------------+
#ifndef HUBOT_VIRTUALBROKER_MQH
#define HUBOT_VIRTUALBROKER_MQH

#include "Config.mqh"
#include "Logger.mqh"
#include "InstrumentProfile.mqh"
#include "ParamLibrary.mqh"
#include "Broker.mqh"
#include "TradeLedger.mqh"

class CHB_VirtualBroker : public CHB_IBroker
  {
private:
   CHB_InstrumentProfile *m_prof;
   CHB_ParamLibrary      *m_lib;
   CHB_Logger            *m_log;
   CHB_TradeLedger       *m_ledger;
   bool                   m_started;         // virtual account seeded
   double                 m_virtualEquity;   // closed results + seed
   SHB_TradeState         m_positions[];     // open virtual positions
   SHB_TradeState         m_pendings[];      // open virtual limits

   double TickValue() const
     {
      return(SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_VALUE));
     }
   double TickSize() const
     {
      return(SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_SIZE));
     }
   //--- floating P/L of the open paper book
   double Floating() const
     {
      double sum = 0.0;
      const double tv = TickValue();
      const double ts = TickSize();
      if(tv <= 0.0 || ts <= 0.0)
         return(0.0);
      for(int i = 0; i < ArraySize(m_positions); i++)
        {
         const SHB_TradeState p = m_positions[i];   // copy: no refs to elements
         const double cur = (p.direction == 1)
                            ? SymbolInfoDouble(m_prof.Symbol(), SYMBOL_BID)
                            : SymbolInfoDouble(m_prof.Symbol(), SYMBOL_ASK);
         sum += (cur - p.entryActual) / ts * tv * p.lots * p.direction;
        }
      return(sum);
     }
   //--- close one virtual position at a known price and book it
   void CloseVirtual(const int idx, const double price, const ENUM_HB_EXIT_REASON reason)
     {
      if(idx < 0 || idx >= ArraySize(m_positions))
         return;
      const SHB_TradeState p = m_positions[idx];
      const double tv = TickValue();
      const double ts = TickSize();
      double profit = 0.0;
      if(tv > 0.0 && ts > 0.0)
         profit = (price - p.entryActual) / ts * tv * p.lots * p.direction;
      m_virtualEquity += profit;
      //--- ledger record (7.6.1 fields we know)
      SHB_TradeRecord rec;
      ZeroMemory(rec);
      rec.ticket       = p.ticket;
      rec.setupId      = p.setupId;
      rec.direction    = p.direction;
      rec.sentTime     = p.sentTime;
      rec.fillTime     = p.fillTime;
      rec.closeTime    = TimeCurrent();
      rec.planEntry    = p.plan.entry;
      rec.entryActual  = p.entryActual;
      rec.sl0          = p.plan.sl;
      rec.tp           = p.tp;
      rec.lots         = p.lots;
      rec.closePrice   = price;
      rec.profit       = profit;
      rec.riskMoney    = p.riskMoney;
      rec.resultR      = (p.riskMoney > 0.0) ? profit / p.riskMoney : 0.0;
      rec.exitReason   = reason;
      rec.barsHeld     = p.barsSinceFill;
      rec.mfeR         = p.mfeR;
      rec.maeR         = p.maeR;
      rec.paper        = true;
      rec.trailProfile = p.trailProfile;
      if(m_ledger != NULL)
         m_ledger.AddPaperClosed(rec);
      if(m_log != NULL)
         m_log.Info("PAPER CLOSE " + IntegerToString((long)p.ticket)
                    + " setup=" + IntegerToString(p.setupId)
                    + " price=" + DoubleToString(price, (int)SymbolInfoInteger(m_prof.Symbol(), SYMBOL_DIGITS))
                    + " reason=" + HB_ExitReasonName(reason)
                    + " R=" + DoubleToString(rec.resultR, 2));
      //--- remove from the open list
      const int n = ArraySize(m_positions);
      for(int j = idx; j < n - 1; j++)
         m_positions[j] = m_positions[j + 1];
      ArrayResize(m_positions, n - 1);
     }

public:
   CHB_VirtualBroker() : m_prof(NULL), m_lib(NULL), m_log(NULL), m_ledger(NULL),
                         m_started(false), m_virtualEquity(0.0) {}
   void Init(CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib, CHB_Logger *log)
     {
      m_prof = prof;
      m_lib  = lib;
      m_log  = log;
      ArrayResize(m_positions, 0);
      ArrayResize(m_pendings, 0);
      //--- seed from the real equity at first start (7.1.3)
      m_virtualEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      m_started = true;
     }
   void SetLedger(CHB_TradeLedger *ledger) { m_ledger = ledger; }

   //--- 7.1.2: market fills at once, limit waits for the next bar touch
   bool Buy(const string comment, const double lots, const double price,
            const double sl, const double tp, const double deviationPoints)
     {
      return(Enter(1, comment, lots, price, sl, tp));
     }
   bool Sell(const string comment, const double lots, const double price,
             const double sl, const double tp, const double deviationPoints)
     {
      return(Enter(-1, comment, lots, price, sl, tp));
     }
   bool Enter(const int dir, const string comment, const double lots,
              const double price, const double sl, const double tp)
     {
      if(lots <= 0.0)
         return(false);
      SHB_TradeState s;
      ZeroMemory(s);
      s.ticket     = NextTicket();
      s.direction  = dir;
      s.lots       = lots;
      s.slCurrent  = sl;
      s.tp         = tp;
      s.sentTime   = TimeCurrent();
      s.paper      = true;
      s.riskMoney  = (sl > 0.0 && TickSize() > 0.0)
                     ? MathAbs((price > 0.0 ? price : CurrentPrice(dir)) - sl)
                       / TickSize() * TickValue() * lots : 0.0;
      s.plan.entryType = (price > 0.0) ? HB_ENTRY_LIMIT : HB_ENTRY_MARKET;
      s.plan.entry = (price > 0.0) ? price : CurrentPrice(dir);
      s.plan.sl    = sl;
      s.plan.tp    = tp;
      s.plan.lots  = lots;
      s.plan.direction = dir;
      s.plan.setupId   = SetupIdFromComment(comment);
      s.setupId     = s.plan.setupId;
      if(price <= 0.0)
        {
         //--- market: fill now at the current price
         s.fillTime   = TimeCurrent();
         s.entryActual= CurrentPrice(dir);
         const int n = ArraySize(m_positions);
         ArrayResize(m_positions, n + 1);
         m_positions[n] = s;
         if(m_log != NULL)
            m_log.Info("PAPER FILL market " + comment + " lots=" + DoubleToString(lots, 2)
                       + " at " + DoubleToString(s.entryActual,
                                                (int)SymbolInfoInteger(m_prof.Symbol(), SYMBOL_DIGITS)));
         return(true);
        }
      //--- pending limit: next-bar touch
      s.entryActual = price;
      s.fillTime    = 0;
      const int n = ArraySize(m_pendings);
      ArrayResize(m_pendings, n + 1);
      m_pendings[n] = s;
      if(m_log != NULL)
         m_log.Info("PAPER PENDING " + comment + " lots=" + DoubleToString(lots, 2)
                    + " at " + DoubleToString(price,
                                             (int)SymbolInfoInteger(m_prof.Symbol(), SYMBOL_DIGITS)));
      return(true);
     }

   //--- 7.1.2: modify the virtual SL/TP
   bool Modify(const ulong ticket, const double sl, const double tp)
     {
      for(int i = 0; i < ArraySize(m_positions); i++)
         if(m_positions[i].ticket == ticket)
           {
            m_positions[i].slCurrent = sl;
            m_positions[i].tp = tp;
            return(true);
           }
      for(int i = 0; i < ArraySize(m_pendings); i++)
         if(m_pendings[i].ticket == ticket)
           {
            m_pendings[i].slCurrent = sl;
            m_pendings[i].tp = tp;
            return(true);
           }
      return(false);
     }

   //--- 7.1.2: cancel a virtual pending, or close a virtual position
   bool Cancel(const ulong ticket)
     {
      for(int i = 0; i < ArraySize(m_pendings); i++)
         if(m_pendings[i].ticket == ticket)
           {
            const int n = ArraySize(m_pendings);
            for(int j = i; j < n - 1; j++)
               m_pendings[j] = m_pendings[j + 1];
            ArrayResize(m_pendings, n - 1);
            if(m_log != NULL)
               m_log.Info("PAPER CANCEL pending " + IntegerToString((long)ticket));
            return(true);
           }
      for(int i = 0; i < ArraySize(m_positions); i++)
         if(m_positions[i].ticket == ticket)
           {
            CloseVirtual(i, CurrentPrice(-m_positions[i].direction), HB_XR_MANUAL);
            return(true);
           }
      return(false);
     }

   //--- 7.3.1 / 7.5.2: flatten the paper book
   int CloseAll(const string comment, const double deviationPoints)
     {
      int n = 0;
      while(ArraySize(m_positions) > 0)
        {
         CloseVirtual(0, CurrentPrice(-m_positions[0].direction), HB_XR_EMERGENCY);
         n++;
        }
      ArrayResize(m_pendings, 0);
      if(m_log != NULL)
         m_log.Warn("PAPER CloseAll(" + comment + "): " + IntegerToString(n) + " closed");
      return(n);
     }

   //--- one closed M5 bar: fill touched limits, then run the exits
   //--- (stop first when stop and target sit in the same bar)
   void OnNewBar()
     {
      if(!m_started)
         return;
      const int digits = (int)SymbolInfoInteger(m_prof.Symbol(), SYMBOL_DIGITS);
      //--- 1. limit fills on this bar's touch
      for(int i = ArraySize(m_pendings) - 1; i >= 0; i--)
        {
         const SHB_TradeState pend = m_pendings[i];
         const double high = iHigh(m_prof.Symbol(), PERIOD_M5, 1);
         const double low  = iLow(m_prof.Symbol(), PERIOD_M5, 1);
         bool touched = false;
         if(pend.direction == 1)
            touched = (low <= pend.entryActual);      // BUY limit: bar low touches
         else
            touched = (high >= pend.entryActual);     // SELL limit: bar high touches
         if(!touched)
            continue;
         //--- fill at the limit price (next-bar-touch rule)
         SHB_TradeState pos = pend;
         pos.kind       = HB_TK_POSITION;
         pos.fillTime   = iTime(m_prof.Symbol(), PERIOD_M5, 1);
         pos.entryActual= pend.entryActual;
         const int np = ArraySize(m_positions);
         ArrayResize(m_positions, np + 1);
         m_positions[np] = pos;
         //--- remove the pending
         const int n = ArraySize(m_pendings);
         for(int j = i; j < n - 1; j++)
            m_pendings[j] = m_pendings[j + 1];
         ArrayResize(m_pendings, n - 1);
         if(m_log != NULL)
            m_log.Info("PAPER FILL limit " + IntegerToString((long)pos.ticket)
                       + " at " + DoubleToString(pos.entryActual, digits));
        }
      //--- 2. exits on the closed bar (stop first on a tie)
      for(int i = ArraySize(m_positions) - 1; i >= 0; i--)
        {
         const SHB_TradeState p = m_positions[i];
         const double high = iHigh(m_prof.Symbol(), PERIOD_M5, 1);
         const double low  = iLow(m_prof.Symbol(), PERIOD_M5, 1);
         //--- MFE / MAE on the closed bar (7.4.3)
         const double best  = (p.direction == 1) ? high : low;
         const double worst = (p.direction == 1) ? low  : high;
         const double tv = TickValue();
         const double ts = TickSize();
         if(tv > 0.0 && ts > 0.0 && p.riskMoney > 0.0)
           {
            const double mfe = (best - p.entryActual) / ts * tv * p.lots * p.direction / p.riskMoney;
            const double mae = (worst - p.entryActual) / ts * tv * p.lots * p.direction / p.riskMoney;
            m_positions[i].mfeR = MathMax(m_positions[i].mfeR, mfe);
            m_positions[i].maeR = MathMin(m_positions[i].maeR, mae);
           }
         //--- stop first (7.1.3)
         bool stopHit = false;
         if(p.slCurrent > 0.0)
           {
            if(p.direction == 1)
               stopHit = (low <= p.slCurrent);
            else
               stopHit = (high >= p.slCurrent);
           }
         if(stopHit)
           {
            const double slNow = m_positions[i].slCurrent;
            const ENUM_HB_EXIT_REASON r =
               (MathAbs(slNow - p.plan.sl) < _Point * 0.5) ? HB_XR_SL : HB_XR_SL_TRAIL;
            CloseVirtual(i, slNow, r);
            continue;
           }
         //--- target
         if(p.tp > 0.0)
           {
            bool tpHit = false;
            if(p.direction == 1)
               tpHit = (high >= p.tp);
            else
               tpHit = (low <= p.tp);
            if(tpHit)
              {
               CloseVirtual(i, m_positions[i].tp, HB_XR_TP);
               continue;
              }
           }
        }
     }

   //--- 7.1.2: virtual account equity = seed + closed + floating (7.1.3)
   double Equity()
     {
      return(m_virtualEquity + Floating());
     }

   int Trades(SHB_TradeState &out[])
     {
      const int np = ArraySize(m_positions);
      const int nd = ArraySize(m_pendings);
      ArrayResize(out, np + nd);
      for(int i = 0; i < np; i++)
         out[i] = m_positions[i];
      for(int i = 0; i < nd; i++)
         out[np + i] = m_pendings[i];
      return(np + nd);
     }

   //--- 7.7: paper book and virtual equity survive a restart (key=value)
   bool SaveState(const int file_h)
     {
      if(file_h == INVALID_HANDLE)
         return(false);
      if(FileWriteString(file_h, "vb.eq=" + DoubleToString(m_virtualEquity, 8) + "\n") == 0)
         return(false);
      const bool posOk = SaveList(file_h, "vb.pos=", m_positions);
      const bool penOk = SaveList(file_h, "vb.pen=", m_pendings);
      return(posOk && penOk);
     }
   bool LoadState(const int file_h)
     {
      if(file_h == INVALID_HANDLE)
         return(false);
      ArrayResize(m_positions, 0);
      ArrayResize(m_pendings, 0);
      while(!FileIsEnding(file_h))
        {
         string line = FileReadString(file_h);
         if(StringFind(line, "vb.eq=") == 0)
           {
            m_virtualEquity = StringToDouble(StringSubstr(line, 6));
            m_started = true;
            continue;
           }
         if(StringFind(line, "vb.pos=") == 0)
           {
            SHB_TradeState s;
            if(!ParseState(StringSubstr(line, 7), s))
               continue;
            const int n = ArraySize(m_positions);
            ArrayResize(m_positions, n + 1);
            m_positions[n] = s;
            continue;
           }
         if(StringFind(line, "vb.pen=") == 0)
           {
            SHB_TradeState s;
            if(!ParseState(StringSubstr(line, 7), s))
               continue;
            const int n = ArraySize(m_pendings);
            ArrayResize(m_pendings, n + 1);
            m_pendings[n] = s;
           }
        }
      return(m_started);
     }

private:
   bool SaveList(const int file_h, const string key, const SHB_TradeState &list[])
     {
      for(int i = 0; i < ArraySize(list); i++)
        {
         const SHB_TradeState s = list[i];
         if(FileWriteString(file_h, key +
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
                        (s.adopted ? "1" : "0") + "\n") == 0)
            return(false);
        }
      return(true);
     }
   bool ParseState(const string payload, SHB_TradeState &out)
     {
      string parts[];
      if(StringSplit(payload, '\t', parts) < 16)
         return(false);
      ZeroMemory(out);
      out.ticket      = (ulong)StringToInteger(parts[0]);
      out.kind        = (ENUM_HB_TRADE_KIND)(int)StringToInteger(parts[1]);
      out.setupId     = (int)StringToInteger(parts[2]);
      out.direction   = (int)StringToInteger(parts[3]);
      out.lots        = StringToDouble(parts[4]);
      out.entryActual = StringToDouble(parts[5]);
      out.slCurrent   = StringToDouble(parts[6]);
      out.tp          = StringToDouble(parts[7]);
      out.sentTime    = (datetime)StringToInteger(parts[8]);
      out.fillTime    = (datetime)StringToInteger(parts[9]);
      out.riskMoney   = StringToDouble(parts[10]);
      out.mfeR        = StringToDouble(parts[11]);
      out.maeR        = StringToDouble(parts[12]);
      out.beDone      = parts[13] == "1";
      out.trailLevel  = StringToDouble(parts[14]);
      out.adopted     = parts[15] == "1";
      out.paper       = true;
      return(true);
     }
   double CurrentPrice(const int dir)
     {
      return(dir == 1 ? SymbolInfoDouble(m_prof.Symbol(), SYMBOL_ASK)
                      : SymbolInfoDouble(m_prof.Symbol(), SYMBOL_BID));
     }
   ulong NextTicket()
     {
      static ulong s_next = 0;
      if(s_next == 0)
         s_next = (ulong)TimeCurrent() * 1000;
      s_next++;
      return(s_next);
     }
   int SetupIdFromComment(const string comment)
     {
      if(StringFind(comment, "HB:") != 0)
         return(-1);
      return((int)StringToInteger(StringSubstr(comment, 3)));
     }
  };

#endif // HUBOT_VIRTUALBROKER_MQH
