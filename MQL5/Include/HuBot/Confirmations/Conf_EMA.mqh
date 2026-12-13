//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Confirmations/Conf_EMA.mqh                               |
//| HuBot - part of the PA side (F.3): EMA 20/50 (+200 on M30).       |
//| Part 1: indicator calculations. Part 5 (5.2) adds the scoring.    |
//+------------------------------------------------------------------+
#ifndef HUBOT_CONF_EMA_MQH
#define HUBOT_CONF_EMA_MQH

#include <HuBot\Confirmations\IConfirmation.mqh>

//+------------------------------------------------------------------+
//| CHB_Conf_EMA                                                      |
//+------------------------------------------------------------------+
class CHB_Conf_EMA : public CHB_IConfirmation
  {
private:
   CHB_DataManager *m_data;
   CHB_Logger      *m_log;
   CHB_Ring        *m_ema20[HB_TF_COUNT];
   CHB_Ring        *m_ema50[HB_TF_COUNT];
   CHB_Ring        *m_ema200[HB_TF_COUNT];
   double           m_last20[HB_TF_COUNT];
   double           m_last50[HB_TF_COUNT];
   double           m_last200[HB_TF_COUNT];
   int              m_have[HB_TF_COUNT];

   string TFName(const int t) const
     {
      if(t == 0) return("M5");
      if(t == 1) return("M15");
      return("M30");
     }

public:
   CHB_Conf_EMA()
     {
      m_data = NULL; m_log = NULL;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_ema20[t] = NULL; m_ema50[t] = NULL; m_ema200[t] = NULL;
         m_last20[t] = 0.0; m_last50[t] = 0.0; m_last200[t] = 0.0;
         m_have[t] = 0;
        }
     }

   string Name() const { return("EMA"); }

   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log)
     {
      m_data = data;
      m_log  = log;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         if(m_ema20[t] == NULL)  m_ema20[t]  = new CHB_Ring();
         if(m_ema50[t] == NULL)  m_ema50[t]  = new CHB_Ring();
         if(m_ema200[t] == NULL) m_ema200[t] = new CHB_Ring();
         m_last20[t] = 0.0; m_last50[t] = 0.0; m_last200[t] = 0.0;
         m_have[t] = 0;
        }
      return(m_data != NULL);
     }

   void Update(const ENUM_TIMEFRAMES tf)
     {
      int t = HB_TfIndex(tf);
      if(t < 0 || m_data == NULL)
         return;
      double v[];
      if(m_data.GetBuffer(HB_BUF_EMA20, tf, 1, 1, v))
        {
         m_last20[t] = v[0];
         m_ema20[t].Push(v[0]);
        }
      if(m_data.GetBuffer(HB_BUF_EMA50, tf, 1, 1, v))
        {
         m_last50[t] = v[0];
         m_ema50[t].Push(v[0]);
        }
      // EMA200 exists only on M30 by design (G.1)
      if(m_data.GetBuffer(HB_BUF_EMA200, tf, 1, 1, v))
        {
         m_last200[t] = v[0];
         m_ema200[t].Push(v[0]);
        }
      m_have[t] = 1;
     }

   double Ema20(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_last20[t] : 0.0); }
   double Ema50(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_last50[t] : 0.0); }
   double Ema200(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_last200[t] : 0.0); }

   //--- slope = newest - previous (price units per bar)
   double Slope20(const int t) const
     {
      if(t < 0 || t >= HB_TF_COUNT || m_ema20[t].Count() < 2)
         return(0.0);
      return(m_ema20[t].At(0) - m_ema20[t].At(1));
     }

   double Slope50(const int t) const
     {
      if(t < 0 || t >= HB_TF_COUNT || m_ema50[t].Count() < 2)
         return(0.0);
      return(m_ema50[t].At(0) - m_ema50[t].At(1));
     }

   string Describe() const
     {
      string s = Name() + ":";
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(m_have[t] > 0)
           {
            s += " " + TFName(t) + " e20=" + DoubleToString(m_last20[t], 5)
                 + " s20=" + DoubleToString(Slope20(t), 5)
                 + " e50=" + DoubleToString(m_last50[t], 5)
                 + (t == 2 ? " e200=" + DoubleToString(m_last200[t], 5) : "");
           }
      return(s);
     }

   void Deinit()
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         if(m_ema20[t] != NULL)  { delete m_ema20[t];  m_ema20[t] = NULL; }
         if(m_ema50[t] != NULL)  { delete m_ema50[t];  m_ema50[t] = NULL; }
         if(m_ema200[t] != NULL) { delete m_ema200[t]; m_ema200[t] = NULL; }
        }
     }

   ~CHB_Conf_EMA() { Deinit(); }
  };

#endif // HUBOT_CONF_EMA_MQH
