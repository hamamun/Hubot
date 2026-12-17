//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Forecast/LotSizer.mqh                          |
//| HuBot - Part 6 (6.8): risk-based lot size (D68) - tier scale x    |
//| caution multiplier x cold-start reduction, below the built-in cap, |
//| rounded down to the volume step, min-lot rule, never partial.     |
//| Exposure, margin and the other hard locks belong to Part 7.       |
//+------------------------------------------------------------------+
#ifndef HUBOT_FORECAST_LOTSIZER_MQH
#define HUBOT_FORECAST_LOTSIZER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>

//+------------------------------------------------------------------+
//| CHB_LotSizer                                                      |
//+------------------------------------------------------------------+
class CHB_LotSizer
  {
private:
   CHB_DataManager        *m_data;
   CHB_InstrumentProfile  *m_prof;
   CHB_ParamLibrary       *m_lib;
   CHB_Logger             *m_log;
   SHB_Params              m_p;

public:
   CHB_LotSizer()
     {
      m_data = NULL; m_prof = NULL; m_lib = NULL; m_log = NULL;
     }
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Logger *log)
     {
      m_data = data; m_prof = prof; m_lib = lib; m_log = log;
      if(m_prof == NULL || m_lib == NULL)
         return(false);
      m_p = m_lib.Get(m_prof.Class(), PERIOD_M5);
      return(true);
     }

   //--- tier scale (6.8): B 1.0, A 1.4, A+ 2.0 -----------------------
   double TierScale(const ENUM_HB_TIER tier) const
     {
      if(tier == HB_TIER_A)      return(m_p.tierScaleA);
      if(tier == HB_TIER_APLUS)  return(m_p.tierScaleAPlus);
      if(tier == HB_TIER_B)      return(m_p.tierScaleB);
      return(1.0);                            // NONE: baseline
     }

   //+---------------------------------------------------------------+
   //| 6.8: size the whole position by risk                          |
   //+---------------------------------------------------------------+
   bool Size(const SHB_Setup &setup, const double entry, const double sl,
             const bool coldStart, double &riskPct, double &riskMoney,
             double &lots, ENUM_HB_FORECAST_REASON &why)
     {
      why = HB_FR_OK;
      lots = 0.0;
      //--- 1) risk percent: tier x caution x cold start, capped
      const double coldMult = coldStart ? m_p.coldStartRiskMult : 1.0;
      riskPct = HB_RISK_PER_TRADE_PCT * TierScale(setup.tier)
                * setup.riskMult * coldMult;
      riskPct = MathMin(riskPct, HB_RISK_MAX_PCT);
      //--- 2) money at risk
      const double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      riskMoney = equity * riskPct / 100.0;
      if(riskMoney <= 0.0 || entry <= 0.0 || sl <= 0.0)
        {
         why = HB_FR_INVALID_PLAN;
         return(false);
        }
      //--- 3) loss for one full lot at the stop (OrderCalcProfit, 6.8)
      const ENUM_ORDER_TYPE ot = (setup.direction > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
      double profit = 0.0;
      double lossPerLot = 0.0;
      if(OrderCalcProfit(ot, m_prof.Symbol(), 1.0, entry, sl, profit))
         lossPerLot = MathAbs(profit);
      if(lossPerLot <= 0.0)
        {
         //--- fallback: S / tickSize x tickValue (per lot, per tick)
         const double S = MathAbs(entry - sl);
         const double tick = m_prof.TickSize();
         if(tick > 0.0 && m_prof.TickValue() > 0.0)
            lossPerLot = S / tick * m_prof.TickValue();   // per lot, per tick
        }
      if(lossPerLot <= 0.0)
        {
         why = HB_FR_INVALID_PLAN;
         return(false);
        }
      //--- 4) lots, rounded down to the step, clamped to the maximum
      lots = riskMoney / lossPerLot;
      const double step = m_prof.StepLot();
      if(step > 0.0)
         lots = MathFloor(lots / step) * step;
      lots = MathMin(lots, m_prof.MaxLot());
      lots = NormalizeDouble(lots, 8);
      //--- 5) min-lot rule (6.8)
      const double minLot = m_prof.MinLot();
      if(lots < minLot)
        {
         if(minLot * lossPerLot <= HB_MAX_MINLOT_RISK_MULT * riskMoney)
            lots = minLot;                    // affordable min lot
         else
           {
            why = HB_FR_LOT_MIN_RISK;         // min lot risks too much
            lots = 0.0;
            return(false);
           }
        }
      //--- 6) no partial close: one lot figure for the whole position
      return(true);
     }
  };

#endif // HUBOT_FORECAST_LOTSIZER_MQH
