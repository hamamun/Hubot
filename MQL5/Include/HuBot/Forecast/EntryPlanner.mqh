//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Forecast/EntryPlanner.mqh                      |
//| HuBot - Part 6 (6.5): entry style - no chasing (D66). Market if   |
//| price is still close to the broken level, otherwise a limit at    |
//| the retest; CHASING when neither exists.                          |
//+------------------------------------------------------------------+
#ifndef HUBOT_FORECAST_ENTRYPLANNER_MQH
#define HUBOT_FORECAST_ENTRYPLANNER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Calibrator.mqh>

//+------------------------------------------------------------------+
//| CHB_EntryPlanner                                                  |
//+------------------------------------------------------------------+
class CHB_EntryPlanner
  {
private:
   CHB_DataManager        *m_data;
   CHB_InstrumentProfile  *m_prof;
   CHB_ParamLibrary       *m_lib;
   CHB_Calibrator         *m_cal;
   CHB_Logger             *m_log;
   SHB_Params              m_p;
   double                  m_ask, m_bid;

   void RefreshPrices()
     {
      m_ask = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_ASK);
      m_bid = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_BID);
     }

public:
   CHB_EntryPlanner()
     {
      m_data = NULL; m_prof = NULL; m_lib = NULL; m_cal = NULL; m_log = NULL;
      m_ask = 0.0; m_bid = 0.0;
     }
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log)
     {
      m_data = data; m_prof = prof; m_lib = lib; m_cal = cal; m_log = log;
      if(m_prof == NULL || m_lib == NULL || m_cal == NULL)
         return(false);
      m_p = m_lib.Get(m_prof.Class(), PERIOD_M5);
      return(true);
     }

   //--- current ask/bid (refreshed once per Build) --------------------
   void BeginSession()              { RefreshPrices(); }
   double Ask()               const { return(m_ask); }
   double Bid()               const { return(m_bid); }
   double Spread()            const { return(MathAbs(m_ask - m_bid)); }

   //--- market entry (6.5): ask for a buy, bid for a sell ------------
   double MarketEntry(const int dir) const
     {
      return(dir > 0 ? m_ask : m_bid);
     }

   //--- extension (6.5): how far price already ran from the broken level
   double Extension(const SHB_Setup &setup, const double price) const
     {
      const double l15 = MathMax(m_cal.MedLegAmp(1), m_prof.Point());
      return((double)setup.direction * (price - setup.confirmLevel) / l15);
     }

   //--- limit at the retest (6.5): available only while the retest has
   //|  not held; on the correct side of the market and at least the
   //|  stops level away
   bool LimitCandidate(const SHB_Setup &setup, const double spread,
                       double &limitPrice) const
     {
      limitPrice = 0.0;
      if(setup.retestHeld)
         return(false);                        // only the market plan exists
      const double offset = MathMax(spread,
                                    m_p.limitOffsetThickMult * m_cal.ZoneThickRef(0));
      const double tick = m_prof.TickSize();
      const int digits = m_prof.Digits();
      double px;
      if(setup.direction > 0)
         px = setup.confirmLevel + offset;      // buy: between the level and the ask
      else
         px = setup.confirmLevel - offset;      // sell: between the level and the bid
      if(tick > 0.0)
         px = (setup.direction > 0) ? MathFloor(px / tick) * tick
                                    : MathCeil(px / tick) * tick;
      px = NormalizeDouble(px, digits);
      if(px <= 0.0)
         return(false);
      const double stopsDist = (double)m_prof.StopsLevel() * m_prof.Point();
      //--- correct side of the market (buy below bid, sell above ask)
      if(setup.direction > 0)
        {
         if(!(px < m_bid))
            return(false);
         if(m_bid - px < stopsDist)
            return(false);
        }
      else
        {
         if(!(px > m_ask))
            return(false);
         if(px - m_ask < stopsDist)
            return(false);
        }
      limitPrice = px;
      return(true);
     }

   //--- the choice table of 6.5 --------------------------------------
   //|  returns true with outType set, or false with the reject reason
   bool Choose(const bool marketPass, const ENUM_HB_FORECAST_REASON marketWhy,
               const double ext, const bool limitAvail, const bool limitPass,
               const bool retestHeld, ENUM_HB_ENTRY_TYPE &outType,
               ENUM_HB_FORECAST_REASON &why) const
     {
      const bool chaseOk = (ext <= m_p.chaseMaxLegs);
      why = HB_FR_OK;
      if(marketPass)
        {
         if(chaseOk)
           {
            outType = HB_ENTRY_MARKET;        // row 1: limit may or may not exist
            return(true);
           }
         if(!retestHeld && limitAvail && limitPass)
           {
            outType = HB_ENTRY_LIMIT;         // row 2: do not chase
            return(true);
           }
         why = HB_FR_CHASING;                 // row 3
         return(false);
        }
      if(limitAvail && limitPass)
        {
         outType = HB_ENTRY_LIMIT;            // row 4: market fails, limit works
         return(true);
        }
      why = marketWhy;                        // row 5: the market plan's reason
      return(false);
     }
  };

#endif // HUBOT_FORECAST_ENTRYPLANNER_MQH
