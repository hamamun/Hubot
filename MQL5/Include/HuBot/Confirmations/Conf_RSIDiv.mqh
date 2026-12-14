//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Confirmations/Conf_RSIDiv.mqh                            |
//| HuBot - part of the PA side (F.3): RSI(14) + bullish/bearish     |
//| divergence detection (Part 5 formulas 5.7).                       |
//| Part 1: indicator calculations. Part 5 (5.2) adds the scoring.    |
//+------------------------------------------------------------------+
#ifndef HUBOT_CONF_RSIDIV_MQH
#define HUBOT_CONF_RSIDIV_MQH

#include <HuBot\Confirmations\IConfirmation.mqh>

//+------------------------------------------------------------------+
//| CHB_Conf_RSIDiv                                                   |
//+------------------------------------------------------------------+
class CHB_Conf_RSIDiv : public CHB_IConfirmation
  {
private:
   CHB_DataManager *m_data;
   CHB_ParamLibrary *m_lib;
   CHB_Logger      *m_log;
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   CHB_Ring        *m_rsi[HB_TF_COUNT];
   CHB_Ring        *m_close[HB_TF_COUNT];
   double           m_lastRsi[HB_TF_COUNT];
   int              m_have[HB_TF_COUNT];
   int              m_lookback[HB_TF_COUNT];

   string TFName(const int t) const
     {
      if(t == 0) return("M5");
      if(t == 1) return("M15");
      return("M30");
     }

public:
   CHB_Conf_RSIDiv()
     {
      m_data = NULL; m_lib = NULL; m_log = NULL; m_cls = HB_CLASS_OTHER;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_rsi[t] = NULL; m_close[t] = NULL;
         m_lastRsi[t] = 0.0; m_have[t] = 0; m_lookback[t] = 40;
        }
     }

   string Name() const { return("RSIDiv"); }

   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log)
     {
      m_data = data;
      m_lib  = lib;
      m_log  = log;
      if(m_data == NULL || m_lib == NULL)
         return(false);
      if(prof != NULL)
         m_cls = prof.Class();
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         if(m_rsi[t] == NULL)    m_rsi[t]    = new CHB_Ring();
         if(m_close[t] == NULL)  m_close[t]  = new CHB_Ring();
         m_lastRsi[t] = 0.0;
         m_have[t] = 0;
         ENUM_TIMEFRAMES tf = (t == 0 ? PERIOD_M5 : (t == 1 ? PERIOD_M15 : PERIOD_M30));
         SHB_Params p = m_lib.Get(m_cls, tf);
         m_lookback[t] = p.rsiDivLookback;  // 40 / 40 / 30 (G.1)
        }
      return(m_data != NULL);
     }

   void Update(const ENUM_TIMEFRAMES tf)
     {
      int t = HB_TfIndex(tf);
      if(t < 0 || m_data == NULL)
         return;
      double v[];
      if(m_data.GetBuffer(HB_BUF_RSI14, tf, 1, 1, v))
        {
         m_lastRsi[t] = v[0];
         m_rsi[t].Push(v[0]);
        }
      MqlRates r[];
      if(m_data.GetRates(tf, 1, 1, r))
         m_close[t].Push(r[0].close);
      m_have[t] = 1;
     }

   double Rsi(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_lastRsi[t] : 0.0); }
   int    Lookback(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_lookback[t] : 40); }
   CHB_Ring *RsiRing(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_rsi[t] : NULL); }
   CHB_Ring *CloseRing(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_close[t] : NULL); }

   //--- price extreme of the last `bars` bars (Part 5.7 swing logic uses
   //|  these rings; the divergence verdict itself is completed in Part 5)
   double PriceMax(const int t, const int bars) const
     {
      if(t < 0 || t >= HB_TF_COUNT || m_close[t].Count() < 1) return(0.0);
      return(m_close[t].Max(bars));
     }
   double PriceMin(const int t, const int bars) const
     {
      if(t < 0 || t >= HB_TF_COUNT || m_close[t].Count() < 1) return(0.0);
      return(m_close[t].Min(bars));
     }

   string Describe() const
     {
      string s = Name() + ":";
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(m_have[t] > 0)
            s += " " + TFName(t) + " rsi=" + DoubleToString(m_lastRsi[t], 2)
                 + " lookback=" + IntegerToString(m_lookback[t])
                 + " n=" + IntegerToString(m_rsi[t].Count());
      return(s);
     }

   void Deinit()
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         if(m_rsi[t] != NULL)   { delete m_rsi[t];   m_rsi[t] = NULL; }
         if(m_close[t] != NULL) { delete m_close[t]; m_close[t] = NULL; }
        }
     }

   ~CHB_Conf_RSIDiv() { Deinit(); }
  };

#endif // HUBOT_CONF_RSIDIV_MQH
