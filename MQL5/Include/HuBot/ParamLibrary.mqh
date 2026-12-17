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

      //--- Part 3 table and globals (section 3.8.2) ------------------
      p.dojiBodyRatio       = 0.10;
      p.minStoryStrength    = 0.35;
      p.priorMoveMinLegs    = 0.5;
      p.maxBarGapPeriods    = 3;
      p.localMedianWindow   = 20;
      p.minSweepPenMult     = 2.0;
      p.maxSweepPenLegs     = 1.0;
      p.sweepReturnBars     = 2;
      p.displaceBars        = 2;
      p.displacementLegFrac = 0.5;
      p.locFloor            = 0.15;
      p.locProximityMult    = 1.0;
      p.climaxEffMin        = 0.60;
      p.locWtZone           = 0.55;
      p.locWtPriorMove      = 0.20;
      p.locWtExhaustion     = 0.15;
      p.locWtSweep          = 0.10;
      p.wtRejection         = 0.80;
      p.wtSweep             = 1.00;
      p.wtFading            = 0.60;
      p.wtAbsorption        = 0.70;
      p.wtEngulfing         = 0.80;
      p.wtStar              = 0.90;
      p.wtInsideFakeout     = 0.80;
      p.wtThreeBar          = 0.70;
      p.wtTweezer           = 0.60;
      p.wtClimax            = 0.90;
      p.wtDisplacement      = 0.90;
      p.rejWickLo = 0.55;    p.rejWickHi = 0.85;
      p.rejCloseLo = 0.60;   p.rejCloseHi = 0.95;
      p.rejBodyMax = 0.35;
      p.rejRankLo = 0.50;    p.rejRankHi = 0.95;
      p.rejRangeLo = 0.8;    p.rejRangeHi = 1.5;
      p.indecBodyMax = 0.30; p.indecWickMin = 0.25; p.indecBodyLo = 0.05;
      p.momBodyGate = 0.65;  p.momBodyHi = 0.90;
      p.momCloseGate = 0.80; p.momCloseHi = 1.0;
      p.momRangeGate = 1.0;  p.momRangeHi = 2.0;
      p.sweepWickLo = 0.30;  p.sweepWickHi = 0.70;  p.sweepPenHiMult = 1.5;
      p.fadeSBodyLo = 0.03;  p.fadeSBodyHi = 0.20;
      p.fadeSWickLo = 0.02;  p.fadeSWickHi = 0.10;
      p.fadeSProgLo = 0.03;  p.fadeSProgHi = 0.20;
      p.absTestsLo = 3;      p.absTestsHi = 6;
      p.absWickTestsLo = 2;  p.absWickTestsHi = 4;
      p.absProgressHi = 0.15; p.absWickGate = 0.30;
      p.engPrevBodyMin = 0.30;
      p.engBodyGate = 0.55;  p.engBodyHi = 0.85;
      p.engRatioGate = 1.2;  p.engRatioHi = 2.5;
      p.engCloseLo = 0.70;   p.engCloseHi = 0.95;
      p.engRangeLo = 0.9;    p.engRangeHi = 1.6;
      p.starC2BodyMin = 0.55; p.starC2Hi = 0.85;
      p.starC1BodyMax = 0.30; p.starC1Lo = 0.05;
      p.starC0BodyMin = 0.50;
      p.starCloseLo = 0.65;  p.starCloseHi = 0.95;
      p.fakeWickLo = 0.40;   p.fakeWickHi = 0.80;
      p.fakeCloseLo = 0.50;  p.fakeCloseHi = 0.90;
      p.fakePenLoMult = 0.2; p.fakePenHiMult = 1.2;
      p.tbBodyLo = 0.40;     p.tbBodyHi = 0.80;
      p.tbCloseLo = 0.65;    p.tbCloseHi = 0.95;
      p.tbFullGain = 1.0;    p.tbHalfGain = 0.5;
      p.twTolThickMult = 0.25; p.twTolSpreadMult = 1.5;
      p.twBodyLo = 0.40;     p.twBodyHi = 0.80;
      p.twCloseLo = 0.60;    p.twCloseHi = 0.95;
      p.climaxWickGate = 0.40; p.climaxCloseGate = 0.50;
      p.climaxRangeLo = 1.8; p.climaxRangeHi = 4.0;
      p.climaxWickLo = 0.30; p.climaxWickHi = 0.70;
      p.climaxCloseLo = 0.30; p.climaxCloseHi = 0.80;
      p.dispNetHi = 1.5;
      p.dispRangeLo = 1.0;   p.dispRangeHi = 2.0;
      p.dispBodyLo = 0.65;   p.dispBodyHi = 0.90;
      p.dispPriorBars = 3;
      if(tf == PERIOD_M5)
        {
         p.priorMoveBars = 12;       p.followWindowBars = 4;
         p.evidenceLookbackBars = 6; p.fadingLookbackBars = 5;
         p.absorptionLookback = 8;   p.candleBufferBars = 300;
        }
      else if(tf == PERIOD_M15)
        {
         p.priorMoveBars = 10;       p.followWindowBars = 3;
         p.evidenceLookbackBars = 5; p.fadingLookbackBars = 5;
         p.absorptionLookback = 8;   p.candleBufferBars = 300;
        }
      else // M30
        {
         p.priorMoveBars = 8;        p.followWindowBars = 3;
         p.evidenceLookbackBars = 4; p.fadingLookbackBars = 5;
         p.absorptionLookback = 6;   p.candleBufferBars = 300;
        }
     }

   //--- class modifiers (G.1 class table) ----------------------------
   void Modify(const ENUM_HB_INSTRUMENT_CLASS cls, SHB_Params &p) const
     {
      //--- Part 4 (4.13) reversal engine baselines
      p.approachDistanceLegs  = 0.6;
      p.watchMaxBars          = 144;
      p.maxSetupsPerDirection = 3;
      p.candidateMinRaw       = 0.45;
      p.candidateThreshold    = 45.0;
      p.confirmThreshold      = 65.0;
      p.tierACutoff           = 75.0;
      p.tierAPlusCutoff       = 85.0;
      p.blendPA               = 0.70;
      p.blendIND              = 0.30;
      p.wtC1 = 18.0;  p.wtC2 = 12.0;  p.wtC3 = 15.0;  p.wtC4 = 20.0;
      p.wtC5 = 12.0;  p.wtC6 = 8.0;   p.wtC7 = 15.0;
      p.alignSupports         = 1.0;
      p.alignNeutral          = 0.55;
      p.alignAgainst          = 0.20;
      p.alignAgainstStrong    = 0.0;
      p.evidM15               = 0.45;
      p.evidM5                = 0.35;
      p.evidM30               = 0.20;
      p.structMinor           = 0.5;
      p.structM5Main          = 0.8;
      p.structM15Main         = 1.0;
      p.confirmWindowBars     = 36;
      p.confirmedHoldBars     = 12;
      p.reactionMinLegs       = 0.5;
      p.reactionBars          = 12;
      p.reactionFastBars      = 6;
      p.retestWindowBars      = 24;
      p.retestProximityMult   = 1.0;
      p.failureCooldownBars   = 24;
      p.spikeCooldownBars     = 3;
      p.newsWindowMinutes     = 15;
      p.conflictMargin        = 10;
      p.repeatFailureWindowBars = 144;
      p.repeatFailureBlockBars  = 36;
      p.maxThresholdAdd       = 20;
      p.indicatorWaitMaxBars  = 6;
      p.brWeightImpulse       = 0.55;
      p.brWeightWeakened      = 0.25;
      p.brWeightUsedUp        = 0.20;
      p.usedUpWindowBars      = 24;
      p.clutterRangeLegs      = 1.0;
      p.fibLow                = 0.382;
      p.fibHigh               = 0.618;
      p.fibLapse              = 0.786;
      p.shadowWindowBars      = 48;
      p.shadowWinR            = 1.5;
      p.shadowLossR           = 1.0;
      //--- Part 5 (5.13) indicator layer baselines
      p.rsiDivMin             = 3;
      p.rsiOversold            = 30;
      p.rsiOverbought          = 70;
      p.atrRankDead           = 0.15;
      p.atrRankHigh           = 0.85;
      p.atrRankCaution        = 0.97;
      p.atrPeakFalling        = 0.90;
      p.atrPeakRising         = 0.97;
      p.emaPullbackMaxLegs    = 1.0;
      p.ema200MaxLegs         = 0.5;
      p.emaSlopeRank          = 0.75;
      p.zStretchLo            = 1.0;
      p.zStretchHi            = 3.0;
      p.zChase                = 2.5;
      p.zMixM15               = 0.6;
      p.regimeTrendLo         = 0.3;
      p.regimeTrendHi         = 0.9;
      p.regimeRangeLo         = 0.2;
      p.regimeRangeHi         = 0.6;
      p.regimeLowRank         = 0.2;
      p.regimeCautionRank     = 0.9;
      p.relVolSpikeLo         = 1.3;
      p.relVolSpikeHi         = 3.0;
      p.relVolDryLo           = 0.5;
      p.relVolDryHi           = 0.9;
      p.relVolFollowLo        = 1.0;
      p.relVolFollowHi        = 2.0;
      p.relVolPressLo         = 1.5;
      p.relVolPressHi         = 3.0;
      p.relVolWSpike          = 0.40;
      p.relVolWDry            = 0.25;
      p.relVolWFollow         = 0.35;
      p.relVolWPressure       = -0.40;
      p.sqReentryLo           = 0.10;
      p.sqReentryOk           = 0.20;
      p.sqBandWalkMin         = 3;
      p.sqBandWindow          = 5;
      p.sqSqueezeLook         = 10;
      p.sqSqueezeNeed         = 6;
      p.sqSqueezeEnd          = 5;
      p.sqWReentry            = 0.6;
      p.sqWReleaseWith        = 0.3;
      p.sqWReleaseAgainst     = -0.4;
      p.sqWBandWalk           = -0.4;
      p.indWVolatility        = 5;
      p.indWEMA               = 20;
      p.indWZScore            = 20;
      p.indWRSIDiv            = 20;
      p.indWRegime            = 15;
      p.indWRelVolume         = 10;
      p.indWSqueeze           = 10;
      p.indSupportLevel       = 0.3;
      p.indOpposeLevel        = -0.3;
      p.maxIndThresholdAdd    = 10;
      p.indMinRiskMult        = 0.60;
      p.indDisagreeAdd        = 5;
      p.indRegimeAdd          = 5;
      p.indRegimeRisk         = 0.75;
      p.indVolCautionAdd      = 3;
      p.indVolCautionRisk     = 0.75;
      //--- PART 6 (6.12): forecast baselines (class-independent) ------
      p.fib382                 = 0.382;
      p.fib50                  = 0.5;
      p.fib618                 = 0.618;
      p.rrMin                  = 1.2;
      p.evMin                  = 0.10;
      p.spreadMaxFracOfStop    = 0.12;
      p.spreadPctLimit         = 90.0;
      p.stopMaxPct             = 90.0;
      p.approachGapSpreadMult  = 1.5;
      p.approachGapThickMult   = 0.25;
      p.swingMinAmpLegs        = 1.0;
      p.swingHardLegs          = 2.0;
      p.chaseMaxLegs           = 0.25;
      p.limitExpiryBars        = 12;
      p.limitOffsetThickMult   = 0.25;
      p.analogWindowBars       = 144;
      p.analogMaxSamples       = 2000;
      p.favGrid[0] = 0.20; p.favGrid[1] = 0.35; p.favGrid[2] = 0.50; p.favGrid[3] = 0.75;
      p.favGrid[4] = 1.00; p.favGrid[5] = 1.50; p.favGrid[6] = 2.00; p.favGrid[7] = 3.00;
      p.advGrid[0] = 0.10; p.advGrid[1] = 0.20; p.advGrid[2] = 0.35; p.advGrid[3] = 0.50;
      p.advGrid[4] = 0.75; p.advGrid[5] = 1.00; p.advGrid[6] = 1.50;
      p.analogMinN             = 30;
      p.analogPriorWeight      = 20.0;
      p.priorEdge              = 0.05;
      p.targetReachShare       = 0.65;
      p.priorMfeCapLegs        = 1.0;
      p.coldStartAdd           = 10;
      p.coldStartRiskMult      = 0.5;
      p.durationQuantile       = 0.75;
      p.durationFallbackFactor = 1.5;
      p.minDurationBars        = 6;
      p.tierScaleB             = 1.0;
      p.tierScaleA             = 1.4;
      p.tierScaleAPlus         = 2.0;
      //--- PART 7 (7.10): execution, risk and management -------------
      p.maxRetries              = 3;
      p.execWaitBaseMs          = 250;      // waits 250, 500, 1000 ms
      p.deviationFracOfStop     = 0.10;
      p.deviationMinSpreadMult  = 3.0;
      p.execCooldownBars        = 3;
      p.beMinLegs               = 0.30;
      p.beOffsetThickMult       = 0.10;
      p.trailMinStepLegs        = 0.10;
      p.maxHoldBars             = 144;
      p.longClosureHours        = 12;
      p.noEntryBeforeClosureMin = 90;
      p.flatBeforeClosureMin    = 10;
      p.lossThresholdR          = 0.25;
      p.maxAccountThresholdAdd  = 12;
      p.probationHours          = 6;
      p.haltCheckSec            = 10;
      p.lockDailyPct            = 3.0;
      p.lockDrawdownPct         = 10.0;
      p.lockOpenRiskPct         = 1.5;
      p.lockMarginMaxFreePct    = 50.0;
      p.ladderDailyLossPct      = 1.5;
      p.ladderDailyMult         = 0.50;
      p.ladderDd1Pct            = 4.0;
      p.ladderDd1Mult           = 0.75;
      p.ladderDd1Add            = 3;
      p.ladderDd2Pct            = 7.0;
      p.ladderDd2Mult           = 0.50;
      p.ladderDd2Add            = 8;
      p.ladderStreakMult        = 0.75;
      p.ladderStreakAdd         = 5;
      p.ladderProbationMult     = 0.50;
      p.ladderProbationAdd      = 8;
      p.riskMultFloor           = 0.25;
      //--- PART 8 (8.5): trail profiles, break-even and the stop floors -
      p.chopThreshold           = 0.40;
      p.beTriggerR              = 1.0;
      p.leashActivateA          = 1.0;
      p.leashDepthA             = 0.75;
      p.leashActivateB          = 0.75;
      p.leashDepthB             = 0.50;
      p.stairLockA1             = 2.0;
      p.stairKeepA1             = 1.0;
      p.stairLockA2             = 3.0;
      p.stairKeepA2             = 1.5;
      p.stairLockB1             = 1.5;
      p.stairKeepB1             = 0.5;
      p.stairLockB2             = 2.0;
      p.stairKeepB2             = 1.0;
      p.stairLockB3             = 3.0;
      p.stairKeepB3             = 1.5;
      p.nearTargetShare1        = 0.70;
      p.nearTargetKeep1         = 0.60;
      p.nearTargetShare2        = 0.85;
      p.nearTargetKeep2         = 0.75;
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
         //--- Part 3 line (3.8.2) so candle-reading parameters are visible too
         m_log.Info("CANDLE " + names[i]
                    + " priorMoveBars=" + IntegerToString(p.priorMoveBars)
                    + " followWin=" + IntegerToString(p.followWindowBars)
                    + " evidLookback=" + IntegerToString(p.evidenceLookbackBars)
                    + " fadingLook=" + IntegerToString(p.fadingLookbackBars)
                    + " absorLook=" + IntegerToString(p.absorptionLookback)
                    + " bufBars=" + IntegerToString(p.candleBufferBars)
                    + " doji=" + DoubleToString(p.dojiBodyRatio, 2)
                    + " minStory=" + DoubleToString(p.minStoryStrength, 2)
                    + " priorMinLegs=" + DoubleToString(p.priorMoveMinLegs, 2)
                    + " gapPeriods=" + IntegerToString(p.maxBarGapPeriods)
                    + " locFloor=" + DoubleToString(p.locFloor, 2)
                    + " sweepPen=" + DoubleToString(p.minSweepPenMult, 1)
                    + " sweepRet=" + IntegerToString(p.sweepReturnBars)
                    + " displace=" + IntegerToString(p.displaceBars)
                    + "/" + DoubleToString(p.displacementLegFrac, 2));
        }
     }
  };

#endif // HUBOT_PARAMLIBRARY_MQH
