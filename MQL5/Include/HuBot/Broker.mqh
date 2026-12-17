//+------------------------------------------------------------------+
//| Broker.mqh  -  Part 7 (7.1)                                       |
//| One interface for the real and the paper broker.                  |
//| The real broker (CHB_OrderExecutor) is behind CHB_IBroker as a    |
//| virtual; the paper broker (CHB_VirtualBroker) fills the same      |
//| interface with bar-touch rules. The engine never knows which one  |
//| it talks to - no if/else in the management code.                  |
//+------------------------------------------------------------------+
#ifndef HUBOT_BROKER_MQH
#define HUBOT_BROKER_MQH

#include "Config.mqh"
#include "Logger.mqh"

//--- human-readable exit reason (logs, reports) ----------------------
string HB_ExitReasonName(const ENUM_HB_EXIT_REASON r)
  {
   switch(r)
     {
      case HB_XR_TP:                 return("TP");
      case HB_XR_SL:                 return("SL");
      case HB_XR_SL_BREAKEVEN:       return("SL_BREAKEVEN");
      case HB_XR_SL_TRAIL:           return("SL_TRAIL");
      case HB_XR_INVALIDATED:        return("INVALIDATED");
      case HB_XR_TIME_STOP:          return("TIME_STOP");
      case HB_XR_MAX_HOLD:           return("MAX_HOLD");
      case HB_XR_CLOSURE:            return("CLOSURE");
      case HB_XR_EMERGENCY:          return("EMERGENCY");
      case HB_XR_MANUAL:             return("MANUAL");
      case HB_XR_CANCEL_EXPIRED:     return("CANCEL_EXPIRED");
      case HB_XR_CANCEL_INVALIDATED: return("CANCEL_INVALIDATED");
      case HB_XR_CANCEL_TARGET_FIRST:return("CANCEL_TARGET_FIRST");
      case HB_XR_CANCEL_CLOSURE:     return("CANCEL_CLOSURE");
      case HB_XR_UNKNOWN:            return("UNKNOWN");
     }
   return("UNKNOWN");
  }

//+------------------------------------------------------------------+
//| CHB_IBroker - the one interface every caller uses                 |
//| (7.1.2, the six exact methods). Equity() is a seventh: the        |
//| hard locks evaluate equity, and in paper mode the account equity  |
//| alone is not the right number (7.1.3).                            |
//+------------------------------------------------------------------+
class CHB_IBroker
  {
public:
   virtual bool   Buy(const string comment, const double lots, const double price,
                      const double sl, const double tp,
                      const double deviationPoints) = 0;
   virtual bool   Sell(const string comment, const double lots, const double price,
                       const double sl, const double tp,
                       const double deviationPoints) = 0;
   virtual bool   Modify(const ulong ticket, const double sl, const double tp) = 0;
   virtual bool   Cancel(const ulong ticket) = 0;
   virtual int    Trades(SHB_TradeState &out[]) = 0;
   virtual double Equity() = 0;
   //--- seventh method (7.3.1): EMERGENCY closes every position and
   //--- pending order; only OrderExecutor / VirtualBroker implement it
   virtual int    CloseAll(const string comment, const double deviationPoints) = 0;
   //--- eighth method: one closed M5 bar for the broker to advance its
   //--- state (the paper broker fills and exits on bar closes; the real
   //--- broker's state comes from the terminal and does nothing here)
   virtual void   OnNewBar() = 0;
  };

#endif // HUBOT_BROKER_MQH
