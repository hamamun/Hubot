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
   CHB_InstrumentProfile *m_prof;
   CHB_StructureEngine  *m_structure;
   CHB_CandleReader     *m_candles;
   CHB_ParamLibrary *m_lib;
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   CHB_Calibrator  *m_cal;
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
      m_data = NULL; m_log = NULL; m_lib = NULL; m_cls = HB_CLASS_OTHER; m_cal = NULL;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_ema20[t] = NULL; m_ema50[t] = NULL; m_ema200[t] = NULL;
         m_last20[t] = 0.0; m_last50[t] = 0.0; m_last200[t] = 0.0;
         m_have[t] = 0;
        }
     }

   string Name() const { return("EMA"); }

   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log,
             CHB_StructureEngine *structure, CHB_CandleReader *candles)
     {
      m_data = data;
      m_cal  = cal;
      m_prof      = prof;
      m_structure = structure;
      m_candles   = candles;
      m_log  = log;
      m_lib  = lib;
      m_cls  = (prof != NULL ? prof.Class() : HB_CLASS_OTHER);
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

   //--- Part 5 (5.2.2): pullback / reclaim / EMA200 / against-slope
   bool Evaluate(const int direction, const SHB_Setup &setup, SHB_ConfOutput &out) const override
     {
      HB_ConfReset(out);
      if(m_cal == NULL || m_lib == NULL || m_data == NULL)
         return(true);
      if(!m_cal.Ready(0) || !m_cal.Ready(1) || !m_cal.Ready(2))
         return(true);                       // medians/slope ranks not built yet
      if(m_have[1] != 1 || setup.candidateExtremeTime <= 0)
         return(true);                       // NA
      const double d = (direction >= 0 ? 1.0 : -1.0);
      const double ext = setup.candidateExtreme;
      const datetime extT = setup.candidateExtremeTime;
      const SHB_Params p15 = m_lib.Get(m_cls, PERIOD_M15);
      const SHB_Params p30 = m_lib.Get(m_cls, PERIOD_M30);

      //--- pullbackTerm: only WITH_TREND and the M15 stack agrees with d
      double pullback = 0.0;
      MqlRates r15[];
      if(ArrayResize(r15, 120) > 0 && m_data.GetRates(PERIOD_M15, 1, 120, r15))
        {
         const int i15 = HB_BarIndexAt(r15, extT, PERIOD_M15);
         if(setup.reversalClass == HB_RCLASS_WITH_TREND && i15 >= 0)
           {
            double e20[], e50[];
            if(m_data.GetBuffer(HB_BUF_EMA20, PERIOD_M15, i15 + 1, 1, e20) &&
               m_data.GetBuffer(HB_BUF_EMA50, PERIOD_M15, i15 + 1, 2, e50) &&
               ArraySize(e50) >= 2 && ArraySize(e20) >= 1)
              {
               const double e20at = e20[0], e50at = e50[0];
               const bool rising = e50[0] > e50[1];
               const bool stack = (d > 0 ? (e20at > e50at && rising)
                                         : (e20at < e50at && !rising));
               if(stack)
                 {
                  const double med = m_cal.MedLegAmp(1);
                  if(med > 0.0)
                     pullback = 1.0 - HB_Norm(MathAbs(ext - e50at) / med, 0.0, p15.emaPullbackMaxLegs);
                 }
              }
           }
        }

      //--- reclaimTerm: after extT a closed M5 bar closes beyond EMA20(M5) in d,
      //| while the extreme bar itself closed on the other side
      double reclaim = 0.0;
      MqlRates r5[];
      double e5[];
      if(m_data.GetRates(PERIOD_M5, 1, 200, r5) &&
         m_data.GetBuffer(HB_BUF_EMA20, PERIOD_M5, 1, 200, e5))
        {
         const int n5 = (int)MathMin(ArraySize(r5), ArraySize(e5));
         const int i5 = HB_BarIndexAt(r5, extT, PERIOD_M5);
         if(i5 >= 0 && i5 < n5)
           {
            const bool otherSide = ((r5[i5].close - e5[i5]) * d) < 0.0;
            if(otherSide)
              {
               for(int k = i5 - 1; k >= 0; k--)
                  if(((r5[k].close - e5[k]) * d) > 0.0)
                    {
                     reclaim = 1.0;
                     break;
                    }
              }
           }
        }

      //--- ema200Term: the extreme sits at the M30 EMA200 dynamic level
      double ema200 = 0.0;
      bool  e200NA = true;
      MqlRates r30[];
      if(m_data.GetRates(PERIOD_M30, 1, 120, r30))
        {
         const int i30 = HB_BarIndexAt(r30, extT, PERIOD_M30);
         if(i30 >= 0)
           {
            double e200v[];
            if(m_data.GetBuffer(HB_BUF_EMA200, PERIOD_M30, i30 + 1, 1, e200v))
              {
               const double med30 = m_cal.MedLegAmp(2);
               if(med30 > 0.0)
                 {
                  ema200 = 1.0 - HB_Norm(MathAbs(ext - e200v[0]) / med30, 0.0, p30.ema200MaxLegs);
                  e200NA = false;
                 }
              }
           }
        }

      //--- againstTerm: EMA20(M5) sloping against d at/above the 75th percentile
      double against = 0.0;
      if(reclaim == 0.0 && m_ema20[0] != NULL && m_ema20[0].Count() >= 2)
        {
         const double slope = m_ema20[0].At(0) - m_ema20[0].At(1);
         if(slope * d < 0.0 && m_cal.RankSlope(0, MathAbs(slope)) >= p15.emaSlopeRank)
            against = 1.0;
        }

      double s = 0.45 * pullback + 0.35 * reclaim + 0.20 * ema200 - 0.30 * against;
      if(e200NA)
         s = 0.45 * pullback + 0.35 * reclaim - 0.30 * against;   // term NA: dropped (5.15 test 8)
      out.applicable = true;
      out.score      = HB_Clamp(s, -1.0, 1.0);
      out.note       = "p=" + DoubleToString(pullback, 2) + " r=" + DoubleToString(reclaim, 2)
                       + " e=" + DoubleToString(ema200, 2) + " a=" + DoubleToString(against, 2);
      return(true);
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
