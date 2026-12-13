//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Confirmations/Conf_Squeeze.mqh                           |
//| HuBot - part of the confirmation side (F.3): Bollinger/Keltner    |
//| squeeze and %B (5.6).                                              |
//| Part 1: indicator calculations. Part 5 (5.2) adds the scoring.    |
//+------------------------------------------------------------------+
#ifndef HUBOT_CONF_SQUEEZE_MQH
#define HUBOT_CONF_SQUEEZE_MQH

#include <HuBot\Confirmations\IConfirmation.mqh>

//+------------------------------------------------------------------+
//| CHB_Conf_Squeeze                                                  |
//+------------------------------------------------------------------+
class CHB_Conf_Squeeze : public CHB_IConfirmation
  {
private:
   CHB_DataManager  *m_data;
   CHB_ParamLibrary *m_lib;
   CHB_Logger       *m_log;
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   CHB_Ring         *m_close[HB_TF_COUNT];
   double            m_bbUp[HB_TF_COUNT], m_bbDn[HB_TF_COUNT];
   double            m_kcUp[HB_TF_COUNT], m_kcDn[HB_TF_COUNT];
   double            m_pctB[HB_TF_COUNT];
   double            m_bandwidth[HB_TF_COUNT]; // (bbUp - bbDn) / mid  (F.3: Bollinger bandwidth)
   int               m_squeeze[HB_TF_COUNT];   // 1 = squeeze active
   int               m_have[HB_TF_COUNT];
   //--- parameters per tf
   int               m_bbPeriod[HB_TF_COUNT];
   double            m_bbDev[HB_TF_COUNT];
   int               m_kcPeriod[HB_TF_COUNT];
   double            m_kcMult[HB_TF_COUNT];

   string TFName(const int t) const
     {
      if(t == 0) return("M5");
      if(t == 1) return("M15");
      return("M30");
     }

public:
   CHB_Conf_Squeeze()
     {
      m_data = NULL; m_lib = NULL; m_log = NULL; m_cls = HB_CLASS_OTHER;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_close[t] = NULL;
         m_bbUp[t] = m_bbDn[t] = m_kcUp[t] = m_kcDn[t] = m_pctB[t] = 0.0;
         m_bandwidth[t] = 0.0;
         m_squeeze[t] = 0; m_have[t] = 0;
         m_bbPeriod[t] = 20; m_bbDev[t] = 2.0; m_kcPeriod[t] = 20; m_kcMult[t] = 1.5;
        }
     }

   string Name() const { return("Squeeze"); }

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
         if(m_close[t] == NULL)
            m_close[t] = new CHB_Ring();
         ENUM_TIMEFRAMES tf = (t == 0 ? PERIOD_M5 : (t == 1 ? PERIOD_M15 : PERIOD_M30));
         SHB_Params p = m_lib.Get(m_cls, tf);
         m_bbPeriod[t] = p.bbPeriod;   // 20
         m_bbDev[t]    = p.bbDev;      // 2.0
         m_kcPeriod[t] = p.kcPeriod;   // 20
         m_kcMult[t]   = p.kcMult;     // 1.5
         m_bbUp[t] = m_bbDn[t] = m_kcUp[t] = m_kcDn[t] = m_pctB[t] = 0.0;
         m_bandwidth[t] = 0.0;
         m_squeeze[t] = 0;
         m_have[t] = 0;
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
      m_close[t].Push(r[0].close);

      int n = m_bbPeriod[t];
      if(m_close[t].Count() < n)
        {
         m_have[t] = 1;
         return;   // not enough bars yet for bands
        }
      //--- Bollinger: SMA(n) +/- dev * population sd(n)
      double sma = m_close[t].Sum(n) / n;
      double sd  = m_close[t].StdDev(n);
      m_bbUp[t] = sma + m_bbDev[t] * sd;
      m_bbDn[t] = sma - m_bbDev[t] * sd;
      //--- Keltener: SMA(n) +/- mult * ATR(14)
      double atr[];
      if(!m_data.GetBuffer(HB_BUF_ATR14, tf, 1, 1, atr))
        {
         m_have[t] = 1;
         return;
        }
      m_kcUp[t] = sma + m_kcMult[t] * atr[0];
      m_kcDn[t] = sma - m_kcMult[t] * atr[0];
      //--- squeeze when the Bollinger bands sit inside the Keltener channel
      m_squeeze[t] = (m_bbUp[t] <= m_kcUp[t] && m_bbDn[t] >= m_kcDn[t]) ? 1 : 0;
      //--- %B of the newest close
      double width = m_bbUp[t] - m_bbDn[t];
      m_pctB[t] = (width > 0.0) ? (r[0].close - m_bbDn[t]) / width : 0.5;
      //--- Bollinger bandwidth (F.3): normalized band width
      m_bandwidth[t] = (MathAbs(sma) > 0.0) ? width / sma : 0.0;
      m_have[t] = 1;
     }

   bool   InSqueeze(const int t) const { return(t >= 0 && t < HB_TF_COUNT && m_squeeze[t] == 1); }
   double PctB(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_pctB[t] : 0.5); }
   double Bandwidth(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_bandwidth[t] : 0.0); }
   double BbUp(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_bbUp[t] : 0.0); }
   double BbDn(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_bbDn[t] : 0.0); }
   double KcUp(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_kcUp[t] : 0.0); }
   double KcDn(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_kcDn[t] : 0.0); }

   string Describe() const
     {
      string s = Name() + ":";
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(m_have[t] > 0 && m_close[t].Count() >= m_bbPeriod[t])
            s += " " + TFName(t) + " %B=" + DoubleToString(m_pctB[t], 2)
                 + " bw=" + DoubleToString(m_bandwidth[t], 4)
                 + " squeeze=" + (m_squeeze[t] == 1 ? "Y" : "n")
                 + " bb=[" + DoubleToString(m_bbDn[t], 5) + ".." + DoubleToString(m_bbUp[t], 5) + "]"
                 + " kc=[" + DoubleToString(m_kcDn[t], 5) + ".." + DoubleToString(m_kcUp[t], 5) + "]";
      return(s);
     }

   void Deinit()
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(m_close[t] != NULL) { delete m_close[t]; m_close[t] = NULL; }
     }

   ~CHB_Conf_Squeeze() { Deinit(); }
  };

#endif // HUBOT_CONF_SQUEEZE_MQH
