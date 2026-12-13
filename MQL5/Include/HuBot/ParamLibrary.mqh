//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/ParamLibrary.mqh                                         |
//| HuBot - standard parameter sets: instrument class x timeframe.    |
//| Sources: G.1 (baseline table and class modifiers), E.2.           |
//| Hard rule: only this module and the Calibrator supply thresholds. |
//+------------------------------------------------------------------+
#ifndef HUBOT_PARAMLIBRARY_MQH
#define HUBOT_PARAMLIBRARY_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>

//+------------------------------------------------------------------+
//| CHB_ParamLibrary                                                  |
//+------------------------------------------------------------------+
class CHB_ParamLibrary
  {
private:
   CHB_Logger *m_log;

   //--- baseline per timeframe (G.1 table) ---------------------------
   void Base(const ENUM_TIMEFRAMES tf, SHB_Params &p) const
     {
      p.emaFast        = 20;
      p.emaSlow        = 50;
      p.emaLong        = (tf == PERIOD_M30) ? 200 : 0;
      p.rsiPeriod      = 14;
      p.erPeriod       = 10;
      p.zLookback      = 50;
      p.relVolPeriod   = 20;
      p.bbPeriod       = 20;
      p.bbDev          = 2.0;
      p.kcPeriod       = 20;
      p.kcMult         = 1.5;
      p.atrPeriod      = 14;
      // ranks are fractions 0..1 (section 5.2.1 compares atrRank >= SpikeRank):
      // 0.97 = 97th percentile, 0.995 = 99.5th percentile (G.1 table)
      p.climaxRank     = 0.97;
      p.spikeRank      = 0.995;
      p.relVolWeightMult = 1.0;
      p.regimeWeightMult = 1.0;
      p.zWeightMult      = 1.0;
      p.spikeWaitRank    = 0.995;   // 0.99 for METAL and CRYPTO (5.2.1)
      p.widerSpreadTol   = false;
      p.exoticSpreadTighten = false;
      p.volCautionStrong = false;
      p.gapAware          = false;
      p.weekendClosure    = true;
      p.conservative      = false;
      // rsiDivLookback and calWindow are per timeframe
      if(tf == PERIOD_M5)
        {
         p.rsiDivLookback = 40;
         p.calWindow      = 10000;
        }
      else if(tf == PERIOD_M15)
        {
         p.rsiDivLookback = 40;
         p.calWindow      = 5000;
        }
      else // M30
        {
         p.rsiDivLookback = 30;
         p.calWindow      = 3000;
        }
     }

   //--- class modifiers (G.1 class table) ----------------------------
   void Modify(const ENUM_HB_INSTRUMENT_CLASS cls, SHB_Params &p) const
     {
      switch(cls)
        {
         case HB_CLASS_FOREX_MAJOR:
         case HB_CLASS_FOREX_MINOR:
            // G.1: weekend closure rule (default); RelVolume x0.8 (tick volume is a weak proxy)
            p.relVolWeightMult = 0.8;
            break;
         case HB_CLASS_FOREX_EXOTIC:
            p.widerSpreadTol   = true;
            p.exoticSpreadTighten = true;
            p.relVolWeightMult = 0.8;   // G.1/5.5: FOREX classes RelVolume x0.8
            break;
         case HB_CLASS_METAL:
            p.volCautionStrong = true;     // spikes are common
            p.spikeWaitRank    = 0.99;
            break;
         case HB_CLASS_INDEX:
            p.relVolWeightMult = 1.2;
            p.gapAware         = true;
            break;
         case HB_CLASS_ENERGY:
            p.gapAware         = true;
            break;
         case HB_CLASS_CRYPTO:
            p.regimeWeightMult = 1.1;
            p.zWeightMult      = 1.1;
            p.spikeWaitRank    = 0.99;
            p.weekendClosure   = false;
            break;
         case HB_CLASS_STOCK:
            p.relVolWeightMult = 1.2;
            p.gapAware         = true;
            break;
         case HB_CLASS_OTHER:
            p.conservative     = true;
            break;
         default:
            break;
        }
     }

public:
   void Init(CHB_Logger *log)
     {
      m_log = log;
     }

   //--- the standard set for (class, timeframe) - G.1 ----------------
   SHB_Params Get(const ENUM_HB_INSTRUMENT_CLASS cls, const ENUM_TIMEFRAMES tf) const
     {
      SHB_Params p;
      Base(tf, p);
      Modify(cls, p);
      return(p);
     }

   //--- log the chosen set for all three timeframes (test 4) ---------
   void LogSet(const ENUM_HB_INSTRUMENT_CLASS cls) const
     {
      if(m_log == NULL)
         return;
      ENUM_TIMEFRAMES tfs[3] = {PERIOD_M5, PERIOD_M15, PERIOD_M30};
      string names[3] = {"M5", "M15", "M30"};
      for(int i = 0; i < 3; i++)
        {
         SHB_Params p = Get(cls, tfs[i]);
         m_log.Info("LIBRARY " + HB_ClassName(cls) + " " + names[i]
                    + ": EMA " + IntegerToString(p.emaFast) + "/" + IntegerToString(p.emaSlow)
                    + (p.emaLong > 0 ? "/" + IntegerToString(p.emaLong) : "")
                    + " RSI " + IntegerToString(p.rsiPeriod)
                    + " divLookback " + IntegerToString(p.rsiDivLookback)
                    + " ER " + IntegerToString(p.erPeriod)
                    + " Z " + IntegerToString(p.zLookback)
                    + " RelVol " + IntegerToString(p.relVolPeriod)
                    + " BB " + IntegerToString(p.bbPeriod) + "/" + DoubleToString(p.bbDev, 1)
                    + " KC " + IntegerToString(p.kcPeriod) + "/" + DoubleToString(p.kcMult, 1)
                    + " ATR " + IntegerToString(p.atrPeriod)
                    + " climaxRank " + DoubleToString(p.climaxRank, 3)
                    + " (p" + DoubleToString(p.climaxRank * 100.0, 0) + ")"
                    + " spikeRank " + DoubleToString(p.spikeRank, 3)
                    + " (p" + DoubleToString(p.spikeRank * 100.0, 1) + ")"
                    + " calWindow " + IntegerToString(p.calWindow)
                    + " spikeWait " + DoubleToString(p.spikeWaitRank, 3)
                    + " relVolMult " + DoubleToString(p.relVolWeightMult, 2)
                    + " weekend=" + (p.weekendClosure ? "Y" : "N")
                    + " gapAware=" + (p.gapAware ? "Y" : "N")
                    + (p.conservative ? " CONSERVATIVE" : ""));
        }
     }
  };

#endif // HUBOT_PARAMLIBRARY_MQH
