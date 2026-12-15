//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Confirmations/Conf_Regime.mqh                            |
//| HuBot - part of the PA side (F.3): Efficiency Ratio (ER).         |
//| Part 1: indicator calculations. Part 5 (5.2-5.3) adds scoring.    |
//+------------------------------------------------------------------+
#ifndef HUBOT_CONF_REGIME_MQH
#define HUBOT_CONF_REGIME_MQH

#include <HuBot\Confirmations\IConfirmation.mqh>

//+------------------------------------------------------------------+
//| CHB_Conf_Regime                                                    |
//+------------------------------------------------------------------+
class CHB_Conf_Regime : public CHB_IConfirmation
  {
private:
   CHB_InstrumentProfile *m_prof;
   CHB_StructureEngine  *m_structure;
   CHB_CandleReader     *m_candles;
   CHB_Calibrator   *m_cal;
   CHB_DataManager  *m_data;
   CHB_ParamLibrary *m_lib;
   CHB_Logger       *m_log;
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   CHB_Ring         *m_close[HB_TF_COUNT];
   double            m_er[HB_TF_COUNT];
   int               m_have[HB_TF_COUNT];
   int               m_period[HB_TF_COUNT];

   string TFName(const int t) const
     {
      if(t == 0) return("M5");
      if(t == 1) return("M15");
      return("M30");
     }

public:
   CHB_Conf_Regime()
     {
      m_data = NULL; m_lib = NULL; m_log = NULL; m_cls = HB_CLASS_OTHER; m_cal = NULL;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_close[t] = NULL; m_er[t] = 0.0; m_have[t] = 0; m_period[t] = 10;
        }
     }

   string Name() const { return("Regime"); }

   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log,
             CHB_StructureEngine *structure, CHB_CandleReader *candles)
     {
      m_data = data;
      m_cal  = cal;
      m_prof      = prof;
      m_structure = structure;
      m_candles   = candles;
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
         m_er[t] = 0.0;
         m_have[t] = 0;
         ENUM_TIMEFRAMES tf = (t == 0 ? PERIOD_M5 : (t == 1 ? PERIOD_M15 : PERIOD_M30));
         SHB_Params p = m_lib.Get(m_cls, tf);
         m_period[t] = p.erPeriod;   // 10 (G.1)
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
      //--- ER = |close[0] - close[N]| / sum |close[k-1] - close[k]| over N
      int n = m_period[t];
      m_er[t] = 0.0;
      if(m_close[t].Count() >= n + 1)
        {
         double num = MathAbs(m_close[t].At(0) - m_close[t].At(n));
         double den = 0.0;
         for(int k = 1; k <= n; k++)
            den += MathAbs(m_close[t].At(k - 1) - m_close[t].At(k));
         if(den > 0.0)
            m_er[t] = num / den;      // 0..1; M.0 requires >= 0.6 to trade
        }
      m_have[t] = 1;
     }

   double ER(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_er[t] : 0.0); }

   //--- Part 5 (5.2.5): efficiency ratio by reversal class + trend caution
   bool Evaluate(const int direction, const SHB_Setup &setup, SHB_ConfOutput &out) const override
     {
      HB_ConfReset(out);
      if(m_cal == NULL || m_lib == NULL)
         return(true);
      if(m_have[2] != 1 || !m_cal.Ready(2))
         return(true);                          // NA
      const SHB_Params p = m_lib.Get(m_cls, PERIOD_M30);
      const double erRank = m_cal.RankER(2, m_er[2]);
      if(erRank < 0.0)
         return(true);                          // distribution not built
      double s = 0.0;
      string note = "";
      if(setup.reversalClass == HB_RCLASS_COUNTER_TREND)
        {
         s = 0.5 - HB_Norm(erRank, p.regimeTrendLo, p.regimeTrendHi);
         note = "counter";
        }
      else if(setup.reversalClass == HB_RCLASS_RANGE_FADE)
        {
         s = 0.5 * (1.0 - HB_Norm(erRank, p.regimeRangeLo, p.regimeRangeHi));
         note = "range";
        }
      else if(setup.reversalClass == HB_RCLASS_WITH_TREND)
        {
         s = (erRank < p.regimeLowRank ? -0.2 : 0.0);
         note = "with";
        }
      else
         note = "neutral";
      //--- caution (5.8): clean-trend counter setups; suppressed when the
      //| alignment already cautions (AGAINST / AGAINST_STRONG)
      if(setup.reversalClass == HB_RCLASS_COUNTER_TREND && erRank >= p.regimeCautionRank &&
         (setup.alignment == HB_ALIGN_NEUTRAL || setup.alignment == HB_ALIGN_SUPPORTS))
        {
         out.thresholdAdd = p.indRegimeAdd;     // +5
         out.riskMult     = p.indRegimeRisk;    // 0.75
         note            += " caution";
        }
      out.applicable = true;
      out.score      = s;
      out.note       = note + " erRank=" + DoubleToString(erRank, 2);
      return(true);
     }

   string Describe() const
     {
      string s = Name() + ":";
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(m_have[t] > 0)
            s += " " + TFName(t) + " er=" + DoubleToString(m_er[t], 3)
                 + " n=" + IntegerToString(m_close[t].Count());
      return(s);
     }

   void Deinit()
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(m_close[t] != NULL) { delete m_close[t]; m_close[t] = NULL; }
     }

   ~CHB_Conf_Regime() { Deinit(); }
  };

#endif // HUBOT_CONF_REGIME_MQH
