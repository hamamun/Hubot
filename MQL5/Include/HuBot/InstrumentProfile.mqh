//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/InstrumentProfile.mqh                                    |
//| HuBot - classifies the symbol, reads broker/symbol facts,        |
//| detects the server-time offset and reports the session (feature).|
//| Sources: I.1 (detection), I.2 (sessions, D5), F.5 (hedging),     |
//| E.2 (module table).                                              |
//+------------------------------------------------------------------+
#ifndef HUBOT_INSTRUMENTPROFILE_MQH
#define HUBOT_INSTRUMENTPROFILE_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>

//+------------------------------------------------------------------+
//| CHB_InstrumentProfile                                             |
//+------------------------------------------------------------------+
class CHB_InstrumentProfile
  {
private:
   string               m_symbol;
   CHB_Logger          *m_log;
   ENUM_HB_INSTRUMENT_CLASS m_class;
   //--- broker / symbol facts (I.1)
   long                 m_calcMode;
   string               m_path;
   string               m_name;
   string               m_curBase;
   string               m_curProfit;
   int                  m_digits;

   double               m_tickSize;
   double               m_tickValue;
   double               m_point;
   double               m_contractSize;   // SYMBOL_TRADE_CONTRACT_SIZE is a DOUBLE property
   double               m_minLot, m_maxLot, m_stepLot;
   long                 m_stopsLevel, m_freezeLevel;
   long                 m_fillModes;
   ENUM_SYMBOL_TRADE_MODE m_tradeMode;
   //--- session mapping (I.2)
   int                  m_gmtOffset;      // seconds: server = GMT + offset
   bool                 m_offsetValid;
   datetime             m_offsetTime;
   string               m_offsetHow;      // "live" | "session-fallback" | "unresolved"
   //--- symbol session times, seconds of day (I.1 read; I.2 fallback, OPEN-3)
   long                 m_sessionFrom;
   long                 m_sessionTo;
   long                 m_sessionFromGmt;
   long                 m_sessionToGmt;

   //--- small helpers -------------------------------------------------
   bool ContainsAny(const string s, const string &arr[])
     {
      string up = s;
      StringToUpper(up);
      for(int i = 0; i < ArraySize(arr); i++)
         if(StringFind(up, arr[i]) >= 0)
            return(true);
      return(false);
     }

   //--- classify: name/path tables first, calc mode for FX (I.1) -----
   ENUM_HB_INSTRUMENT_CLASS Classify(const long calcMode, const string path, const string name)
     {
      string p = path + "/" + name;
      // metals
      static string metals[] = {"XAU", "XAG", "XPT", "XPD", "GOLD", "SILVER", "PLATINUM", "PALLADIUM"};
      // crypto
      static string crypto[] = {"BTC", "ETH", "XRP", "LTC", "ADA", "SOL", "DOGE", "CRYPTO", "BNB"};
      // indexes
      static string index[]  = {"US30", "US500", "SPX", "NAS100", "NAS", "NDX", "DE30", "DE40", "DAX",
                                "UK100", "FTSE", "JP225", "NIKKEI", "STOXX", "CAC40", "ASX200", "HSI",
                                "EU50", "ITALY", "IBEX", "SMI", "DOLLARINDEX", "DXY"};
      // energy
      static string energy[] = {"WTI", "BRENT", "CL.", "OIL", "NATGAS", "GAS", "NG", "XPT"}; // XPT already metal; harmless
      // stocks (common CFD names)
      static string stock[]  = {"AAPL", "TSLA", "AMZN", "MSFT", "GOOG", "META", "NVDA", "NFLX",
                                "APPLE", "TESLA", "AMAZON", "MICROSOFT"};
      // forex majors (the seven)
      static string majors[] = {"EURUSD", "GBPUSD", "USDJPY", "USDCHF", "USDCAD", "AUDUSD", "NZDUSD"};
      // exotic currencies
      static string exotic[] = {"TRY", "MXN", "ZAR", "PLN", "CZK", "HUF", "SGD", "HKD", "CNH", "THB",
                                "IDR", "VND", "PHP", "MYR", "BRL", "CLP", "COP", "PEN", "ILS", "KWD",
                                "SAR", "QAR", "AED", "OMR", "BHD", "JOD", "EGP"};
      // minor-pair markers (crosses of two majors)
      static string minor[]  = {"EURGBP", "EURCHF", "EURJPY", "EURAUD", "EURCAD", "EURNZD",
                                "GBPJPY", "GBPAUD", "GBPCAD", "GBPCHF", "GBPNZD",
                                "AUDJPY", "AUDCAD", "AUDCHF", "AUDNZD",
                                "CADJPY", "CADCHF", "CHFJPY", "NZDJPY", "NZDCAD", "NZDCHF"};

      // 1) name and path tables first - the symbol name decides the class
      //    before any calc-mode look (a CFD tagged FOREX-mode stays CRYPTO)
      bool isForexCalc = (calcMode == SYMBOL_CALC_MODE_FOREX);   // ENUM_SYMBOL_CALC_MODE member

      // 2) calc mode then separates the FX classes
      if(ContainsAny(p, crypto)) return(HB_CLASS_CRYPTO);
      if(ContainsAny(p, metals)) return(HB_CLASS_METAL);
      if(ContainsAny(p, index))  return(HB_CLASS_INDEX);
      if(ContainsAny(p, stock))  return(HB_CLASS_STOCK);
      if(ContainsAny(p, energy)) return(HB_CLASS_ENERGY);

      if(isForexCalc)
        {
         if(ContainsAny(p, majors)) return(HB_CLASS_FOREX_MAJOR);
         if(ContainsAny(p, exotic)) return(HB_CLASS_FOREX_EXOTIC);
         if(ContainsAny(p, minor))  return(HB_CLASS_FOREX_MINOR);
         // a FOREX calc mode with a plain 6-letter name is almost surely a minor pair
         string up = name;
         StringToUpper(up);
         if(StringLen(up) == 6)
            return(HB_CLASS_FOREX_MINOR);
         return(HB_CLASS_OTHER);
        }
      // non-forex calc mode without a recognizable name: conservative
      return(HB_CLASS_OTHER);
     }

public:
   CHB_InstrumentProfile()
     {
      m_log = NULL;
      m_class = HB_CLASS_OTHER;
      m_calcMode = 0;
      m_name = ""; m_path = ""; m_curBase = ""; m_curProfit = "";
      m_digits = 0;
      m_point = 0; m_tickSize = 0; m_tickValue = 0;
      m_contractSize = 0;
      m_minLot = 0; m_maxLot = 0; m_stepLot = 0;
      m_stopsLevel = 0; m_freezeLevel = 0;
      m_fillModes = 0;
      m_tradeMode = SYMBOL_TRADE_MODE_FULL;
      m_gmtOffset = 0;
      m_offsetValid = false;
      m_offsetTime = 0;
      m_offsetHow = "none";
      m_sessionFrom = -1; m_sessionTo = -1;
      m_sessionFromGmt = -1; m_sessionToGmt = -1;
     }

   //--- server-time offset (I.2): live from TimeGMT vs TimeTradeServer;
   //|  session-times fallback stays dormant on this build: MQL5 exposes no
   //|  GMT session times, and an unresolved offset leaves sessions OFF
   //|  (safe default - sessions are a feature, never a filter - D5).
   //|  Defined above Init(): MQL5 resolves same-class calls only to
   //|  methods already declared (same reason as LogThreshold/WriteCsvRaw).
   void DetectOffset()
     {
      datetime server = TimeTradeServer();
      datetime gmt    = TimeGMT();
      int off = (int)(server - gmt);
      string how = "live";
      // primary implausible -> try the symbol's session times
      if(off > 14 * 3600 || off < -14 * 3600)
        {
         if(m_sessionFrom >= 0 && m_sessionFromGmt >= 0
            && m_sessionFrom != m_sessionFromGmt)
           {
            off = (int)(m_sessionFrom - m_sessionFromGmt);
            how = "session-fallback";
           }
        }
      // any real server offset is within +/-14h
      if(off > 14 * 3600 || off < -14 * 3600)
        {
         m_offsetValid = false;
         m_offsetHow   = "unresolved";
         if(m_log != NULL)
            m_log.Warn("Server-time offset detection implausible ("
                       + IntegerToString(off) + "s) - sessions treated as OFF until it settles");
        }
      else
        {
         m_offsetValid = true;
         m_gmtOffset   = off;
         m_offsetHow   = how;
        }
      m_offsetTime = TimeCurrent();
     }

   //--- read everything at OnInit and log the facts (tests 4 and 5) ---
   bool Init(const string symbol, CHB_Logger *log)
     {
      m_symbol = symbol;
      m_log    = log;
      m_name   = symbol; // canonical name on this terminal
      m_path   = SymbolInfoString(symbol, SYMBOL_PATH);
      if(m_path == NULL)
         m_path = "";

      m_calcMode     = SymbolInfoInteger(symbol, SYMBOL_TRADE_CALC_MODE);
      m_curBase      = SymbolInfoString(symbol, SYMBOL_CURRENCY_BASE);
      m_curProfit    = SymbolInfoString(symbol, SYMBOL_CURRENCY_PROFIT);
      m_digits       = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
      m_point        = SymbolInfoDouble(symbol, SYMBOL_POINT);
      m_tickSize     = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
      m_tickValue    = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
      m_contractSize = SymbolInfoDouble(symbol, SYMBOL_TRADE_CONTRACT_SIZE);
      m_minLot       = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
      m_maxLot       = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
      m_stepLot      = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
      m_stopsLevel   = SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
      m_freezeLevel  = SymbolInfoInteger(symbol, SYMBOL_TRADE_FREEZE_LEVEL);
      m_fillModes    = SymbolInfoInteger(symbol, SYMBOL_FILLING_MODE);
      m_tradeMode    = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(symbol, SYMBOL_TRADE_MODE);
      // session times (I.1): seconds of day of the symbol's first session.
      // MQL5 has no SYMBOL_SESSION_FROM/TO properties - the session table is
      // read with SymbolInfoSessionTrade (available since build 290, 2010).
      // GMT variants stay -1 (MQL5 exposes no GMT session times), so the
      // session-fallback in DetectOffset stays dormant; live detection runs.
      datetime sessFrom = 0, sessTo = 0;
      m_sessionFrom    = -1;
      m_sessionTo      = -1;
      if(SymbolInfoSessionTrade(symbol, MONDAY, 0, sessFrom, sessTo))
        {
         m_sessionFrom = (long)sessFrom;   // seconds from 00:00, server time
         m_sessionTo   = (long)sessTo;
        }
      m_sessionFromGmt = -1;
      m_sessionToGmt   = -1;

      m_class = Classify(m_calcMode, m_path, m_name);
      if(m_class == HB_CLASS_OTHER)
         m_log.Warn("Instrument " + symbol + " not recognized - using the conservative OTHER set");

      DetectOffset();
      m_log.Info("INSTRUMENT " + symbol + " class=" + HB_ClassName(m_class)
                 + " calcMode=" + IntegerToString(m_calcMode)
                 + " path=" + m_path
                 + " digits=" + IntegerToString(m_digits)
                 + " tickSize=" + DoubleToString(m_tickSize, m_digits)
                 + " tickValue=" + DoubleToString(m_tickValue, 2)
                 + " contract=" + DoubleToString(m_contractSize, 0)
                 + " volume min/max/step=" + DoubleToString(m_minLot, 2) + "/"
                 + DoubleToString(m_maxLot, 2) + "/" + DoubleToString(m_stepLot, 2)
                 + " stopsLevel=" + IntegerToString(m_stopsLevel)
                 + " freezeLevel=" + IntegerToString(m_freezeLevel)
                 + " tradeMode=" + IntegerToString((int)m_tradeMode)
                 + " gmtOffsetSec=" + IntegerToString(m_gmtOffset)
                 + " offsetSource=" + m_offsetHow
                 + " sessionFrom/To=" + IntegerToString(m_sessionFrom) + "/"
                 + IntegerToString(m_sessionTo)
                 + " sessionFromGmt/ToGmt=" + IntegerToString(m_sessionFromGmt) + "/"
                 + IntegerToString(m_sessionToGmt)
                 + " base/cur=" + m_curBase + "/" + m_curProfit);
      return(true);
     }

   //--- refresh the offset once a day (called at the daily calibration)
   void RefreshOffset()
     {
      if(TimeCurrent() - m_offsetTime >= 86400)
         DetectOffset();
     }

   //--- session facts (I.1)
   long SessionFrom()    const { return(m_sessionFrom); }
   long SessionTo()      const { return(m_sessionTo); }
   long SessionFromGmt() const { return(m_sessionFromGmt); }
   long SessionToGmt()   const { return(m_sessionToGmt); }
   string OffsetSource() const { return(m_offsetHow); }

   //--- I.2: session as a feature (never a filter, D5). Windows in GMT:
   //|  ASIA 00:00-09:00, LONDON 07:00-16:00, NEWYORK 12:00-21:00.
   //|  Priority: OVERLAP (London x New York 12:00-16:00) > LONDON > NEWYORK > ASIA > OFF.
   ENUM_HB_SESSION GetSession(const datetime t) const
     {
      if(!m_offsetValid)
         return(HB_SESSION_OFF);
      datetime gmtT = t - m_gmtOffset;
      MqlDateTime dt;
      TimeToStruct(gmtT, dt);
      int sec = dt.hour * 3600 + dt.min * 60 + dt.sec;
      if(sec >= 12 * 3600 && sec < 16 * 3600) return(HB_SESSION_OVERLAP);
      if(sec >=  7 * 3600 && sec < 16 * 3600) return(HB_SESSION_LONDON);
      if(sec >= 12 * 3600 && sec < 21 * 3600) return(HB_SESSION_NEWYORK);
      if(sec >=  0 * 3600 && sec <  9 * 3600) return(HB_SESSION_ASIA);
      return(HB_SESSION_OFF);
     }

   string SessionName(const ENUM_HB_SESSION s) const
     {
      switch(s)
        {
         case HB_SESSION_ASIA:    return("ASIA");
         case HB_SESSION_LONDON:  return("LONDON");
         case HB_SESSION_NEWYORK: return("NEWYORK");
         case HB_SESSION_OVERLAP: return("OVERLAP");
         default:                 return("OFF");
        }
     }

   //--- facts ----------------------------------------------------------
   string                  Symbol()        const { return(m_symbol); }
   ENUM_HB_INSTRUMENT_CLASS Class()        const { return(m_class); }
   string                  ClassName()     const { return(HB_ClassName(m_class)); }
   string                  CurrencyProfit()const { return(m_curProfit); }
   int                     Digits()        const { return(m_digits); }
   double                  Point()         const { return(m_point); }
   double                  TickSize()      const { return(m_tickSize); }
   double                  TickValue()     const { return(m_tickValue); }
   double                  ContractSize()  const { return(m_contractSize); }
   double                  MinLot()        const { return(m_minLot); }
   double                  MaxLot()        const { return(m_maxLot); }
   double                  StepLot()       const { return(m_stepLot); }
   long                    StopsLevel()    const { return(m_stopsLevel); }
   long                    FreezeLevel()   const { return(m_freezeLevel); }
   long                    FillModes()     const { return(m_fillModes); }
   ENUM_SYMBOL_TRADE_MODE  TradeMode()     const { return(m_tradeMode); }
   long                    CalcMode()      const { return(m_calcMode); }
   int                     GmtOffset()     const { return(m_gmtOffset); }
   bool                    OffsetValid()   const { return(m_offsetValid); }

   //--- may this direction be opened on this symbol? (Part 7 pre-flight)
   //|  Enum members: DISABLED / LONGONLY / SHORTONLY / CLOSEONLY / FULL.
   //|  CLOSEONLY allows no opening; FULL allows both directions.
   bool AllowsBuy() const
     {
      return(m_tradeMode == SYMBOL_TRADE_MODE_FULL || m_tradeMode == SYMBOL_TRADE_MODE_LONGONLY);
     }
   bool AllowsSell() const
     {
      return(m_tradeMode == SYMBOL_TRADE_MODE_FULL || m_tradeMode == SYMBOL_TRADE_MODE_SHORTONLY);
     }
  };

#endif // HUBOT_INSTRUMENTPROFILE_MQH
