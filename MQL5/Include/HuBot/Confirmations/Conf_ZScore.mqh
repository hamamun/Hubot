//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Confirmations/Conf_ZScore.mqh                            |
//| HuBot - part of the PA side (F.3): residual z-score (Z).          |
//| Part 1: indicator calculations. Part 5 (5.2) adds the scoring.    |
//+------------------------------------------------------------------+
#ifndef HUBOT_CONF_ZSCORE_MQH
#define HUBOT_CONF_ZSCORE_MQH

#include <HuBot\Confirmations\IConfirmation.mqh>

//+------------------------------------------------------------------+
//| CHB_Conf_ZScore                                                   |
//+------------------------------------------------------------------+
class CHB_Conf_ZScore : public CHB_IConfirmation
  {
private:
   CHB_DataManager *m_data;
   CHB_ParamLibrary *m_lib;
   CHB_Logger      *m_log;
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   CHB_Ring        *m_resid[HB_TF_COUNT];
   double           m_z[HB_TF_COUNT];
   int              m_have[HB_TF_COUNT];
   int              m_lookback[HB_TF_COUNT];

   string TFName(const int t) const
     {
      if(t == 0) return("M5");
      if(t == 1) return("M15");
      return("M30");
     }

public:
   CHB_Conf_ZScore()
     {
      m_data = NULL; m_lib = NULL; m_log = NULL; m_cls = HB_CLASS_OTHER;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_resid[t] = NULL; m_z[t] = 0.0; m_have[t] = 0; m_lookback[t] = 50;
        }
     }

   string Name() const { return("ZScore"); }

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
         if(m_resid[t] == NULL)
            m_resid[t] = new CHB_Ring();
         m_z[t] = 0.0;
         m_have[t] = 0;
         ENUM_TIMEFRAMES tf = (t == 0 ? PERIOD_M5 : (t == 1 ? PERIOD_M15 : PERIOD_M30));
         SHB_Params p = m_lib.Get(m_cls, tf);
         m_lookback[t] = p.zLookback;    // 50 (G.1)
        }
      return(m_data != NULL);
     }

   void Update(const ENUM_TIMEFRAMES tf)
     {
      int t = HB_TfIndex(tf);
      if(t < 0 || m_data == NULL)
         return;
      MqlRates r[];
      if(!m_data.GetRates(tf, 1, 1, r))
         return;
      double e[];
      if(!m_data.GetBuffer(HB_BUF_EMA20, tf, 1, 1, e))
         return;
      double resid = r[0].close - e[0];
      m_resid[t].Push(resid);
      //--- z of the newest residual against the population sd of the last N
      m_z[t] = 0.0;
      if(m_resid[t].Count() >= m_lookback[t])
        {
         double sd = m_resid[t].StdDev(m_lookback[t]);
         if(sd > 0.0)
            m_z[t] = resid / sd;
        }
      m_have[t] = 1;
     }

   double Z(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_z[t] : 0.0); }

   //--- library zWeightMult applies to the contribution in Part 5 (5.5);
   //|  the raw value is exposed here.
   double Residual(const int t, const int ago = 0) const
     {
      if(t < 0 || t >= HB_TF_COUNT) return(0.0);
      return(m_resid[t].At(ago));
     }

   string Describe() const
     {
      string s = Name() + ":";
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(m_have[t] > 0)
            s += " " + TFName(t) + " z=" + DoubleToString(m_z[t], 2)
                 + " resid=" + DoubleToString(m_resid[t].At(0), 5)
                 + " n=" + IntegerToString(m_resid[t].Count());
      return(s);
     }

   void Deinit()
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(m_resid[t] != NULL) { delete m_resid[t]; m_resid[t] = NULL; }
     }

   ~CHB_Conf_ZScore() { Deinit(); }
  };

#endif // HUBOT_CONF_ZSCORE_MQH
