//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Confirmations/Conf_RelVolume.mqh                         |
//| HuBot - part of the confirmation side (F.3): relative volume.     |
//| Part 1: indicator calculations. Part 5 (5.2, 5.8) adds scoring.   |
//+------------------------------------------------------------------+
#ifndef HUBOT_CONF_RELVOLUME_MQH
#define HUBOT_CONF_RELVOLUME_MQH

#include <HuBot\Confirmations\IConfirmation.mqh>

//+------------------------------------------------------------------+
//| CHB_Conf_RelVolume                                                |
//+------------------------------------------------------------------+
class CHB_Conf_RelVolume : public CHB_IConfirmation
  {
private:
   CHB_DataManager  *m_data;
   CHB_ParamLibrary *m_lib;
   CHB_Logger       *m_log;
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   CHB_Ring         *m_vol[HB_TF_COUNT];
   double            m_volRel[HB_TF_COUNT];
   int               m_have[HB_TF_COUNT];
   int               m_period[HB_TF_COUNT];

   string TFName(const int t) const
     {
      if(t == 0) return("M5");
      if(t == 1) return("M15");
      return("M30");
     }

public:
   CHB_Conf_RelVolume()
     {
      m_data = NULL; m_lib = NULL; m_log = NULL; m_cls = HB_CLASS_OTHER;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_vol[t] = NULL; m_volRel[t] = 0.0; m_have[t] = 0; m_period[t] = 20;
        }
     }

   string Name() const { return("RelVolume"); }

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
         if(m_vol[t] == NULL)
            m_vol[t] = new CHB_Ring();
         m_volRel[t] = 0.0;
         m_have[t] = 0;
         ENUM_TIMEFRAMES tf = (t == 0 ? PERIOD_M5 : (t == 1 ? PERIOD_M15 : PERIOD_M30));
         SHB_Params p = m_lib.Get(m_cls, tf);
         m_period[t] = p.relVolPeriod;   // 20 (G.1)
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
      m_vol[t].Push((double)r[0].tick_volume);
      //--- volRel = newest volume / rolling AVERAGE of the last N (F.3, 5.8)
      m_volRel[t] = 0.0;
      if(m_vol[t].Count() >= m_period[t])
        {
         double avg = m_vol[t].Sum(m_period[t]) / m_period[t];
         if(avg > 0.0)
            m_volRel[t] = m_vol[t].At(0) / avg;
        }
      m_have[t] = 1;
     }

   double VolRel(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_volRel[t] : 0.0); }

   string Describe() const
     {
      string s = Name() + ":";
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(m_have[t] > 0)
            s += " " + TFName(t) + " volRel=" + DoubleToString(m_volRel[t], 2)
                 + " vol=" + DoubleToString(m_vol[t].At(0), 0)
                 + " n=" + IntegerToString(m_vol[t].Count());
      return(s);
     }

   void Deinit()
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(m_vol[t] != NULL) { delete m_vol[t]; m_vol[t] = NULL; }
     }

   ~CHB_Conf_RelVolume() { Deinit(); }
  };

#endif // HUBOT_CONF_RELVOLUME_MQH
