//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/DataManager.mqh                                          |
//| HuBot - the ONLY module that calls CopyRates / CopyBuffer (E.2).  |
//| Closed-bar access, per-timeframe new-bar detection, history       |
//| checks. Sources: E.2, J.1, F.2, D2 (fixed M5/M15/M30).            |
//+------------------------------------------------------------------+
#ifndef HUBOT_DATAMANAGER_MQH
#define HUBOT_DATAMANAGER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\ParamLibrary.mqh>

//+------------------------------------------------------------------+
//| CHB_DataManager                                                   |
//+------------------------------------------------------------------+
class CHB_DataManager
  {
private:
   string            m_symbol;
   CHB_Logger       *m_log;
   ENUM_TIMEFRAMES   m_tfs[HB_TF_COUNT];      // M5, M15, M30 - chart TF never matters (D2)
   int               m_handles[HB_TF_COUNT][HB_BUF_COUNT];
   datetime          m_lastBar[HB_TF_COUNT];  // for new-bar detection
   bool              m_histOk[HB_TF_COUNT];

   int TfIndex(const ENUM_TIMEFRAMES tf) const
     {
      if(tf == PERIOD_M5)  return(0);
      if(tf == PERIOD_M15) return(1);
      if(tf == PERIOD_M30) return(2);
      return(-1);
     }

public:
   //--- create the built-in handles for the five series x three TFs ---
   bool Init(const string symbol, CHB_Logger *log, const CHB_ParamLibrary *lib,
             const ENUM_HB_INSTRUMENT_CLASS cls)
     {
      m_symbol = symbol;
      m_log    = log;
      m_tfs[0] = PERIOD_M5;
      m_tfs[1] = PERIOD_M15;
      m_tfs[2] = PERIOD_M30;

      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_lastBar[t] = iTime(m_symbol, m_tfs[t], 0);
         m_histOk[t]  = false;
         for(int b = 0; b < HB_BUF_COUNT; b++)
            m_handles[t][b] = INVALID_HANDLE;
        }

      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         ENUM_TIMEFRAMES tf = m_tfs[t];
         SHB_Params p = lib.Get(cls, tf);
         m_handles[t][HB_BUF_ATR14]  = iATR(m_symbol, tf, p.atrPeriod);
         m_handles[t][HB_BUF_EMA20]  = iMA(m_symbol, tf, p.emaFast, 0, MODE_EMA, PRICE_CLOSE);
         m_handles[t][HB_BUF_EMA50]  = iMA(m_symbol, tf, p.emaSlow, 0, MODE_EMA, PRICE_CLOSE);
         m_handles[t][HB_BUF_RSI14]  = iRSI(m_symbol, tf, p.rsiPeriod, PRICE_CLOSE);
         // EMA200 exists only on M30 (G.1); other TFs keep INVALID_HANDLE on purpose
         if(p.emaLong > 0)
            m_handles[t][HB_BUF_EMA200] = iMA(m_symbol, tf, p.emaLong, 0, MODE_EMA, PRICE_CLOSE);
         for(int b = 0; b < HB_BUF_COUNT; b++)
           {
            if(m_handles[t][b] == INVALID_HANDLE && !(b == HB_BUF_EMA200 && t != 2))
              {
               m_log.Error("DataManager: handle creation failed buf=" + IntegerToString(b)
                           + " tf=" + IntegerToString((int)tf));
               return(false);
              }
           }
        }
      m_log.Debug("DataManager: handles ready (ATR/EMA20/EMA50/RSI x M5,M15,M30 + EMA200 M30)");
      return(true);
     }

   void Deinit()
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
         for(int b = 0; b < HB_BUF_COUNT; b++)
            if(m_handles[t][b] != INVALID_HANDLE)
              {
               IndicatorRelease(m_handles[t][b]);
               m_handles[t][b] = INVALID_HANDLE;
              }
     }

   ENUM_TIMEFRAMES Tf(const int idx) const
     {
      if(idx < 0 || idx >= HB_TF_COUNT) return(PERIOD_M5);
      return(m_tfs[idx]);
     }

   //--- history gate (J.1): >= 1000 closed bars and synchronized -----
   bool HistoryCheck()
     {
      bool allOk = true;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         bool sync = SeriesInfoInteger(m_symbol, m_tfs[t], SERIES_SYNCHRONIZED);
         long bars = Bars(m_symbol, m_tfs[t]);
         long closed = bars - 1;   // exclude the forming bar (J.1 counts CLOSED bars)
         m_histOk[t] = (sync && closed >= HB_MIN_HISTORY_BARS);
         if(!m_histOk[t])
            allOk = false;
        }
      return(allOk);
     }

   void LogHistoryState()
     {
      string s = "";
      for(int t = 0; t < HB_TF_COUNT; t++)
         s += (t > 0 ? ", " : "") + EnumToString(m_tfs[t])
              + " bars=" + IntegerToString(Bars(m_symbol, m_tfs[t]))
              + (m_histOk[t] ? " ok" : " WAIT");
      m_log.Info("HISTORY " + s);
     }

   long AvailableBars(const ENUM_TIMEFRAMES tf) const
     {
      return(Bars(m_symbol, tf));
     }

   //--- new-bar detection: true exactly once when a bar opens, i.e.
   //|  the previous bar of that TF has closed (F.2)
   bool IsNewBar(const int tfIdx)
     {
      if(tfIdx < 0 || tfIdx >= HB_TF_COUNT)
         return(false);
      datetime t0 = iTime(m_symbol, m_tfs[tfIdx], 0);
      if(t0 <= 0)
         return(false);
      if(t0 != m_lastBar[tfIdx])
        {
         m_lastBar[tfIdx] = t0;
         return(true);
        }
      return(false);
     }

   //--- prime the detectors so the first tick after attach is quiet ---
   void PrimeBars()
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
         m_lastBar[t] = iTime(m_symbol, m_tfs[t], 0);
     }

   //--- closed-bar candles: out[0] = bar at 'shift' (shift 1 = last CLOSED bar)
   bool GetRates(const ENUM_TIMEFRAMES tf, const int shift, const int count, MqlRates &out[])
     {
      ArraySetAsSeries(out, true);
      int n = CopyRates(m_symbol, tf, shift, count, out);
      return(n == count);
     }

   //--- built-in series: out[0] = value at 'shift' on that TF
   bool GetBuffer(const ENUM_HB_BUF id, const ENUM_TIMEFRAMES tf, const int shift,
                  const int count, double &out[])
     {
      int t = TfIndex(tf);
      if(t < 0 || id < 0 || id >= HB_BUF_COUNT)
         return(false);
      int h = m_handles[t][id];
      if(h == INVALID_HANDLE)
         return(false); // e.g. EMA200 asked on M15/M30 - by design only M30 has it
      ArraySetAsSeries(out, true);
      int n = CopyBuffer(h, 0, shift, count, out);
      return(n == count);
     }
  };

#endif // HUBOT_DATAMANAGER_MQH
