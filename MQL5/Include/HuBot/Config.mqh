//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Config.mqh                                               |
//| HuBot - compile-time constants, enums and structs. NO inputs.     |
//| Sources: sections C (naming), F.3 (indicator set), G.1 (library), |
//| L (the two inputs live in HuBot.mq5 only), M (persistence).       |
//+------------------------------------------------------------------+
#ifndef HUBOT_CONFIG_MQH
#define HUBOT_CONFIG_MQH

//--- identity -----------------------------------------------------------------
#define HB_VERSION              "0.18"
#define HB_PRODUCT              "HuBot"

//--- folders / files (MQL5/Files/...) ----------------------------------------
#define HB_FILES_DIR            "HuBot\\"
#define HB_LOG_LEVEL        HB_LOG_INFO

//--- log levels (section L: HB_LOG_LEVEL compile-time constant) --------------
enum ENUM_HB_LOG_LEVEL
  {
   HB_LOG_ERROR = 0,
   HB_LOG_WARN  = 1,
   HB_LOG_INFO  = 2,
   HB_LOG_DEBUG = 3
  };

//--- instrument classes (G.1, D4) --------------------------------------------
enum ENUM_HB_INSTRUMENT_CLASS
  {
   HB_CLASS_FOREX_MAJOR = 0,
   HB_CLASS_FOREX_MINOR,
   HB_CLASS_FOREX_EXOTIC,
   HB_CLASS_METAL,
   HB_CLASS_INDEX,
   HB_CLASS_ENERGY,
   HB_CLASS_CRYPTO,
   HB_CLASS_STOCK,
   HB_CLASS_OTHER
  };

//--- sessions (I.2; tracked as a feature, never a filter - D5) ----------------
enum ENUM_HB_SESSION
  {
   HB_SESSION_OFF = 0,
   HB_SESSION_ASIA,
   HB_SESSION_LONDON,
   HB_SESSION_NEWYORK,
   HB_SESSION_OVERLAP
  };

//--- built-in indicator series carried by DataManager ------------------------
//| Declared in Part 1 because the Part 1 confirmation classes need them
//| (only DataManager may call CopyBuffer - section E.2 hard rules).
//| Section 5.9 lists the same enum as a Part 5 addition: it is already present.
enum ENUM_HB_BUF
  {
   HB_BUF_ATR14  = 0,
   HB_BUF_EMA20  = 1,
   HB_BUF_EMA50  = 2,
   HB_BUF_EMA200 = 3,
   HB_BUF_RSI14  = 4,
   HB_BUF_COUNT  = 5
  };

//--- built-in risk values (section L, J baselines finalized in Part 7) -------
#define HB_RISK_PER_TRADE_PCT   0.5    // % of equity per trade at multiplier 1.0
#define HB_RISK_MAX_PCT         1.0    // hard cap for any tier x caution combination
#define HB_MAX_DAILY_LOSS_PCT   3.0    // DAILY lock until the next server day
#define HB_MAX_DRAWDOWN_PCT     10.0   // DRAWDOWN lock - manual reset only
#define HB_EMERGENCY_DRAWDOWN_PCT 15.0 // close all HuBot positions and halt
#define HB_MAX_OPEN_RISK_PCT    1.5    // total open risk across positions
#define HB_MAX_MARGIN_USE_PCT   50.0   // skip order above this share of free margin
#define HB_MAX_MINLOT_RISK_MULT 2.0    // skip if min lot risks more than 2x intended
#define HB_EMERGENCY_DRAWDOWN_PCT 15.0  // Part 7 (7.3.1): close-all + halt file
#define HB_MAGIC_BASE           20260000

//--- general build constants -------------------------------------------------
#define HB_TF_COUNT             3          // M5, M15, M30 (D2)
#define HB_IND_RING             300        // confirmation value ring (Part 5: IndBufferBars 300)
#define HB_MIN_HISTORY_BARS     1000       // J.1 hard minimum per timeframe
#define HB_STATE_SAVE_MIN       5          // M: periodic state save, minutes
#define HB_HEARTBEAT_SECS       60         // instance-lock heartbeat staleness
#define HB_HEARTBEAT_EVERY      10         // heartbeat write interval, seconds
#define HB_HISTORY_RECHECK_SECS 5          // throttled history re-check while waiting
#define HB_CALIB_RETRY_SECS     60         // retry interval for a failed daily recalibration
#define HB_DECISION_CSV         "decisions_"
#define HB_LOG_FILE_PREFIX      "log_"

//--- filename/global-variable-safe version of a symbol name ------------------
//|  broker symbols may contain '.', '#', '-' which are unsafe in file names
string HB_SanitizeName(const string raw)
  {
   string out = "";
   for(int i = 0; i < StringLen(raw); i++)
     {
      ushort c = StringGetCharacter(raw, i);
      bool ok = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
                || (c >= '0' && c <= '9') || c == '_';
      out += ok ? CharToString((uchar)c) : "_";
     }
   return(out);
  }

//--- class-name helper (used by logs and the dashboard later) ----------------
string HB_ClassName(const ENUM_HB_INSTRUMENT_CLASS cls)
  {
   switch(cls)
     {
      case HB_CLASS_FOREX_MAJOR: return("FOREX_MAJOR");
      case HB_CLASS_FOREX_MINOR: return("FOREX_MINOR");
      case HB_CLASS_FOREX_EXOTIC:return("FOREX_EXOTIC");
      case HB_CLASS_METAL:       return("METAL");
      case HB_CLASS_INDEX:       return("INDEX");
      case HB_CLASS_ENERGY:      return("ENERGY");
      case HB_CLASS_CRYPTO:      return("CRYPTO");
      case HB_CLASS_STOCK:       return("STOCK");
      default:                   return("OTHER");
     }
  }

//+------------------------------------------------------------------+
//| Standard parameter set for (instrument class, timeframe) - G.1.   |
//| Part 1 fills the baseline table; later Parts add their own fields |
//| to this same struct (their ParamLibrary "additions").            |
//+------------------------------------------------------------------+
struct SHB_Params
  {
   //--- baseline table (G.1), per timeframe
   int               emaFast;            // 20
   int               emaSlow;            // 50
   int               emaLong;            // 200 on M30, else 0
   int               rsiPeriod;          // 14
   int               rsiDivLookback;     // 40 (M5/M15), 30 (M30)
   int               erPeriod;           // 10
   int               zLookback;          // 50
   int               relVolPeriod;       // 20
   int               bbPeriod;           // 20
   double            bbDev;              // 2.0
   int               kcPeriod;           // 20
   double            kcMult;             // 1.5
   int               atrPeriod;          // 14
   double            climaxRank;         // 0.97 = 97th percentile of the symbol's own ranges
   double            spikeRank;          // 0.995 = 99.5th percentile
   int               calWindow;          // 10000 / 5000 / 3000 closed bars
   //--- class modifiers (G.1 table, used from Part 5 onward)
   double            relVolWeightMult;   // 0.8 forex, 1.2 index/stock, else 1.0
   double            regimeWeightMult;   // 1.1 crypto, else 1.0
   double            zWeightMult;        // 1.1 crypto, else 1.0
   double            spikeWaitRank;      // 0.995 default; 0.99 METAL/CRYPTO
   bool              widerSpreadTol;     // FOREX_EXOTIC: tolerate wider spread percentiles
   bool              exoticSpreadTighten;// FOREX_EXOTIC: reduce trading above own 80th spread pct
   bool              volCautionStrong;   // METAL: stronger volatility caution
   bool              gapAware;           // INDEX / STOCK / ENERGY
   bool              weekendClosure;     // false for CRYPTO
   bool              conservative;       // OTHER: higher confidence required + warning
   //--- Part 2 table (section 2.10.2), per timeframe ------------------
   int               pivotLeftMain;      // 4 on M5, 3 on M15/M30
   int               pivotRightMain;     // 3
   int               pivotLeftMinor;     // 2 (M5 only)
   int               pivotRightMinor;    // 2
   int               swingAmpPctMain;    // 40
   int               swingAmpPctMinor;   // 20 (M5 only)
   double            swingSpreadFloorMult; // 5 x median spread
   double            breakMinSpreadMult; // 3
   double            breakLegFrac;       // 0.05
   int               breakConfirmBars;   // 2
   double            strongTrendThresh;  // 0.70
   double            exhaustionThresh;   // 0.60
   int               rangeMinSwings;     // 4
   int               zoneThicknessPct;   // 60
   double            clusterTolFactor;   // 1.0
   double            zoneMaxWidthLegFrac;// 0.30
   int               minSeparationBars;  // 5 / 4 / 3
   int               reactionWindowBars; // 12 / 10 / 8
   double            reactionMinTested;  // 0.25
   double            strongReaction;     // 0.60
   int               recencyHalfLifeBars;// 600 / 400 / 400
   int               flipWindowBars;     // 60 / 50 / 40
   int               maxZones;           // 20 / 30 / 30
   int               warmupBars;         // 4000 / 2500 / 1500
   int               impulseAmpPct;      // 90 (M15/M30; n/a on M5)
   int               impulseSpeedPct;    // 75
   double            tfWeightScore;      // 0.4 / 0.7 / 1.0
   int               sweepLookback;      // 20
   //--- Part 3 table (section 3.8.2), per timeframe ------------------
   int               priorMoveBars;       // 12 / 10 / 8
   int               followWindowBars;    // 4 / 3 / 3
   int               evidenceLookbackBars;// 6 / 5 / 4
   int               fadingLookbackBars;  // 5 / 5 / 5
   int               absorptionLookback;  // 8 / 8 / 6
   int               candleBufferBars;    // 300 / 300 / 300
   //--- Part 3 globals (3.8.2: same on every timeframe) -------------
   double            dojiBodyRatio;       // 0.10
   double            minStoryStrength;    // 0.35
   double            priorMoveMinLegs;    // 0.5
   int               maxBarGapPeriods;    // 3
   int               localMedianWindow;   // 20
   double            minSweepPenMult;     // 2.0 x median spread
   double            maxSweepPenLegs;     // 1.0 x median leg
   int               sweepReturnBars;     // 2
   int               displaceBars;        // 2
   double            displacementLegFrac; // 0.5 (gate and norm low bound)
   double            locFloor;            // 0.15
   double            locProximityMult;    // 1.0 x ZoneThicknessRef
   double            climaxEffMin;        // 0.60 leg efficiency for CLIMAX
   //--- Part 3 location weights (3.5.2) -----------------------------
   double            locWtZone;           // 0.55
   double            locWtPriorMove;      // 0.20
   double            locWtExhaustion;     // 0.15
   double            locWtSweep;          // 0.10
   //--- Part 3 type weights (3.5.1) ---------------------------------
   double            wtRejection;         // 0.80
   double            wtSweep;             // 1.00
   double            wtFading;            // 0.60
   double            wtAbsorption;        // 0.70
   double            wtEngulfing;         // 0.80
   double            wtStar;              // 0.90
   double            wtInsideFakeout;     // 0.80
   double            wtThreeBar;          // 0.70
   double            wtTweezer;           // 0.60
   double            wtClimax;            // 0.90
   double            wtDisplacement;      // 0.90
   //--- 3.3 single-candle bounds (gates reuse the norm low bound) ---
   double            rejWickLo;           // 0.55 (gate + norm)
   double            rejWickHi;           // 0.85
   double            rejCloseLo;          // 0.60 (gate + norm)
   double            rejCloseHi;          // 0.95
   double            rejBodyMax;          // 0.35
   double            rejRankLo;           // 0.50 (gate + norm)
   double            rejRankHi;           // 0.95
   double            rejRangeLo;          // 0.8
   double            rejRangeHi;          // 1.5
   double            indecBodyMax;        // 0.30 (gate + norm high)
   double            indecWickMin;        // 0.25
   double            indecBodyLo;         // 0.05
   double            momBodyGate;         // 0.65 (gate + norm low)
   double            momBodyHi;           // 0.90
   double            momCloseGate;        // 0.80 (gate + norm low)
   double            momCloseHi;          // 1.0
   double            momRangeGate;        // 1.0 (gate + norm low)
   double            momRangeHi;          // 2.0
   //--- 3.4.2 story bounds ------------------------------------------
   double            sweepWickLo;         // 0.30
   double            sweepWickHi;         // 0.70
   double            sweepPenHiMult;      // 1.5 x ZoneThicknessRef
   double            fadeSBodyLo;         // 0.03
   double            fadeSBodyHi;         // 0.20
   double            fadeSWickLo;         // 0.02
   double            fadeSWickHi;         // 0.10
   double            fadeSProgLo;         // 0.03
   double            fadeSProgHi;         // 0.20
   double            absTestsLo;          // 3
   double            absTestsHi;          // 6
   double            absWickTestsLo;      // 2
   double            absWickTestsHi;      // 4
   double            absProgressHi;       // 0.15
   double            absWickGate;         // 0.30
   double            engPrevBodyMin;      // 0.30
   double            engBodyGate;         // 0.55 (gate + norm low)
   double            engBodyHi;           // 0.85
   double            engRatioGate;        // 1.2 (gate + norm low)
   double            engRatioHi;          // 2.5
   double            engCloseLo;          // 0.70
   double            engCloseHi;          // 0.95
   double            engRangeLo;          // 0.9
   double            engRangeHi;          // 1.6
   double            starC2BodyMin;       // 0.55 (gate + norm low)
   double            starC2Hi;            // 0.85
   double            starC1BodyMax;       // 0.30 (gate + norm high)
   double            starC1Lo;            // 0.05
   double            starC0BodyMin;       // 0.50
   double            starCloseLo;         // 0.65
   double            starCloseHi;         // 0.95
   double            fakeWickLo;          // 0.40
   double            fakeWickHi;          // 0.80
   double            fakeCloseLo;         // 0.50
   double            fakeCloseHi;         // 0.90
   double            fakePenLoMult;       // 0.2 x ZoneThicknessRef
   double            fakePenHiMult;       // 1.2 x ZoneThicknessRef
   double            tbBodyLo;            // 0.40
   double            tbBodyHi;            // 0.80
   double            tbCloseLo;           // 0.65
   double            tbCloseHi;           // 0.95
   double            tbFullGain;          // 1.0 (C0 close beyond C2 high)
   double            tbHalfGain;          // 0.5
   double            twTolThickMult;      // 0.25 x ZoneThicknessRef
   double            twTolSpreadMult;     // 1.5 x median spread
   double            twBodyLo;            // 0.40
   double            twBodyHi;            // 0.80
   double            twCloseLo;           // 0.60
   double            twCloseHi;           // 0.95
   double            climaxWickGate;      // 0.40
   double            climaxCloseGate;     // 0.50
   double            climaxRangeLo;       // 1.8
   double            climaxRangeHi;       // 4.0
   double            climaxWickLo;        // 0.30
   double            climaxWickHi;        // 0.70
   double            climaxCloseLo;       // 0.30
   double            climaxCloseHi;       // 0.80
   double            dispNetHi;           // 1.5 (low = displacementLegFrac)
   double            dispRangeLo;         // 1.0
   double            dispRangeHi;         // 2.0
   double            dispBodyLo;          // 0.65
   double            dispBodyHi;          // 0.90
   int               dispPriorBars;       // 3
   //--- Part 4 (4.13): reversal engine, all J-tagged unless noted
   double            approachDistanceLegs; // 0.6 x median M15 leg (J)
   int               watchMaxBars;        // 144 M5 bars (J)
   int               maxSetupsPerDirection; // 3 (J)
   double            candidateMinRaw;     // 0.45 (J)
   double            candidateThreshold;  // 45 (J)
   double            confirmThreshold;    // 65 (J)
   double            tierACutoff;         // 75 (J)
   double            tierAPlusCutoff;     // 85 (J)
   double            blendPA;             // 0.70 (J)
   double            blendIND;            // 0.30 (J)
   double            wtC1;                // 18 location (J)
   double            wtC2;                // 12 something to reverse (J)
   double            wtC3;                // 15 candle evidence (J)
   double            wtC4;                // 20 structure break (J)
   double            wtC5;                // 12 follow-through/speed (J)
   double            wtC6;                //  8 retest (J)
   double            wtC7;                // 15 HTF alignment (J)
   double            alignSupports;       // 1.00 (J)
   double            alignNeutral;        // 0.55 (J)
   double            alignAgainst;        // 0.20 (J)
   double            alignAgainstStrong;  // 0.00 (J)
   double            evidM15;             // 0.45 (J)
   double            evidM5;              // 0.35 (J)
   double            evidM30;             // 0.20 (J)
   double            structMinor;         // 0.5 M5 minor (J)
   double            structM5Main;        // 0.8 (J)
   double            structM15Main;       // 1.0 (J)
   int               confirmWindowBars;   // 36 M5 (J)
   int               confirmedHoldBars;   // 12 M5 (J)
   double            reactionMinLegs;     // 0.5 (J)
   int               reactionBars;        // 12 M5 (J)
   int               reactionFastBars;    // 6 M5 (J)
   int               retestWindowBars;    // 24 M5 (J)
   double            retestProximityMult; // 1.0 x ZoneThicknessRef(M5) (T)
   int               failureCooldownBars; // 24 M5 (J)
   int               spikeCooldownBars;   // 3 M5 (J)
   int               newsWindowMinutes;   // 15, live only (J)
   int               conflictMargin;      // 10 confidence points (J)
   int               repeatFailureWindowBars; // 144 M5 (J)
   int               repeatFailureBlockBars;  // 36 M5 (J)
   int               maxThresholdAdd;     // 20 (J)
   int               indicatorWaitMaxBars;    // 6 M5 (J)
   double            brWeightImpulse;     // 0.55 break risk (J)
   double            brWeightWeakened;    // 0.25 (J)
   double            brWeightUsedUp;      // 0.20 (J)
   int               usedUpWindowBars;    // 24 M15 (J)
   double            clutterRangeLegs;    // 1.0 (J)
   double            fibLow;              // 0.382 pullback band (S)
   double            fibHigh;             // 0.618 (S)
   double            fibLapse;            // 0.786 (S)
   int               shadowWindowBars;    // 48 M5 (J)
   double            shadowWinR;          // +1.5R (J)
   double            shadowLossR;         // -1.0R (J)
   //--- Part 5 table (section 5.13) ----------------------------------
   int               rsiDivMin;             // 3 (J)
   int               rsiOversold;          // 30 (S)
   int               rsiOverbought;        // 70 (S)
   double            atrRankDead;           // 0.15 (J)
   double            atrRankHigh;           // 0.85 (J)
   double            atrRankCaution;        // 0.97 (J)
   double            atrPeakFalling;        // 0.90 (J)
   double            atrPeakRising;         // 0.97 (J)
   double            emaPullbackMaxLegs;    // 1.0 (J)
   double            ema200MaxLegs;         // 0.5 (J)
   double            emaSlopeRank;          // 0.75 (J)
   double            zStretchLo;            // 1.0 (J)
   double            zStretchHi;            // 3.0 (J)
   double            zChase;                // 2.5 (J)
   double            zMixM15;               // 0.6 (J)
   double            regimeTrendLo;         // 0.3 (J)
   double            regimeTrendHi;         // 0.9 (J)
   double            regimeRangeLo;         // 0.2 (J)
   double            regimeRangeHi;         // 0.6 (J)
   double            regimeLowRank;         // 0.2 (J)
   double            regimeCautionRank;     // 0.9 (J)
   double            relVolSpikeLo;         // 1.3 (J)
   double            relVolSpikeHi;         // 3.0 (J)
   double            relVolDryLo;           // 0.5 (J)
   double            relVolDryHi;           // 0.9 (J)
   double            relVolFollowLo;        // 1.0 (J)
   double            relVolFollowHi;        // 2.0 (J)
   double            relVolPressLo;         // 1.5 (J)
   double            relVolPressHi;         // 3.0 (J)
   double            relVolWSpike;          // 0.40 (J)
   double            relVolWDry;            // 0.25 (J)
   double            relVolWFollow;         // 0.35 (J)
   double            relVolWPressure;       // -0.40 (J)
   double            sqReentryLo;           // 0.10 (J)
   double            sqReentryOk;           // 0.20 (J)
   int               sqBandWalkMin;         // 3 (J)
   int               sqBandWindow;          // 5 (J)
   int               sqSqueezeLook;         // 10 (J)
   int               sqSqueezeNeed;         // 6 (J)
   int               sqSqueezeEnd;          // 5 (J)
   double            sqWReentry;            // 0.6 (J)
   double            sqWReleaseWith;        // 0.3 (J)
   double            sqWReleaseAgainst;     // -0.4 (J)
   double            sqWBandWalk;           // -0.4 (J)
   double            indWVolatility;        // 5 (J)
   double            indWEMA;               // 20 (J)
   double            indWZScore;            // 20 (J)
   double            indWRSIDiv;            // 20 (J)
   double            indWRegime;            // 15 (J)
   double            indWRelVolume;         // 10 (J)
   double            indWSqueeze;           // 10 (J)
   double            indSupportLevel;       // 0.3 (J)
   double            indOpposeLevel;        // -0.3 (J)
   int               maxIndThresholdAdd;    // 10 (J)
   double            indMinRiskMult;        // 0.60 (J)
   int               indDisagreeAdd;        // 5 (J)
   int               indRegimeAdd;          // 5 (J)
   double            indRegimeRisk;         // 0.75 (J)
   int               indVolCautionAdd;      // 3 (J)
   double            indVolCautionRisk;     // 0.75 (J)
   //--- PART 6 (6.12): forecast engine --------------------------------
   double            fib382;                // 0.382 (S)
   double            fib50;                 // 0.5 (S)
   double            fib618;                // 0.618 (S)
   double            rrMin;                 // 1.2 (J)
   double            evMin;                 // 0.10 R (J)
   double            spreadMaxFracOfStop;   // 0.12 (J)
   double            spreadPctLimit;        // 90th percentile (J)
   double            stopMaxPct;            // 90 (J)
   double            approachGapSpreadMult; // 1.5 (J)
   double            approachGapThickMult;  // 0.25 (J)
   double            swingMinAmpLegs;       // 1.0 (J)
   double            swingHardLegs;         // 2.0 (J)
   double            chaseMaxLegs;          // 0.25 (J)
   int               limitExpiryBars;       // 12 (J)
   double            limitOffsetThickMult;  // 0.25 (J)
   int               analogWindowBars;      // 144 (J)
   int               analogMaxSamples;      // 2000 (J)
   double            favGrid[8];            // 0.20 0.35 0.50 0.75 1.00 1.50 2.00 3.00 (J)
   double            advGrid[7];            // 0.10 0.20 0.35 0.50 0.75 1.00 1.50 (J)
   int               analogMinN;            // 30 (J)
   double            analogPriorWeight;     // 20 (J)
   double            priorEdge;             // 0.05 (J)
   double            targetReachShare;      // 0.65 (J)
   double            priorMfeCapLegs;       // 1.0 (J)
   double            coldStartAdd;          // 10 (J)
   double            coldStartRiskMult;     // 0.5 (J)
   double            durationQuantile;      // 0.75 (J)
   double            durationFallbackFactor;// 1.5 (J)
   int               minDurationBars;       // 6 (J)
   double            tierScaleB;            // 1.0 (J)
   double            tierScaleA;            // 1.4 (J)
   double            tierScaleAPlus;        // 2.0 (J)
   //--- PART 7 (7.10): execution, risk and management ---------------
   int               maxRetries;            // 3 (J)
   int               execWaitBaseMs;        // 250 -> 250/500/1000 (J)
   double            deviationFracOfStop;   // 0.10 (J)
   double            deviationMinSpreadMult;// 3 x spread (J)
   int               execCooldownBars;      // 3 M5 bars (J)
   double            beMinLegs;             // 0.30 (J)
   double            beOffsetThickMult;     // 0.10 x ZoneThicknessRef(M5) (J)
   double            trailMinStepLegs;      // 0.10 (J)
   int               maxHoldBars;           // 144 = AnalogWindowBars (J)
   int               longClosureHours;      // 12 (J)
   int               noEntryBeforeClosureMin; // 90 (J)
   int               flatBeforeClosureMin;  // 10 (J)
   double            lossThresholdR;        // 0.25 (J)
   int               maxAccountThresholdAdd;// 12 (J)
   int               probationHours;        // 6 (J)
   int               haltCheckSec;          // 10 (J)
   double            lockDailyPct;          // 3.0 (J)
   double            lockDrawdownPct;       // 10.0 (J)
   double            lockOpenRiskPct;       // 1.5 (J)
   double            lockMarginMaxFreePct;  // 50.0 (J)
   double            ladderDailyLossPct;    // 1.5 (J)
   double            ladderDailyMult;       // 0.50 (J)
   double            ladderDd1Pct;          // 4.0 (J)
   double            ladderDd1Mult;         // 0.75 (J)
   int               ladderDd1Add;          // +3 (J)
   double            ladderDd2Pct;          // 7.0 (J)
   double            ladderDd2Mult;         // 0.50 (J)
   int               ladderDd2Add;          // +8 (J)
   double            ladderStreakMult;      // 0.75 at 2 losses (J)
   int               ladderStreakAdd;       // +5 (J)
   double            ladderProbationMult;   // 0.50 at 3+ losses (J)
   int               ladderProbationAdd;    // +8 (J)
   double            riskMultFloor;         // 0.25 (J)
   //--- PART 8 (8.5): trail profiles, break-even and the stop floors ----
   double            chopThreshold;          // 0.40: M30 ER rank below = choppy (J)
   double            beTriggerR;             // 1.0: 8.2 third break-even trigger (R) (J)
   double            leashActivateA;         // 1.0 PATIENT leash activation (R) (J)
   double            leashDepthA;            // 0.75 PATIENT leash depth (R) (J)
   double            leashActivateB;         // 0.75 GUARDED leash activation (R) (J)
   double            leashDepthB;            // 0.50 GUARDED leash depth (R) (J)
   double            stairLockA1;            // 2.0 PATIENT stair 1 locks (R) (J)
   double            stairKeepA1;            // 1.0 PATIENT stair 1 keeps (R) (J)
   double            stairLockA2;            // 3.0 PATIENT stair 2 locks (R) (J)
   double            stairKeepA2;            // 1.5 PATIENT stair 2 keeps (R) (J)
   double            stairLockB1;            // 1.5 GUARDED stair 1 locks (R) (J)
   double            stairKeepB1;            // 0.5 GUARDED stair 1 keeps (R) (J)
   double            stairLockB2;            // 2.0 GUARDED stair 2 locks (R) (J)
   double            stairKeepB2;            // 1.0 GUARDED stair 2 keeps (R) (J)
   double            stairLockB3;            // 3.0 GUARDED stair 3 locks (R) (J)
   double            stairKeepB3;            // 1.5 GUARDED stair 3 keeps (R) (J)
   double            nearTargetShare1;       // 0.70 near-target band 1 (D) (J)
   double            nearTargetKeep1;        // 0.60 near-target band 1 keep (mfe) (J)
   double            nearTargetShare2;       // 0.85 near-target band 2 (D) (J)
   double            nearTargetKeep2;        // 0.75 near-target band 2 keep (mfe) (J)
  };

//+------------------------------------------------------------------+
//| PART 2 (section 2.8): multi-timeframe map enums.                 |
//+------------------------------------------------------------------+
enum ENUM_HB_LAYER          { HB_LAYER_MAIN = 0, HB_LAYER_MINOR = 1 };
enum ENUM_HB_SWING_TYPE     { HB_SWING_HIGH = 1, HB_SWING_LOW = -1 };
enum ENUM_HB_SWING_STATUS   { HB_SWING_CONFIRMED = 0, HB_SWING_SUPERSEDED = 1 };
enum ENUM_HB_PHASE          { HB_PHASE_UNDEFINED = 0, HB_PHASE_UPTREND, HB_PHASE_DOWNTREND,
                              HB_PHASE_RANGE, HB_PHASE_TRANSITION };
enum ENUM_HB_EVENT_TYPE     { HB_EVT_BOS_UP, HB_EVT_BOS_DOWN, HB_EVT_CHOCH_UP, HB_EVT_CHOCH_DOWN,
                              HB_EVT_RANGE_BREAK_UP, HB_EVT_RANGE_BREAK_DOWN };
enum ENUM_HB_ZONE_STATE     { HB_ZONE_FRESH = 0, HB_ZONE_TESTED, HB_ZONE_WEAKENED,
                              HB_ZONE_BROKEN, HB_ZONE_FLIPPED, HB_ZONE_ARCHIVED };
enum ENUM_HB_ZONE_ROLE      { HB_ROLE_RESISTANCE = -1, HB_ROLE_BOTH = 0, HB_ROLE_SUPPORT = 1 };
enum ENUM_HB_ZONE_CLASS     { HB_ZCLASS_WEAK = 0, HB_ZCLASS_NORMAL, HB_ZCLASS_STRONG, HB_ZCLASS_MAJOR };
enum ENUM_HB_ALIGNMENT      { HB_ALIGN_AGAINST_STRONG = 0, HB_ALIGN_AGAINST, HB_ALIGN_NEUTRAL,
                              HB_ALIGN_SUPPORTS };
enum ENUM_HB_REVERSAL_CLASS { HB_RCLASS_WITH_TREND = 0, HB_RCLASS_COUNTER_TREND,
                              HB_RCLASS_RANGE_FADE, HB_RCLASS_TRANSITION, HB_RCLASS_UNKNOWN };

//--- zone source bit mask (2.5.1) -------------------------------------------
#define HB_SRC_SWING_CLUSTER   1
#define HB_SRC_IMPULSE_ORIGIN  2
#define HB_SRC_PREV_DAY        4
#define HB_SRC_PREV_WEEK       8
#define HB_SRC_SESSION         16
#define HB_SRC_RANGE_EDGE      32
#define HB_SRC_ROUND           64
#define HB_SRC_GAP             128

//--- global Part 2 baselines (2.10.2: "global, not per timeframe") ----------
#define HB_W_REACTION          0.35   // zone score weights
#define HB_W_TOUCHES           0.15
#define HB_W_RECENCY           0.15
#define HB_W_CONFLUENCE        0.20
#define HB_W_TF                0.15
#define HB_W_STRENGTH_A        0.4    // trend-strength weights (2.4.3)
#define HB_W_STRENGTH_B        0.3
#define HB_W_STRENGTH_C        0.3
#define HB_W_EXH_1             0.30   // exhaustion weights (2.4.4)
#define HB_W_EXH_2             0.25
#define HB_W_EXH_3             0.25
#define HB_W_EXH_4             0.20
#define HB_ZCLASS_CUT_NORMAL   35     // score class cut-offs (2.6.3)
#define HB_ZCLASS_CUT_STRONG   60
#define HB_ZCLASS_CUT_MAJOR    80
#define HB_ZONE_RELEVANCE_LEGS 6      // active scoring radius, median M30 legs
#define HB_ARCHIVE_FLOOR_SCORE 10
#define HB_ROUND_STEP_DIVISOR  4
#define HB_MAX_ARCHIVED_ZONES  200
#define HB_SCORECARD_MIN_N     30     // Location Scorecard (D54)
#define HB_SCORECARD_MIN_HOLD  0.45
//--- source priors for a FRESH zone's Reaction component (2.10.2)
#define HB_PRIOR_IMPULSE       0.50
#define HB_PRIOR_PREV_WEEK     0.60
#define HB_PRIOR_PREV_DAY      0.50
#define HB_PRIOR_SWING         0.40
#define HB_PRIOR_RANGE_EDGE    0.40
#define HB_PRIOR_SESSION       0.35
#define HB_PRIOR_GAP           0.35
#define HB_PRIOR_ROUND         0.30
//--- hard list caps (2.11: pre-allocated and capped) ------------------------
#define HB_MAX_SWINGS_MAIN     800    // per (tf, layer) accepted swings
#define HB_MAX_SWINGS_MINOR    1000   // M5 minor layer
#define HB_MAX_LEGS            800    // per (tf, layer)
#define HB_MAX_STRUCT_EVENTS   300    // per (tf, layer) ring
#define HB_MAX_ZONES_TOTAL     80     // M30 30 + M15 30 + M5 20 (2.5.5)
#define HB_WARMUP_MIN_BARS     500    // sanity floor for the replay window

//+------------------------------------------------------------------+
//| PART 2 (section 2.8): data structures - exact per spec.          |
//+------------------------------------------------------------------+
struct SHB_Swing
  {
   int      id;
   ENUM_TIMEFRAMES tf;
   ENUM_HB_LAYER   layer;
   ENUM_HB_SWING_TYPE   type;
   ENUM_HB_SWING_STATUS status;
   datetime time;             // time of the pivot bar
   datetime confirmedTime;    // when R bars after it had closed
   double   price;            // high for HIGH, low for LOW
   double   bodyEdge;         // max(open,close) for HIGH, min(open,close) for LOW
   double   amplitudeFromPrev;
   int      barsFromPrev;
   bool     swept;
   bool     sweptByClose;
   datetime sweptTime;
  };

struct SHB_Leg
  {
   int      startSwingId, endSwingId;
   int      direction;        // +1 up, -1 down
   double   amplitude;
   int      bars;
   double   speed;            // amplitude / bars
   double   efficiency;       // 0..1
   bool     isImpulse;
  };

struct SHB_StructEvent
  {
   datetime time;
   ENUM_TIMEFRAMES tf;
   ENUM_HB_LAYER   layer;
   ENUM_HB_EVENT_TYPE type;
   double   level;            // the broken level
   double   closePrice;
   ENUM_HB_PHASE phaseAfter;
  };

struct SHB_PhaseInfo
  {
   ENUM_HB_PHASE phase;
   double   strength;         // 0..1
   double   exhaustion;       // 0..1
   bool     isStrong, isExhausted;
   int      seqCount;
   int      protectedSwingId;
   datetime lastBosTime, lastChochTime;
   double   lastBosPrice, lastChochPrice;
   int      phaseAgeBars;
  };

struct SHB_ZoneTouch
  {
   datetime time;
   int      barsInside;
   double   penetrationDepth;
   bool     swept, broke, pending;
   double   reactionAmp;      // price distance
   double   reactionScore;    // 0..1
  };

struct SHB_Zone
  {
   int      id;
   ENUM_TIMEFRAMES tfOrigin;
   int      tfMask;           // bit per timeframe (M5, M15, M30)
   int      sourceMask;       // HB_SRC_* bits
   ENUM_HB_ZONE_ROLE  role;
   double   lower, upper;
   ENUM_HB_ZONE_STATE state;
   datetime createdTime, lastTouchTime;
   SHB_ZoneTouch touches[8]; // last 8 touches
   int      touchCount;       // total ever
   double   reactionMean;
   double   penetrationMedian;
   double   penetrationHigh;  // high percentile
   int      confluence;
   double   score;            // 0..100
   ENUM_HB_ZONE_CLASS scoreClass;
   bool     flipped;
  };

struct SHB_LocationStat
  {
   ENUM_HB_ZONE_CLASS cls;
   int    n;                 // finalized touches recorded
   double holdRate, strongRate, breakRate;
   bool   downgraded;        // zones of this class are currently treated one class lower
  };

struct SHB_MapContext
  {
   ENUM_HB_PHASE phase[3];    // index 0 = M30, 1 = M15, 2 = M5
   double   strength[3];
   bool     exhausted[3];
   ENUM_HB_ALIGNMENT      alignment;       // for the requested direction
   ENUM_HB_REVERSAL_CLASS reversalClass;
   int      inZoneId;         // -1 if none
   bool     atQualifiedZone;
   int      nearestSupportId, nearestResistanceId;
   double   nearestSupportScore, nearestResistanceScore;  // 2.7: returned "with score"
   double   distToSupport, distToResistance;      // price distance
   double   distToSupportLegs, distToResistanceLegs; // in median M15 legs
  };

//+------------------------------------------------------------------+
//| Shared pure helpers (2.3.2): the ONLY raw-pivot definition in the|
//| code, used by both the Calibrator's raw-leg scan and the live    |
//| SwingDetector so warm-up and live can never disagree (test 2).   |
//| Arrays are series-indexed (0 = newest bar) and must contain ONLY |
//| closed bars (callers pass shift>=1 windows), so the R bars to    |
//| the right of 's' are always closed once s >= R.                  |
//| Strict on the left, >= on the right: on equal prices the EARLIER |
//| bar wins, exactly as the spec requires.                          |
//+------------------------------------------------------------------+
bool HB_IsRawPivotHigh(const double &high[], const int s, const int L, const int R)
  {
   int size = ArraySize(high);
   if(s < R || s + L >= size)
      return(false);
   for(int k = 1; k <= L; k++)
      if(!(high[s] > high[s + k]))
         return(false);
   for(int k = 1; k <= R; k++)
      if(!(high[s] >= high[s - k]))
         return(false);
   return(true);
  }

bool HB_IsRawPivotLow(const double &low[], const int s, const int L, const int R)
  {
   int size = ArraySize(low);
   if(s < R || s + L >= size)
      return(false);
   for(int k = 1; k <= L; k++)
      if(!(low[s] < low[s + k]))
         return(false);
   for(int k = 1; k <= R; k++)
      if(!(low[s] <= low[s - k]))
         return(false);
   return(true);
  }

double HB_Clamp01(const double x)
  {
   if(x < 0.0) return(0.0);
   if(x > 1.0) return(1.0);
   return(x);
  }

//+------------------------------------------------------------------+
//| Calibrated values per timeframe (T: measured from the symbol).   |
//| Produced by CHB_Calibrator; saved/restored by CHB_StateStore.    |
//+------------------------------------------------------------------+
struct SHB_CalValues
  {
   double            medRange;           // median candle range
   double            medBody;            // median body length
   double            medWick;            // median dominant wick length
   double            medBodyRatio;       // median body/range ratio (body dominance)
   double            medWickRatio;       // median dominant-wick/range ratio
   double            medSpread;          // median bar spread
   double            medVolume;          // median tick volume
   double            atrMed;             // median ATR(14)
   double            climaxRange;        // value at climaxRank percentile of ranges
   double            spikeRange;         // value at spikeRank percentile of ranges
   double            climaxRank;         // threshold rank after clamp/smooth (lib 0.97)
   double            spikeRank;          // threshold rank after clamp/smooth (lib 0.995)
   int               calWindowUsed;      // bars actually used for the measurements
   int               sampleCount;        // closed bars measured
   //--- Part 2 additions (section 2.10.1) --------------------------
   double            medLegAmp;          // median raw-leg amplitude (MAIN layer)
   double            medLegDur;          // median raw-leg duration, bars
   double            medLegSpeed;        // median raw-leg speed (amp / bars)
   double            zoneThickRef;       // ZoneThicknessPct percentile of pivot wick lengths
   double            medDailyRange;      // median daily range, closed M30 bars (M30 slot)
   double            penFallback;        // p75 pivot-wick overshoot: penetration stand-in
                                         // until real touches exist (2.10.1)
  };

//--- Part 3: candle language - traits, stories, evidence (3.6) --------------
#define HB_CANDLE_RING     512       // candle/read ring capacity per TF (param clamps to it)

//+------------------------------------------------------------------+
//| norm(x, a, b) = clamp01((x - a) / (b - a)) - sections 3.3/3.4.2  |
//+------------------------------------------------------------------+
double HB_Norm(const double x, const double a, const double b)
  {
   if(b <= a)
      return(x >= b ? 1.0 : 0.0);
   double v = (x - a) / (b - a);
   if(v < 0.0) v = 0.0;
   if(v > 1.0) v = 1.0;
   return(v);
  }

//--- HB_Clamp01 already exists above (Part 1 helper)

enum ENUM_HB_STORY_TYPE   { HB_ST_REJECTION = 0, HB_ST_SWEEP, HB_ST_FADING, HB_ST_ABSORPTION,
                            HB_ST_ENGULFING, HB_ST_STAR, HB_ST_INSIDE_FAKEOUT, HB_ST_THREE_BAR,
                            HB_ST_TWEEZER, HB_ST_CLIMAX, HB_ST_DISPLACEMENT };
enum ENUM_HB_STORY_FAMILY { HB_FAM_PIN = 0, HB_FAM_BARPATTERN, HB_FAM_LIQUIDITY, HB_FAM_MOMENTUM };
enum ENUM_HB_FOLLOW_STATUS{ HB_FOLLOW_PENDING = 0, HB_FOLLOW_CONFIRMED, HB_FOLLOW_FAILED, HB_FOLLOW_EXPIRED };
enum ENUM_HB_LEVEL_KIND   { HB_LVL_NONE = 0, HB_LVL_SWING, HB_LVL_ZONE_EDGE, HB_LVL_PREV_DAY, HB_LVL_PREV_WEEK };

string HB_StoryTypeName(const ENUM_HB_STORY_TYPE tp)
  {
   switch(tp)
     {
      case HB_ST_REJECTION:      return("REJECTION");
      case HB_ST_SWEEP:          return("SWEEP");
      case HB_ST_FADING:         return("FADING");
      case HB_ST_ABSORPTION:     return("ABSORPTION");
      case HB_ST_ENGULFING:      return("ENGULFING");
      case HB_ST_STAR:           return("STAR");
      case HB_ST_INSIDE_FAKEOUT: return("INSIDE_FAKEOUT");
      case HB_ST_THREE_BAR:      return("THREE_BAR");
      case HB_ST_TWEEZER:        return("TWEEZER");
      case HB_ST_CLIMAX:         return("CLIMAX");
      case HB_ST_DISPLACEMENT:   return("DISPLACEMENT");
     }
   return("UNKNOWN");
  }

//--- one queued row of candles_<symbol>.csv (3.11) ------------------
#define HB_CANDLE_EV_KIND_CREATED   0
#define HB_CANDLE_EV_KIND_RESOLVED  1
#define HB_CANDLE_EV_KIND_EVIDENCE  2

struct SHB_CandleCsvEvent
  {
   int      kind;             // HB_CANDLE_EV_KIND_*
   datetime time;
   int      tfIdx;
   //--- story columns (CREATED / RESOLVED)
   int      type;
   int      direction;
   double   strength;
   double   trigger, invalidation;
   int      levelKind;
   double   levelPrice;
   double   priorMoveLegs;
   int      followStatus;
   double   followStrength;
   //--- evidence columns (EVIDENCE)
   double   evRaw, evLoc, evCtx;
   double   evZoneTerm, evPriorTerm, evExhTerm, evSweepTerm;
   string   reasons;
  };

#define HB_CT_DOJI        1
#define HB_CT_REJECT_UP   2
#define HB_CT_REJECT_DOWN 4
#define HB_CT_INDECISION  8
#define HB_CT_MOMENTUM_UP 16
#define HB_CT_MOMENTUM_DN 32
#define HB_CT_CLIMAX      64
#define HB_CT_SPIKE       128

//--- story family mapping (3.4.3) - shared by detectors, tracker, evidence
ENUM_HB_STORY_FAMILY HB_StoryFamily(const ENUM_HB_STORY_TYPE tp)
  {
   if(tp == HB_ST_REJECTION || tp == HB_ST_TWEEZER)
      return(HB_FAM_PIN);
   if(tp == HB_ST_ENGULFING || tp == HB_ST_STAR || tp == HB_ST_INSIDE_FAKEOUT || tp == HB_ST_THREE_BAR)
      return(HB_FAM_BARPATTERN);
   if(tp == HB_ST_SWEEP || tp == HB_ST_ABSORPTION)
      return(HB_FAM_LIQUIDITY);
   return(HB_FAM_MOMENTUM);   // FADING, CLIMAX, DISPLACEMENT
  }

struct SHB_Candle
{
   datetime time;  ENUM_TIMEFRAMES tf;
   double   open, high, low, close;
   long     tickVolume;  int spread;
   int      direction;                        // +1 / -1 / 0
   double   range, body, upperWick, lowerWick;
   double   bodyRatio, upperWickRatio, lowerWickRatio, closePos;
   double   rangeRank, bodyRank, wickRank;    // 0..1 percentile ranks (symbol's own history)
   double   rangeRel, bodyRel, gapRel, overlapPrev, volRel, spreadRel;
   bool     closeBeyondPrevHigh, closeBeyondPrevLow;
   bool     isClimax, isSpike;
};

struct SHB_CandleRead
{
   int      traits;                           // HB_CT_* bit mask
   double   rejectUp, rejectDown, indecision, momentumUp, momentumDown;   // strengths 0..1
};

struct SHB_Story
{
   int      id;
   ENUM_TIMEFRAMES tf;
   ENUM_HB_STORY_TYPE   type;
   ENUM_HB_STORY_FAMILY family;
   int      direction;                        // +1 bullish evidence, -1 bearish evidence
   datetime firstBarTime, completionTime;
   int      barsSpan;
   double   strength;                         // raw, 0..1
   double   triggerPrice, invalidationPrice;
   double   levelPrice;  ENUM_HB_LEVEL_KIND levelKind;  int levelRefId;
   double   priorMoveLegs;
   bool     isClimax, isSpike;
   ENUM_HB_FOLLOW_STATUS followStatus;
   datetime followTime;
   double   followStrength;
};

struct SHB_Evidence
{
   int      direction;
   ENUM_TIMEFRAMES tf;
   double   rawStrength, locationWeight, contextualStrength;
   double   zoneTerm, priorMoveTerm, exhaustionTerm, sweepLevelTerm;
   int      storyCount, strongestStoryId;
   ENUM_HB_STORY_TYPE strongestType;
   int      familyMask;                       // bit per ENUM_HB_STORY_FAMILY
   bool     followConfirmed;
   int      zoneId;                           // -1 if none
   string   reasons;
};

//--- Part 4: reversal engine - states, anchors, checks (4.11) -------------
enum ENUM_HB_SETUP_STATE { HB_SS_WATCHING = 0, HB_SS_CANDIDATE, HB_SS_CONFIRMED, HB_SS_ACTIVE,
                           HB_SS_INVALIDATED, HB_SS_EXPIRED, HB_SS_CLOSED };
enum ENUM_HB_ANCHOR_KIND   { HB_ANCHOR_ZONE = 0, HB_ANCHOR_SWING, HB_ANCHOR_PULLBACK };
enum ENUM_HB_LOC_QUALITY   { HB_LQ_NONE = 0, HB_LQ_SOFT, HB_LQ_NORMAL, HB_LQ_STRONG, HB_LQ_MAJOR };
enum ENUM_HB_TIER          { HB_TIER_NONE = 0, HB_TIER_B, HB_TIER_A, HB_TIER_APLUS };
enum ENUM_HB_CHECK_RESULT  { HB_CHK_NA = 0, HB_CHK_FAIL, HB_CHK_PARTIAL, HB_CHK_PASS };

//--- waits (temporary, never cancel a setup)
#define HB_WAIT_SPIKE         1
#define HB_WAIT_NEWS          2
#define HB_WAIT_CONFLICT      4
#define HB_WAIT_REPEAT_FAIL   8
#define HB_WAIT_INDICATOR     16

//--- caution factors (graduated; see the caution ledger, section 4.7.3)
#define HB_CAUTION_ALIGN_STRONG 1
#define HB_CAUTION_ALIGN        2
#define HB_CAUTION_LOCATION     4
#define HB_CAUTION_BREAKRISK    8
#define HB_CAUTION_CLUTTER      16
#define HB_CAUTION_FAILURE      32
#define HB_CAUTION_INDICATOR    64
#define HB_CAUTION_ACCOUNT      128

#define HB_PROOF_STRUCTURE   1   // P1
#define HB_PROOF_FOLLOW      2   // P2
#define HB_PROOF_HIGHERLOW   4   // P3
#define HB_PROOF_RETEST      8   // P4
#define HB_PROOF_REACTION    16  // P5

struct SHB_Caution
  {
   int    thresholdAdd;
   double riskMult;
   string reasons;
  };

struct SHB_RealityCheck
  {
   string name;
   ENUM_HB_CHECK_RESULT result;
   double points, maxPoints;
   string note;
  };

//+------------------------------------------------------------------+
//| Part 4 section 4.6 - indicator layer interface (Part 5 fills it) |
//+------------------------------------------------------------------+
struct SHB_IndicatorResult
  {
   double score;        // 0..100, 50 = neutral, above 50 supports the direction
   int    waitMask;     // HB_WAIT_* bits (only abnormal conditions)
   int    thresholdAdd; // caution: points added to the confirm threshold (0 = none)
   double riskMult;     // caution: 1.0 = none
   string reasons;      // why (for logs)
   string breakdown;    // text for logs
   double s[7];         // Part 5: the seven indicator scores (-1..+1)
   int    supportCount; // Part 5: indicators with s >= +0.3
   int    opposeCount;  // Part 5: indicators with s <= -0.3
   int    naMask;       // Part 5: bit i set if indicator i was not applicable
  };

//--- Part 5: indicator layer (5.11) -------------------------------------
enum ENUM_HB_IND { HB_IND_VOLATILITY = 0, HB_IND_EMA, HB_IND_ZSCORE, HB_IND_RSIDIV,
                   HB_IND_REGIME, HB_IND_RELVOLUME, HB_IND_SQUEEZE, HB_IND_COUNT };

struct SHB_ConfOutput
  {
   bool   applicable;     // false = NA (score 0)
   double score;          // -1..+1 for the setup's direction
   int    waitMask;       // HB_WAIT_INDICATOR only from Volatility (5.7)
   int    thresholdAdd;   // caution points from this indicator (5.8)
   double riskMult;       // caution risk multiplier (1.0 = none)
   string note;           // short reason for the log
  };

//--- developer-only ablation switch (5.12): bit i set disables indicator i
//|  (its weight becomes 0). Release builds MUST keep this 0.
#define HB_ABLATE_MASK    0

//--- test hook (5.15 test 11): >= 0 forces IND to this value so the Part 4
//|  examples can be re-checked with a fixed indicator score; -1 = normal
#define HB_FORCE_IND_VALUE (-1)

struct SHB_Setup
  {
   int      id;
   int      direction;                 // +1 buy reversal, -1 sell reversal
   ENUM_HB_SETUP_STATE state;
   bool     historical;                // reached CONFIRMED during replay: never executable
   ENUM_HB_ANCHOR_KIND anchorKind;
   int      anchorId;                  // zone id or swing id
   double   anchorLower, anchorUpper, anchorScore;
   datetime createdTime, candidateTime, confirmTime, endTime, lastUpdateTime, waitUntilTime;
   double   candidateExtreme;          // stop reference for Part 6
   datetime candidateExtremeTime;
   bool     extremeExtended;
   double   candidateTrigger;
   double   confirmLevel;              // level broken by the structure proof
   bool     retestDone, retestHeld;
   int      proofMask, waitMask, cautionMask;
   double   comp[7];                   // c1..c7 (0..1)
   double   paScore, indScore, confidence;
   double   indS[7];                  // Part 5: s1..s7 at the last refresh (4.15 CSV)
   ENUM_HB_TIER tier;
   int      supportingStoryIds[8];
   int      supportingCount;
   ENUM_HB_ALIGNMENT      alignment;
   ENUM_HB_REVERSAL_CLASS reversalClass;
   double   priorMoveLegs;
   bool     oppositeToActive;
   ENUM_HB_LOC_QUALITY locationQuality;
   double   breakRisk;                 // 0..1
   int      clutter;
   int      thresholdAdd;              // clamped sum of caution points
   int      extraProofs;               // 0..2
   double   riskMult;                  // 0.25..1.0, applied by Parts 6 and 7
   double   confirmThresholdEff;       // ConfirmThreshold + thresholdAdd
   SHB_RealityCheck checks[12];
   int      checkCount;
   ulong    ticket;                    // set by MarkActive
   double   resultR;                   // set by MarkClosed
   string   endReason;
   string   reasons;                   // human-readable explanation
  };

//+------------------------------------------------------------------+
//| PART 6 (6.10): forecast engine enums and records                 |
//+------------------------------------------------------------------+
enum ENUM_HB_ENTRY_TYPE { HB_ENTRY_MARKET = 0, HB_ENTRY_LIMIT };

enum ENUM_HB_OBST_KIND  { HB_OBS_ZONE = 0, HB_OBS_PREV_DAY_WEEK, HB_OBS_SWING, HB_OBS_FIB,
                          HB_OBS_MIDRANGE, HB_OBS_CAP_ONLY };
enum ENUM_HB_FORECAST_REASON { HB_FR_OK = 0, HB_FR_STOP_TOO_WIDE, HB_FR_STOP_TOO_TIGHT, HB_FR_SPREAD_HIGH,
                               HB_FR_NO_TARGET, HB_FR_HARD_OBSTACLE, HB_FR_RR_LOW, HB_FR_NOT_REACHABLE,
                               HB_FR_EV_LOW, HB_FR_LOT_MIN_RISK, HB_FR_CHASING,
                               HB_FR_COLD_START_CONFIDENCE, HB_FR_INVALID_PLAN };

//--- Part 6: the 13 build reasons as log text (F1-F9 + OK)
string HB_ForecastReasonName(const ENUM_HB_FORECAST_REASON r)
{
   switch(r)
     {
      case HB_FR_OK:                    return("OK");
      case HB_FR_STOP_TOO_WIDE:         return("STOP_TOO_WIDE");
      case HB_FR_STOP_TOO_TIGHT:        return("STOP_TOO_TIGHT");
      case HB_FR_SPREAD_HIGH:           return("SPREAD_HIGH");
      case HB_FR_HARD_OBSTACLE:         return("HARD_OBSTACLE");
      case HB_FR_NO_TARGET:             return("NO_TARGET");
      case HB_FR_RR_LOW:                return("RR_LOW");
      case HB_FR_NOT_REACHABLE:         return("NOT_REACHABLE");
      case HB_FR_CHASING:               return("CHASING");
      case HB_FR_EV_LOW:                return("EV_LOW");
      case HB_FR_COLD_START_CONFIDENCE: return("COLD_START_CONFIDENCE");
      case HB_FR_LOT_MIN_RISK:          return("LOT_MIN_RISK");
      default:                          return("INVALID_PLAN");
     }
}
struct SHB_AnalogSample
  {
   datetime confirmTime;
   int      direction;
   ENUM_HB_REVERSAL_CLASS reversalClass;
   ENUM_HB_LOC_QUALITY    locationQuality;
   ENUM_HB_TIER           tier;
   double   refEntry, extreme;
   bool     historical;
   bool     pending;
   double   mfeLegs, maeLegs;
   int      favPass[8];                 // M5 bars to first reach each FAV level, -1 = never
   int      advPass[7];                 // M5 bars to first reach each ADV level, -1 = never
  };

struct SHB_AnalogQuery
  {
   int      n;                          // finalized samples used
   int      level;                      // 1..4 (4 = prior only)
   double   p, pEmp;                    // shrunk and empirical odds
   double   capLegs65;                  // reach cap in legs
   int      durationBars;
   bool     coldStart;
  };

//--- extends and supersedes the reserved Part 1 forecast record (K)
struct SHB_Forecast
  {
   int      setupId;
   int      direction;                  // +1 / -1
   double   confidence;                 // 0..100
   ENUM_HB_TIER tier;
   int      zoneId;                     // anchor zone id (or -1)
   ENUM_HB_ENTRY_TYPE entryType;
   double   entry;                      // market reference or limit price
   double   sl, tp;
   double   stopDist;                   // S in price
   double   penBuf, spreadBuf;
   ENUM_HB_OBST_KIND tpKind;
   bool     tpCapped;
   double   rr;
   double   p, ev;                      // spread-aware odds and expected value (R)
   int      analogN, analogLevel;
   bool     coldStart;
   double   riskPct, riskMoney, riskMult;
   double   lots;
   int      durationBars;               // on M5
   int      timeStopBars;
   double   progressLevel;
   int      expiryBars;                 // pending order lifetime (M5 bars); 0 for market
   datetime expiry;
   double   cancelLevel;                // cancel a pending order if price reaches it (tp)
   string   reasons;                    // human-readable explanation
  };

//+------------------------------------------------------------------+
//| PART 7 (7.1, 7.3, 7.6): broker, risk and trade records           |
//+------------------------------------------------------------------+
enum ENUM_HB_EXIT_REASON { HB_XR_TP = 0, HB_XR_SL, HB_XR_SL_BREAKEVEN, HB_XR_SL_TRAIL, HB_XR_INVALIDATED,
                           HB_XR_TIME_STOP, HB_XR_MAX_HOLD, HB_XR_CLOSURE, HB_XR_EMERGENCY, HB_XR_MANUAL,
                           HB_XR_CANCEL_EXPIRED, HB_XR_CANCEL_INVALIDATED, HB_XR_CANCEL_TARGET_FIRST,
                           HB_XR_CANCEL_CLOSURE, HB_XR_UNKNOWN };

enum ENUM_HB_TRADE_KIND { HB_TK_PENDING = 0, HB_TK_POSITION };

enum ENUM_HB_LOCK { HB_LOCK_NONE = 0, HB_LOCK_DAILY, HB_LOCK_DRAWDOWN, HB_LOCK_EMERGENCY, HB_LOCK_OPEN_RISK,
                    HB_LOCK_MARGIN, HB_LOCK_SYSTEM, HB_LOCK_CLOSURE_WINDOW };

//--- Part 8 (spec line 3276): trail profiles, chosen at fill
enum ENUM_HB_TRAIL_PROFILE { HB_TRAIL_NONE = 0, HB_TRAIL_PATIENT, HB_TRAIL_GUARDED, HB_TRAIL_NOTRAIL };

struct SHB_TradeState
  {
   ulong    ticket;                  // hedging: a position keeps the ticket of the order that opened it
   ENUM_HB_TRADE_KIND kind;
   int      setupId;
   int      direction;
   SHB_Forecast plan;                // the accepted forecast (entry, sl, tp, lots, durations...)
   double   lots;
   double   entryActual;             // fill price (or the limit price while pending)
   double   slCurrent;
   double   tp;
   datetime sentTime, fillTime;
   int      barsSinceFill;           // closed M5 bars
   bool     beDone;
   double   trailLevel;              // last trailing stop set (0 = none)
   double   mfeR, maeR;              // best / worst excursion in R so far
   double   riskMoney;               // money at risk at the original stop
   datetime lastModBar;              // bar time of the last stop modification
   bool     adopted;                 // re-adopted after a restart without a saved plan
   bool     paper;                   // true if held by the paper broker
   ENUM_HB_TRAIL_PROFILE trailProfile; // Part 8: chosen at fill, locked for the trade
  };

struct SHB_TradeRecord
  {
   ulong    ticket;  int setupId;  int direction;
   datetime sentTime, fillTime, closeTime;
   double   planEntry, entryActual, sl0, tp, lots, closePrice;
   double   profit, riskMoney, resultR;
   ENUM_HB_EXIT_REASON exitReason;
   int      barsHeld;
   double   mfeR, maeR;
   ENUM_HB_TIER tier;  double confidence;
   ENUM_HB_REVERSAL_CLASS reversalClass;  ENUM_HB_LOC_QUALITY locationQuality;
   double   slippagePoints, spreadAtSend;  int latencyMs;   // execution quality
   ENUM_HB_TRAIL_PROFILE trailProfile;      // Part 8: profile in force when the trade was managed
   bool     paper;
  };

#endif // HUBOT_CONFIG_MQH
