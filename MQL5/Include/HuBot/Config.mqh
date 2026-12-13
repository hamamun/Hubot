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
#define HB_STATE_PREFIX         "state_"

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
  };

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
   double            climaxRank;         // threshold rank after clamp/smooth (lib 97)
   double            spikeRank;          // threshold rank after clamp/smooth (lib 99.5)
   int               calWindowUsed;      // bars actually used for the measurements
   int               sampleCount;        // closed bars measured
  };

#endif // HUBOT_CONFIG_MQH
