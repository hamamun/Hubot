//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Confirmations/Conf_Volatility.mqh                        |
//| HuBot - part of the PA side (F.3): ATR level, rank and peak.      |
//| Part 1: indicator calculations. Part 5 (5.2) adds the scoring.    |
//+------------------------------------------------------------------+
#ifndef HUBOT_CONF_ATRVOLATILITY_MQH
#define HUBOT_CONF_ATRVOLATILITY_MQH

#include <HuBot\Confirmations\IConfirmation.mqh>

//+------------------------------------------------------------------+
//| CHB_Conf_Volatility                                            |
//+------------------------------------------------------------------+
class CHB_Conf_Volatility : public CHB_IConfirmation
  {
private:
   CHB_DataManager *m_data;
   CHB_Calibrator  *m_cal;
   CHB_Logger      *m_log;
   CHB_Ring        *m_atr[HB_TF_COUNT];
   CHB_Ring        *m_range[HB_TF_COUNT];   // candle range (F.3: percentile of ATR AND range)
   double           m_last[HB_TF_COUNT];
   double           m_lastRange[HB_TF_COUNT];
   int              m_have[HB_TF_COUNT];

public:
   CHB_Conf_Volatility()
     {
      m_data = NULL; m_cal = NULL; m_log = NULL;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_atr[t] = NULL; m_range[t] = NULL;
         m_last[t] = 0.0; m_lastRange[t] = 0.0; m_have[t] = 0;
        }
     }

   string Name() const { return("Volatility"); }

   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log)
     {
      m_data = data;
      m_cal  = cal;
      m_log  = log;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         if(m_atr[t] == NULL)
            m_atr[t] = new CHB_Ring();
         if(m_range[t] == NULL)
            m_range[t] = new CHB_Ring();
         m_last[t] = 0.0;
         m_lastRange[t] = 0.0;
         m_have[t] = 0;
        }
      return(m_data != NULL);
     }

   void Update(const ENUM_TIMEFRAMES tf)
     {
      int t = HB_TfIndex(tf);
      if(t < 0 || m_data == NULL)
         return;
      double a[];
      if(!m_data.GetBuffer(HB_BUF_ATR14, tf, 1, 1, a))
         return;
      m_last[t] = a[0];
      m_atr[t].Push(a[0]);
      //--- candle range of the closed bar (F.3: percentile of ATR and range)
      MqlRates r[];
      if(m_data.GetRates(tf, 1, 1, r))
        {
         m_lastRange[t] = r[0].high - r[0].low;
         m_range[t].Push(m_lastRange[t]);
        }
      m_have[t] = 1;
     }

   double Atr(const int t) const
     {
      if(t < 0 || t >= HB_TF_COUNT) return(0.0);
      return(m_last[t]);
     }

   //--- rank of the current ATR in the symbol's own ATR distribution (T)
   double Rank(const int t) const
     {
      if(t < 0 || t >= HB_TF_COUNT || m_cal == NULL || !m_cal.Ready(t))
         return(-1.0);
      return(m_cal.RankATR(t, m_last[t]));
     }

   //--- ATR peak ratio: newest ATR / max of the last 10 (5.2 volatility)
   double PeakRatio(const int t) const
     {
      if(t < 0 || t >= HB_TF_COUNT || m_atr[t].Count() < 2)
         return(1.0);
      double mx = m_atr[t].Max(10);
      if(mx <= 0.0)
         return(1.0);
      return(m_atr[t].At(0) / mx);
     }

   double Range(const int t) const
     {
      if(t < 0 || t >= HB_TF_COUNT) return(0.0);
      return(m_lastRange[t]);
     }

   //--- rank of the candle range in the symbol's own range distribution (T)
   double RangeRank(const int t) const
     {
      if(t < 0 || t >= HB_TF_COUNT || m_cal == NULL || !m_cal.Ready(t))
         return(-1.0);
      return(m_cal.RankRange(t, m_lastRange[t]));
     }

   string TFName(const int t) const
     {
      if(t == 0) return("M5");
      if(t == 1) return("M15");
      return("M30");
     }

   string Describe() const
     {
      string s = Name() + ":";
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(m_have[t] > 0)
           {
            s += " " + TFName(t) + " atr=" + DoubleToString(m_last[t], 5)
                 + " rank=" + DoubleToString(Rank(t), 3)
                 + " peak=" + DoubleToString(PeakRatio(t), 2)
                 + " range=" + DoubleToString(m_lastRange[t], 5)
                 + " rangeRank=" + DoubleToString(RangeRank(t), 3);
           }
      return(s);
     }

   void Deinit()
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         if(m_atr[t] != NULL)   { delete m_atr[t];   m_atr[t] = NULL; }
         if(m_range[t] != NULL) { delete m_range[t]; m_range[t] = NULL; }
        }
     }

   ~CHB_Conf_Volatility() { Deinit(); }
  };

#endif // HUBOT_CONF_ATRVOLATILITY_MQH
