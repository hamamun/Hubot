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
   CHB_InstrumentProfile *m_prof;
   CHB_StructureEngine  *m_structure;
   CHB_CandleReader     *m_candles;
   CHB_Calibrator  *m_cal;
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
      m_data = NULL; m_lib = NULL; m_log = NULL; m_cls = HB_CLASS_OTHER; m_cal = NULL;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_rsi[t] = NULL; m_close[t] = NULL;
         m_lastRsi[t] = 0.0; m_have[t] = 0; m_lookback[t] = 40;
        }
     }

   string Name() const { return("RSIDiv"); }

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

   //--- Part 5 (5.2.4): divergence of RSI at the extreme vs the prev swing
   bool Evaluate(const int direction, const SHB_Setup &setup, SHB_ConfOutput &out) const override
     {
      HB_ConfReset(out);
      if(m_cal == NULL || m_lib == NULL || m_data == NULL || m_structure == NULL)
         return(true);
      if(setup.candidateExtremeTime <= 0)
         return(true);
      const double d = (direction >= 0 ? 1.0 : -1.0);
      const double ext = setup.candidateExtreme;
      const datetime extT = setup.candidateExtremeTime;
      double rTF[2];
      bool  have[2];
      rTF[0] = rTF[1] = 0.0;
      have[0] = have[1] = false;
      for(int t = 0; t <= 1; t++)
        {
         const ENUM_TIMEFRAMES tf = (t == 0 ? PERIOD_M5 : PERIOD_M15);
         if(!m_cal.Ready(t))
            continue;
         const int lb = m_lookback[t];
         const SHB_Params p = m_lib.Get(m_cls, tf);
         MqlRates r[];
         if(!m_data.GetRates(tf, 1, lb + 8, r))
            continue;
         const int i = HB_BarIndexAt(r, extT, tf);
         if(i < 0)
            continue;                          // extreme bar not closed yet
         //--- nearest confirmed main-layer swing before extT within the lookback
         SHB_Swing sw[];
         const int ns = m_structure.GetSwings(tf, HB_LAYER_MAIN, sw, 64, false);
         int prevIdx = -1, prevSw = -1;
         for(int k = 0; k < ns; k++)
           {
            if(sw[k].time >= extT)
               continue;
            if(d > 0 && sw[k].type != HB_SWING_LOW)
               continue;
            if(d < 0 && sw[k].type != HB_SWING_HIGH)
               continue;
            const int j = HB_BarIndexAt(r, sw[k].time, tf);
            if(j < 0 || j - i > lb)
               continue;
            if(prevIdx < 0 || j < prevIdx)
              {
               prevIdx = j;
               prevSw = k;
              }
           }
         if(prevSw < 0)
            continue;                          // no prev swing: NA
         double a[], b[];
         if(!m_data.GetBuffer(HB_BUF_RSI14, tf, i + 1, 1, a) ||
            !m_data.GetBuffer(HB_BUF_RSI14, tf, prevIdx + 1, 1, b))
            continue;
         const double rd = a[0] - b[0];
         const double zt = m_cal.ZoneThickRef(t);
         const double tol = MathMax(m_cal.MedSpread(t), 0.1 * zt);
         const double dd = d * (ext - sw[prevSw].price);   // + = lower low (buy)
         const double mrd = d * rd;                        // + = momentum with the turn
         const double mn = p.rsiDivMin;                    // 3
         double rr = 0.0;
         if(dd < -tol && mrd >= mn)
            rr = 0.5 + 0.5 * HB_Norm(mrd, 3.0, 12.0);
         else if(MathAbs(dd) <= 0.5 * zt && mrd >= mn)
            rr = 0.8 * (0.5 + 0.5 * HB_Norm(mrd, 3.0, 12.0));
         else if(setup.reversalClass == HB_RCLASS_WITH_TREND && dd > tol && mrd <= -mn)
            rr = 0.6 * (0.5 + 0.5 * HB_Norm(-mrd, 3.0, 12.0));
         else if(dd < -tol && mrd <= -mn)
            rr = -0.3;
         //--- oversold / overbought bonus at the extreme (5.2.4)
         if((d > 0 && a[0] <= 30.0) || (d < 0 && a[0] >= 70.0))
            rr += 0.2;
         rTF[t] = rr;
         have[t] = true;
        }
      if(!have[0] && !have[1])
         return(true);
      double mix;
      if(have[0] && have[1])
         mix = 0.6 * rTF[1] + 0.4 * rTF[0];
      else
         mix = (have[1] ? rTF[1] : rTF[0]);     // one NA: use the other
      out.applicable = true;
      out.score      = HB_Clamp(mix, -0.3, 1.0);
      out.note       = (have[1] ? "M15=" + DoubleToString(rTF[1], 2) : "M15=NA")
                       + (have[0] ? " M5=" + DoubleToString(rTF[0], 2) : " M5=NA");
      return(true);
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
