//+------------------------------------------------------------------+
//| TradeLedger.mqh  -  Part 7 (7.3.3)                                |
//| What has already happened, before any new order:                  |
//|   Closed(from, to, out[])  - closed trades in the window          |
//|   ConsecutiveLosses()      - current loss streak (0.25R rule)     |
//|   DayResultPct()           - realized result of the server day    |
//| Real account: read from the deal history (magic range 20260000).  |
//| Paper mode: the in-memory virtual ledger written by VirtualBroker.|
//+------------------------------------------------------------------+
#ifndef HUBOT_TRADELEDGER_MQH
#define HUBOT_TRADELEDGER_MQH

#include "Config.mqh"
#include "Logger.mqh"
#include "InstrumentProfile.mqh"
#include "ParamLibrary.mqh"

class CHB_TradeLedger
  {
private:
   CHB_InstrumentProfile *m_prof;
   CHB_ParamLibrary      *m_lib;
   SHB_Params           m_p;             // cached Get(class, M5)
   CHB_Logger            *m_log;
   bool                   m_paper;        // paper mode: use the virtual ledger
   SHB_TradeRecord        m_paperTrades[];// virtual closed trades (survive restarts)
   //--- real-history helpers
   bool   IsHuBotDeal(const long magic) const
     {
      return(magic >= HB_MAGIC_BASE && magic < HB_MAGIC_BASE + 10000);
     }
   //--- count losses for the streak, walking the array newest first
   int    StreakFrom(const SHB_TradeRecord &recs[]) const
     {
      const double th = m_p.lossThresholdR;
      int streak = 0;
      for(int i = ArraySize(recs) - 1; i >= 0; i--)
        {
         const double r = recs[i].resultR;
         if(r <= -th)
            streak++;
         else if(r >= th)
            break;                       // a win ends the streak
        }
      return(streak);
     }

public:
   //--- wiring (extra method beyond 7.9: needed for paper/real choice)
   void Init(CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib, CHB_Logger *log)
     {
      m_prof = prof;
      m_lib  = lib;
      m_p    = m_lib.Get(prof.Class(), PERIOD_M5);
      m_log  = log;
      m_paper = false;
      ArrayResize(m_paperTrades, 0);
     }
   void SetPaperMode(const bool paper) { m_paper = paper; }

   //--- 7.9: closed trades in [from, to] into out[]; returns the count
   int Closed(const datetime from, const datetime to, SHB_TradeRecord &out[])
     {
      ArrayResize(out, 0);
      if(m_paper)
        {
         //--- paper: the virtual ledger
         for(int i = 0; i < ArraySize(m_paperTrades); i++)
           {
            if(m_paperTrades[i].closeTime >= from && m_paperTrades[i].closeTime <= to)
              {
               const int n = ArraySize(out);
               ArrayResize(out, n + 1);
               out[n] = m_paperTrades[i];
              }
           }
         return(ArraySize(out));
        }
      //--- real: pair entry/exit deals of the HuBot magic range
      if(!HistorySelect(from, to))
        {
         if(m_log != NULL)
            m_log.Warn("ledger: HistorySelect failed");
         return(0);
        }
      const int deals = HistoryDealsTotal();
      //--- first pass: remember entry deals per position
      //--- (single-symbol chart: deals are already filtered by symbol below)
      int count = 0;
      for(int i = 0; i < deals; i++)
        {
         const ulong ticket = HistoryDealGetTicket(i);
         if(ticket == 0)
            continue;
         if(!IsHuBotDeal(HistoryDealGetInteger(ticket, DEAL_MAGIC)))
            continue;
         if(HistoryDealGetInteger(ticket, DEAL_ENTRY) != DEAL_ENTRY_OUT)
            continue;
         if(HistoryDealGetString(ticket, DEAL_SYMBOL) != m_prof.Symbol())
            continue;
         //--- exit deal: build the record from the paired entry
         const long posId  = HistoryDealGetInteger(ticket, DEAL_POSITION_ID);
         const long dealType = HistoryDealGetInteger(ticket, DEAL_TYPE);
         const double prf  = HistoryDealGetDouble(ticket, DEAL_PROFIT)
                             + HistoryDealGetDouble(ticket, DEAL_SWAP)
                             + HistoryDealGetDouble(ticket, DEAL_COMMISSION);
         double risk = 0.0;
         if(GlobalVariableCheck("HB_R_" + IntegerToString(posId)))
            risk = GlobalVariableGet("HB_R_" + IntegerToString(posId));
         SHB_TradeRecord rec;
         ZeroMemory(rec);
         rec.ticket         = (ulong)posId;
         // Exit deal side is opposite the original hedging position side.
         rec.direction      = (dealType == DEAL_TYPE_SELL ? 1
                               : dealType == DEAL_TYPE_BUY ? -1 : 0);
         rec.closeTime      = (datetime)HistoryDealGetInteger(ticket, DEAL_TIME);
         rec.closePrice     = HistoryDealGetDouble(ticket, DEAL_PRICE);
         rec.profit         = prf;
         rec.riskMoney      = risk;
         rec.resultR        = (risk > 0.0) ? prf / risk : 0.0;
         rec.exitReason     = HB_XR_UNKNOWN;
         rec.paper          = false;
         rec.setupId        = (int)HistoryDealGetInteger(ticket, DEAL_ORDER);
         //--- entry side (best effort: same position id)
         rec.fillTime       = 0;
         rec.planEntry      = 0.0;
         rec.entryActual    = 0.0;
         rec.lots           = MathAbs(HistoryDealGetDouble(ticket, DEAL_VOLUME));
         rec.tp             = 0.0;
         rec.sl0            = 0.0;
         rec.barsHeld        = 0;
         rec.mfeR           = 0.0;
         rec.maeR           = 0.0;
         rec.tier           = HB_TIER_NONE;
         rec.confidence     = 0.0;
         rec.reversalClass  = HB_RCLASS_UNKNOWN;
         rec.locationQuality= HB_LQ_NONE;
         rec.slippagePoints = 0.0;
         rec.spreadAtSend   = 0.0;
         rec.latencyMs      = 0;
         rec.trailProfile   = HB_TRAIL_NONE;
         const int n = ArraySize(out);
         ArrayResize(out, n + 1);
         out[n] = rec;
         count++;
        }
      return(count);
     }

   //--- 7.9: consecutive losses (LossThresholdR wins reset the streak)
   int ConsecutiveLosses()
     {
      if(m_paper)
         return(StreakFrom(m_paperTrades));
      //--- real: walk the last closed trades of the day window (30 days back)
      SHB_TradeRecord recs[];
      const int n = Closed(TimeCurrent() - 30 * 86400, TimeCurrent(), recs);
      if(n <= 0)
         return(0);
      return(StreakFrom(recs));
     }

   //--- 7.9: realized result of the current server day, in percent of equity
   double DayResultPct()
     {
      const double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq <= 0.0)
         return(0.0);
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      const datetime dayStart = TimeCurrent() - dt.hour * 3600 - dt.min * 60 - dt.sec;
      SHB_TradeRecord recs[];
      const int n = Closed(dayStart, TimeCurrent(), recs);
      double sum = 0.0;
      for(int i = 0; i < n; i++)
         sum += recs[i].profit;
      return(100.0 * sum / eq);
     }

   //--- 7.3.3: time of the last loss (probation's 6-hour clock)
   datetime LastLossTime()
     {
      const double th = m_p.lossThresholdR;
      if(m_paper)
        {
         for(int i = ArraySize(m_paperTrades) - 1; i >= 0; i--)
            if(m_paperTrades[i].resultR <= -th)
               return(m_paperTrades[i].closeTime);
         return(0);
        }
      SHB_TradeRecord recs[];
      const int n = Closed(TimeCurrent() - 30 * 86400, TimeCurrent(), recs);
      for(int i = n - 1; i >= 0; i--)
         if(recs[i].resultR <= -th)
            return(recs[i].closeTime);
      return(0);
     }

   //--- paper mode: VirtualBroker appends every closed virtual trade here
   void AddPaperClosed(const SHB_TradeRecord &rec)
     {
      const int n = ArraySize(m_paperTrades);
      ArrayResize(m_paperTrades, n + 1);
      m_paperTrades[n] = rec;
     }
   int PaperCount() const { return(ArraySize(m_paperTrades)); }

   //--- persistence (StateStore pass: paper records, key=value lines)
   bool SaveState(const int file_h)
     {
      if(file_h == INVALID_HANDLE)
         return(false);
      if(FileWriteString(file_h, "lg.count=" + IntegerToString(ArraySize(m_paperTrades)) + "\n") == 0)
         return(false);
      for(int i = 0; i < ArraySize(m_paperTrades); i++)
        {
         const SHB_TradeRecord r = m_paperTrades[i];
         const uint written = FileWriteString(file_h, "lg.rec=" +
                        IntegerToString((long)r.ticket) + "\t" +
                        IntegerToString(r.setupId) + "\t" +
                        IntegerToString(r.direction) + "\t" +
                        IntegerToString((long)r.sentTime) + "\t" +
                        IntegerToString((long)r.fillTime) + "\t" +
                        IntegerToString((long)r.closeTime) + "\t" +
                        DoubleToString(r.planEntry, 10) + "\t" +
                        DoubleToString(r.entryActual, 10) + "\t" +
                        DoubleToString(r.lots, 8) + "\t" +
                        DoubleToString(r.closePrice, 10) + "\t" +
                        DoubleToString(r.profit, 8) + "\t" +
                        DoubleToString(r.riskMoney, 8) + "\t" +
                        DoubleToString(r.resultR, 8) + "\t" +
                        IntegerToString((int)r.exitReason) + "\t" +
                        IntegerToString(r.barsHeld) + "\t" +
                        (r.paper ? "1" : "0") + "\n");
         if(written == 0)
            return(false);
        }
      return(true);
     }
   bool LoadState(const int file_h)
     {
      if(file_h == INVALID_HANDLE)
         return(false);
      ArrayResize(m_paperTrades, 0);
      while(!FileIsEnding(file_h))
        {
         string line = FileReadString(file_h);
         if(StringFind(line, "lg.rec=") != 0)
            continue;
         string parts[];
         if(StringSplit(StringSubstr(line, 7), '\t', parts) < 16)
            continue;
         SHB_TradeRecord r;
         ZeroMemory(r);
         r.ticket      = (ulong)StringToInteger(parts[0]);
         r.setupId     = (int)StringToInteger(parts[1]);
         r.direction   = (int)StringToInteger(parts[2]);
         r.sentTime    = (datetime)StringToInteger(parts[3]);
         r.fillTime    = (datetime)StringToInteger(parts[4]);
         r.closeTime   = (datetime)StringToInteger(parts[5]);
         r.planEntry   = StringToDouble(parts[6]);
         r.entryActual = StringToDouble(parts[7]);
         r.lots        = StringToDouble(parts[8]);
         r.closePrice  = StringToDouble(parts[9]);
         r.profit      = StringToDouble(parts[10]);
         r.riskMoney   = StringToDouble(parts[11]);
         r.resultR     = StringToDouble(parts[12]);
         r.exitReason  = (ENUM_HB_EXIT_REASON)(int)StringToInteger(parts[13]);
         r.barsHeld    = (int)StringToInteger(parts[14]);
         r.paper       = parts[15] == "1";
         const int n = ArraySize(m_paperTrades);
         ArrayResize(m_paperTrades, n + 1);
         m_paperTrades[n] = r;
        }
      return(true);
     }
  };

#endif // HUBOT_TRADELEDGER_MQH
