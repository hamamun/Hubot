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
   CHB_InstrumentProfile *m_prof;
   CHB_StructureEngine  *m_structure;
   CHB_CandleReader     *m_candles;
   CHB_Calibrator   *m_cal;
   CHB_DataManager  *m_data;
   CHB_ParamLibrary *m_lib;
   CHB_Logger       *m_log;
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   CHB_Ring         *m_vol[HB_TF_COUNT];
   double            m_volRel[HB_TF_COUNT];
   int               m_have[HB_TF_COUNT];
   int               m_period[HB_TF_COUNT];
   bool              m_volNALogged;   // zero-volume NA logged once (5.15 test 9)

   string TFName(const int t) const
     {
      if(t == 0) return("M5");
      if(t == 1) return("M15");
      return("M30");
     }

public:
   CHB_Conf_RelVolume()
     {
      m_data = NULL; m_lib = NULL; m_log = NULL; m_cls = HB_CLASS_OTHER; m_cal = NULL;
      m_volNALogged = false;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_vol[t] = NULL; m_volRel[t] = 0.0; m_have[t] = 0; m_period[t] = 20;
        }
     }

   string Name() const { return("RelVolume"); }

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
      if(r[0].tick_volume <= 0 && !m_volNALogged)
        {
         if(m_log != NULL)
            m_log.Warn("RelVolume: tick volume is zero/missing - NA (logged once)");
         m_volNALogged = true;
        }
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

   //--- Part 5 (5.2.6): participation around the strongest supporting story
   bool Evaluate(const int direction, const SHB_Setup &setup, SHB_ConfOutput &out) const override
     {
      HB_ConfReset(out);
      if(m_candles == NULL || m_data == NULL || m_cal == NULL || m_lib == NULL)
         return(true);
      //--- zero / missing tick volume on the symbol: NA (logged once in Update)
      MqlRates c0[], c1[];
      if(!m_data.GetRates(PERIOD_M5, 1, 1, c0) || !m_data.GetRates(PERIOD_M15, 1, 1, c1))
         return(true);
      if(c0[0].tick_volume <= 0 || c1[0].tick_volume <= 0)
         return(true);
      //--- strongest supporting story of the setup (5.2.6)
      SHB_Story best;
      best.strength = -1.0;
      best.type = HB_ST_REJECTION;
      best.firstBarTime = 0;
      bool found = false;
      for(int k = 0; k < setup.supportingCount && k < 8; k++)
        {
         SHB_Story st;
         if(m_candles.GetStoryById(setup.supportingStoryIds[k], st))
           {
            if(!found || st.strength > best.strength)
              {
               best = st;
               found = true;
              }
           }
        }
      if(!found)
         return(true);                          // NA: no story
      const bool rej = (best.type == HB_ST_REJECTION || best.type == HB_ST_SWEEP ||
                        best.type == HB_ST_CLIMAX || best.type == HB_ST_ENGULFING ||
                        best.type == HB_ST_STAR || best.type == HB_ST_THREE_BAR ||
                        best.type == HB_ST_INSIDE_FAKEOUT || best.type == HB_ST_TWEEZER);
      const double d = (direction >= 0 ? 1.0 : -1.0);
      const datetime extT = setup.candidateExtremeTime;
      const bool confirmed = (setup.state >= HB_SS_CONFIRMED);
      double sTF[2];
      bool  have[2];
      sTF[0] = sTF[1] = 0.0;
      have[0] = have[1] = false;
      for(int t = 0; t <= 1; t++)
        {
         const ENUM_TIMEFRAMES tf = (t == 0 ? PERIOD_M5 : PERIOD_M15);
         const SHB_Params p = m_lib.Get(m_cls, tf);
         MqlRates r[];
         if(!m_data.GetRates(tf, 1, 300, r))
            continue;
         const int n = ArraySize(r);
         //--- story bar and the 3 bars before it (spike / dry-up terms)
         const int ss = HB_BarIndexAt(r, best.firstBarTime, tf);
         double spike = 0.0, dry = 0.0;
         bool hasSpike = false, hasDry = false;
         if(ss >= 0)
           {
            SHB_Candle cs;
            if(rej && m_candles.GetCandle(tf, ss + 1, cs))
              {
               spike = HB_Norm(cs.volRel, p.relVolSpikeLo, p.relVolSpikeHi);
               hasSpike = true;
              }
            if(ss + 3 < n)
              {
               double sum = 0.0;
               bool okDry = true;
               for(int j = 1; j <= 3; j++)
                 {
                  SHB_Candle cb;
                  if(!m_candles.GetCandle(tf, ss + j + 1, cb))
                    {
                     okDry = false;
                     break;
                    }
                  sum += cb.volRel;
                 }
               if(okDry)
                 {
                  dry = 1.0 - HB_Norm(sum / 3.0, p.relVolDryLo, p.relVolDryHi);
                  hasDry = true;
                 }
              }
           }
         //--- follow: bar that closed beyond confirmLevel; 0 until CONFIRMED
         double follow = 0.0;
         if(confirmed && extT > 0)
           {
            const int ie = HB_BarIndexAt(r, extT, tf);
            if(ie >= 0)
              {
               for(int k = ie; k >= 0; k--)
                  if(((r[k].close - setup.confirmLevel) * d) > 0.0)
                    {
                     SHB_Candle cp;
                     if(m_candles.GetCandle(tf, k + 1, cp))
                        follow = HB_Norm(cp.volRel, p.relVolFollowLo, p.relVolFollowHi);
                     break;
                    }
              }
           }
         //--- pressure: max volRel of momentum candles pushing into the level
         double press = 0.0;
         bool hasPress = false;
         const int ie2 = HB_BarIndexAt(r, extT, tf);
         if(ie2 >= 0 && m_cal.Ready(t))
           {
            const double medBody = m_cal.MedBody(t);
            if(medBody > 0.0)
              {
               double mx = -1.0;
               for(int k = ie2; k < ie2 + 3 && k < n; k++)
                 {
                  SHB_Candle ca;
                  if(!m_candles.GetCandle(tf, k + 1, ca))
                     continue;
                  const bool mom = (d > 0 ? ca.direction == -1 : ca.direction == 1);
                  if(mom && ca.body >= medBody && ca.volRel > mx)
                     mx = ca.volRel;
                 }
               if(mx >= 0.0)
                 {
                  press = HB_Norm(mx, p.relVolPressLo, p.relVolPressHi);
                  hasPress = true;
                 }
              }
           }
         double s = 0.0;
         if(hasSpike) s += p.relVolWSpike * spike;
         if(hasDry)   s += p.relVolWDry * dry;
         s += p.relVolWFollow * follow;
         if(hasPress) s += p.relVolWPressure * press;
         sTF[t] = HB_Clamp(s, -1.0, 1.0);
         have[t] = true;
        }
      if(!have[0] && !have[1])
         return(true);
      //--- NA timeframe = 0 with its weight kept (5.1 principle 4)
      const double mix = 0.5 * (sTF[0] + sTF[1]);
      out.applicable = true;
      out.score      = mix;
      out.note       = (have[1] ? "M15=" + DoubleToString(sTF[1], 2) : "M15=NA")
                       + (have[0] ? " M5=" + DoubleToString(sTF[0], 2) : " M5=NA");
      return(true);
     }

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
