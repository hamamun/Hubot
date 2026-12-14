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

      //--- Part 2 table (section 2.10.2), per timeframe ---------------
      p.swingSpreadFloorMult = 5.0;
      p.breakMinSpreadMult   = 3.0;
      p.breakLegFrac         = 0.05;
      p.breakConfirmBars     = 2;
      p.strongTrendThresh    = 0.70;
      p.exhaustionThresh     = 0.60;
      p.rangeMinSwings       = 4;
      p.zoneThicknessPct     = 60;
      p.clusterTolFactor     = 1.0;
      p.zoneMaxWidthLegFrac  = 0.30;
      p.reactionMinTested    = 0.25;
      p.strongReaction       = 0.60;
      p.sweepLookback        = 20;
      if(tf == PERIOD_M5)
        {
         p.pivotLeftMain = 4;    p.pivotRightMain = 3;
         p.pivotLeftMinor = 2;   p.pivotRightMinor = 2;    // MINOR layer is M5 only
         p.swingAmpPctMain = 40; p.swingAmpPctMinor = 20;
         p.minSeparationBars = 5;  p.reactionWindowBars = 12;
         p.recencyHalfLifeBars = 600; p.flipWindowBars = 60;
         p.maxZones = 20;  p.warmupBars = 4000;
         p.impulseAmpPct = 0;  p.impulseSpeedPct = 0;      // impulse-origin is M15/M30 only
         p.tfWeightScore = 0.4;
        }
      else if(tf == PERIOD_M15)
        {
         p.pivotLeftMain = 3;    p.pivotRightMain = 3;
         p.pivotLeftMinor = 0;   p.pivotRightMinor = 0;    // n/a outside M5
         p.swingAmpPctMain = 40; p.swingAmpPctMinor = 40;
         p.minSeparationBars = 4;  p.reactionWindowBars = 10;
         p.recencyHalfLifeBars = 400; p.flipWindowBars = 50;
         p.maxZones = 30;  p.warmupBars = 2500;
         p.impulseAmpPct = 90;  p.impulseSpeedPct = 75;
         p.tfWeightScore = 0.7;
        }
      else // M30
        {
         p.pivotLeftMain = 3;    p.pivotRightMain = 3;
         p.pivotLeftMinor = 0;   p.pivotRightMinor = 0;
         p.swingAmpPctMain = 40; p.swingAmpPctMinor = 40;
         p.minSeparationBars = 3;  p.reactionWindowBars = 8;
         p.recencyHalfLifeBars = 400; p.flipWindowBars = 40;
         p.maxZones = 30;  p.warmupBars = 1500;
         p.impulseAmpPct = 90;  p.impulseSpeedPct = 75;
         p.tfWeightScore = 1.0;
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
         //--- Part 2 line (2.10.2) so map parameters are visible too
         m_log.Info("MAP " + names[i]
                    + " pivotL/R=" + IntegerToString(p.pivotLeftMain) + "/" + IntegerToString(p.pivotRightMain)
                    + " minorL/R=" + IntegerToString(p.pivotLeftMinor) + "/" + IntegerToString(p.pivotRightMinor)
                    + " swingAmpPct=" + IntegerToString(p.swingAmpPctMain) + "/" + IntegerToString(p.swingAmpPctMinor)
                    + " floorMult=" + DoubleToString(p.swingSpreadFloorMult, 1)
                    + " break=" + DoubleToString(p.breakMinSpreadMult, 1) + "/" + DoubleToString(p.breakLegFrac, 2)
                    + " confirmBars=" + IntegerToString(p.breakConfirmBars)
                    + " strong=" + DoubleToString(p.strongTrendThresh, 2)
                    + " exh=" + DoubleToString(p.exhaustionThresh, 2)
                    + " rangeMin=" + IntegerToString(p.rangeMinSwings)
                    + " thickPct=" + IntegerToString(p.zoneThicknessPct)
                    + " cluster=" + DoubleToString(p.clusterTolFactor, 1)
                    + " maxW=" + DoubleToString(p.zoneMaxWidthLegFrac, 2)
                    + " sep=" + IntegerToString(p.minSeparationBars)
                    + " reactWin=" + IntegerToString(p.reactionWindowBars)
                    + " reactMin/strong=" + DoubleToString(p.reactionMinTested, 2) + "/" + DoubleToString(p.strongReaction, 2)
                    + " halfLife=" + IntegerToString(p.recencyHalfLifeBars)
                    + " flip=" + IntegerToString(p.flipWindowBars)
                    + " maxZones=" + IntegerToString(p.maxZones)
                    + " warmup=" + IntegerToString(p.warmupBars)
                    + " impulsePct=" + (p.impulseAmpPct > 0 ? IntegerToString(p.impulseAmpPct) + "/" + IntegerToString(p.impulseSpeedPct) : string("n/a"))
                    + " tfW=" + DoubleToString(p.tfWeightScore, 1)
                    + " sweep=" + IntegerToString(p.sweepLookback));
        }
     }
  };

#endif // HUBOT_PARAMLIBRARY_MQH
