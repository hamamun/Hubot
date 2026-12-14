//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Calibrator.mqh                                           |
//| HuBot - measures the symbol's closed-bar statistics and produces  |
//| calibrated values with clamp + smoothing.                         |
//| Sources: G.2 (statistics, schedule, safety rules), O.6.           |
//| Hard rule: never a look-ahead - closed bars only.                 |
//+------------------------------------------------------------------+
#ifndef HUBOT_CALIBRATOR_MQH
#define HUBOT_CALIBRATOR_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\DataManager.mqh>

//+------------------------------------------------------------------+
//| One sorted distribution (binary-search ranks, O(log n))           |
//+------------------------------------------------------------------+
class CHB_Distribution
  {
private:
   double m_v[];
   int    m_n;
public:
   CHB_Distribution() : m_n(0) {}
   void Set(const double &src[], const int count)
     {
      m_n = count;
      ArrayResize(m_v, m_n);
      for(int i = 0; i < m_n; i++)
         m_v[i] = src[i];
      ArraySort(m_v);
     }
   int Size() const { return(m_n); }
   //--- percentile p (0..100) of the distribution
   double Percentile(const double p) const
     {
      if(m_n <= 0) return(0.0);
      int idx = (int)MathRound(p / 100.0 * (m_n - 1));
      if(idx < 0) idx = 0;
      if(idx >= m_n) idx = m_n - 1;
      return(m_v[idx]);
     }
   //--- median
   double Median() const { return(Percentile(50.0)); }
   //--- rank of x: share of samples <= x (0..1)
   double Rank(const double x) const
     {
      if(m_n <= 0) return(0.0);
      int lo = 0, hi = m_n - 1, ans = 0;
      while(lo <= hi)
        {
         int mid = (lo + hi) / 2;
         if(m_v[mid] <= x) { ans = mid + 1; lo = mid + 1; }
         else hi = mid - 1;
        }
      return((double)ans / (double)m_n);
     }
  };

//+------------------------------------------------------------------+
//| CHB_Calibrator                                                    |
//+------------------------------------------------------------------+
class CHB_Calibrator
  {
private:
   CHB_DataManager      *m_data;
   CHB_ParamLibrary     *m_lib;
   CHB_InstrumentProfile *m_prof;
   CHB_Logger           *m_log;
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   string                m_symbol;

   CHB_Distribution *m_rng[HB_TF_COUNT];
   CHB_Distribution *m_body[HB_TF_COUNT];
   CHB_Distribution *m_wick[HB_TF_COUNT];
   CHB_Distribution *m_bodyRatio[HB_TF_COUNT];  // body/range ratio (G.2 "body ratio")
   CHB_Distribution *m_wickRatio[HB_TF_COUNT];  // wick/range ratio (G.2 "wick ratio")
   CHB_Distribution *m_atr[HB_TF_COUNT];
   CHB_Distribution *m_spread[HB_TF_COUNT];
   CHB_Distribution *m_vol[HB_TF_COUNT];

   SHB_CalValues m_cal[HB_TF_COUNT];
   bool          m_ready[HB_TF_COUNT];
   datetime      m_lastCalib;

   //--- G.2 safety rule 1: a calibrated value moves at most within
   //|  0.5x..2.0x of the library value for that class and timeframe
   double ClampToLib(const string key, const double libVal, const double newVal) const
     {
      double lo = libVal * 0.5, hi = libVal * 2.0;
      if(newVal < lo) return(lo);
      if(newVal > hi) return(hi);
      return(newVal);
     }

   //--- G.2 safety rule 2: at most 15% change per recalibration
   double SmoothStep(const double oldVal, const double newVal) const
     {
      if(oldVal <= 0.0)
         return(newVal);
      double delta = newVal - oldVal;
      double maxStep = oldVal * 0.15;
      if(delta > maxStep)  return(oldVal + maxStep);
      if(delta < -maxStep) return(oldVal - maxStep);
      return(newVal);
     }

   int TfIndex(const ENUM_TIMEFRAMES tf) const
     {
      if(tf == PERIOD_M5)  return(0);
      if(tf == PERIOD_M15) return(1);
      if(tf == PERIOD_M30) return(2);
      return(-1);
     }

public:
   CHB_Calibrator()
     {
      m_data = NULL; m_lib = NULL; m_prof = NULL; m_log = NULL;
      m_cls = HB_CLASS_OTHER;
      m_symbol = "";
      m_lastCalib = 0;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_rng[t] = NULL; m_body[t] = NULL; m_wick[t] = NULL;
         m_bodyRatio[t] = NULL; m_wickRatio[t] = NULL;
         m_atr[t] = NULL; m_spread[t] = NULL; m_vol[t] = NULL;
         m_ready[t] = false;
        }
     }
   ~CHB_Calibrator() { Deinit(); }

   bool Init(CHB_DataManager *data, CHB_ParamLibrary *lib, CHB_InstrumentProfile *prof,
             CHB_Logger *log, const ENUM_HB_INSTRUMENT_CLASS cls, const string symbol)
     {
      m_data  = data;
      m_lib   = lib;
      m_prof  = prof;
      m_log   = log;
      m_cls   = cls;
      m_symbol = symbol;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         if(m_rng[t] == NULL)    m_rng[t]    = new CHB_Distribution();
         if(m_body[t] == NULL)   m_body[t]   = new CHB_Distribution();
         if(m_wick[t] == NULL)   m_wick[t]   = new CHB_Distribution();
         if(m_bodyRatio[t] == NULL) m_bodyRatio[t] = new CHB_Distribution();
         if(m_wickRatio[t] == NULL) m_wickRatio[t] = new CHB_Distribution();
         if(m_atr[t] == NULL)    m_atr[t]    = new CHB_Distribution();
         if(m_spread[t] == NULL) m_spread[t] = new CHB_Distribution();
         if(m_vol[t] == NULL)    m_vol[t]    = new CHB_Distribution();
         m_ready[t] = false;
        }
      return(true);
     }

   void Deinit()
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         if(m_rng[t]    != NULL) { delete m_rng[t];    m_rng[t]    = NULL; }
         if(m_body[t]   != NULL) { delete m_body[t];   m_body[t]   = NULL; }
         if(m_wick[t]   != NULL) { delete m_wick[t];   m_wick[t]   = NULL; }
         if(m_bodyRatio[t] != NULL) { delete m_bodyRatio[t]; m_bodyRatio[t] = NULL; }
         if(m_wickRatio[t] != NULL) { delete m_wickRatio[t]; m_wickRatio[t] = NULL; }
         if(m_atr[t]    != NULL) { delete m_atr[t];    m_atr[t]    = NULL; }
         if(m_spread[t] != NULL) { delete m_spread[t]; m_spread[t] = NULL; }
         if(m_vol[t]    != NULL) { delete m_vol[t];    m_vol[t]    = NULL; }
        }
     }

   bool Ready(const int tfIdx) const
     {
      if(tfIdx < 0 || tfIdx >= HB_TF_COUNT) return(false);
      return(m_ready[tfIdx]);
     }
   bool AllReady() const
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(!m_ready[t]) return(false);
      return(true);
     }
   datetime LastCalibration() const { return(m_lastCalib); }

   //--- log old value, new value and reason for one threshold (G.2 rule 5, test 6)
   void LogThreshold(const string tfName, const string key, const double oldVal,
                     const double newVal, const double libVal, const string reason) const
     {
      double lo = libVal * 0.5, hi = libVal * 2.0;
      bool inClamp = (newVal >= lo && newVal <= hi);
      m_log.Info("THRESHOLD " + tfName + " " + key
                 + " old=" + DoubleToString(oldVal, 3)
                 + " new=" + DoubleToString(newVal, 3)
                 + " lib=" + DoubleToString(libVal, 3)
                 + " clamp=[" + DoubleToString(lo, 3) + ".." + DoubleToString(hi, 3) + "] "
                 + (inClamp ? "OK" : "CLAMPED")
                 + (MathAbs(newVal - oldVal) > MathAbs(oldVal) * 0.15 + 1e-12 ? " smoothed15" : "")
                 + " reason=" + reason);
     }

   //+---------------------------------------------------------------+
   //| Measure one timeframe from CLOSED bars only (shift >= 1).      |
   //+---------------------------------------------------------------+
   bool CalibrateTF(const int tfIdx, const bool initial, const string reason)
     {
      if(tfIdx < 0 || tfIdx >= HB_TF_COUNT)
         return(false);
      ENUM_TIMEFRAMES tf = m_data.Tf(tfIdx);
      SHB_Params p = m_lib.Get(m_cls, tf);

      long avail = m_data.AvailableBars(tf) - 1;   // exclude the forming bar
      if(avail < 50)
        {
         m_log.Warn("Calibrator: not enough closed bars on " + EnumToString(tf)
                    + " (" + IntegerToString(avail) + ") - calibration deferred");
         return(false);
        }
      int want = p.calWindow;
      if(avail < want)
         want = (int)avail;                        // J.1: use the maximum available
      if(want < HB_MIN_HISTORY_BARS)
        {
         m_log.Warn("Calibrator: history below " + IntegerToString(HB_MIN_HISTORY_BARS)
                    + " on " + EnumToString(tf) + " - calibration deferred");
         return(false);
        }

      //--- candles -----------------------------------------------------
      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      if(!m_data.GetRates(tf, 1, want, rates))
        {
         m_log.Error("Calibrator: CopyRates failed on " + EnumToString(tf));
         return(false);
         }
      int n = want;
      double rng[], body[], wick[], vol[], bodyR[], wickR[];
      ArrayResize(rng, n); ArrayResize(body, n); ArrayResize(wick, n); ArrayResize(vol, n);
      ArrayResize(bodyR, n); ArrayResize(wickR, n);
      for(int i = 0; i < n; i++)
        {
         double hi = rates[i].high, lo = rates[i].low;
         double o = rates[i].open, c = rates[i].close;
         rng[i]  = hi - lo;
         body[i] = MathAbs(c - o);
         double upper = hi - MathMax(o, c);
         double lower = MathMin(o, c) - lo;
         wick[i] = MathMax(upper, lower);          // dominant wick length
         vol[i]  = (double)rates[i].tick_volume;
         double rr = (rng[i] > 0.0) ? rng[i] : 1e-12;
         bodyR[i] = body[i] / rr;                  // body/range ratio (G.2)
         wickR[i] = wick[i] / rr;                  // wick/range ratio (G.2)
        }

      //--- ATR series ---------------------------------------------------
      double atr[];
      if(!m_data.GetBuffer(HB_BUF_ATR14, tf, 1, n, atr))
        {
         m_log.Error("Calibrator: ATR buffer unavailable on " + EnumToString(tf));
         return(false);
        }
      // GetBuffer may return fewer bars than requested - trim to atr[] size
      int na = ArraySize(atr);
      if(na < 50)
        {
         m_log.Warn("Calibrator: ATR series too short on " + EnumToString(tf));
         return(false);
        }

      //--- spread distribution READ FROM THE BARS' SPREAD FIELD (G.2), in price units
      double spr[];
      ArrayResize(spr, n);
      double pt = (m_prof != NULL) ? m_prof.Point() : _Point;
      for(int i = 0; i < n; i++)
         spr[i] = (double)rates[i].spread * pt;

      //--- store sorted distributions ----------------------------------
      m_rng[tfIdx].Set(rng, n);
      m_body[tfIdx].Set(body, n);
      m_wick[tfIdx].Set(wick, n);
      m_bodyRatio[tfIdx].Set(bodyR, n);
      m_wickRatio[tfIdx].Set(wickR, n);
      m_vol[tfIdx].Set(vol, n);
      m_spread[tfIdx].Set(spr, n);
      double atrTrim[];
      ArrayResize(atrTrim, na);
      for(int i = 0; i < na; i++) atrTrim[i] = atr[i];
      m_atr[tfIdx].Set(atrTrim, na);

      //--- measured (T) values ------------------------------------------
      SHB_CalValues old;
      old = m_cal[tfIdx];
      m_cal[tfIdx].medRange        = m_rng[tfIdx].Median();
      m_cal[tfIdx].medBody         = m_body[tfIdx].Median();
      m_cal[tfIdx].medWick         = m_wick[tfIdx].Median();
      m_cal[tfIdx].medBodyRatio    = m_bodyRatio[tfIdx].Median();
      m_cal[tfIdx].medWickRatio    = m_wickRatio[tfIdx].Median();
      m_cal[tfIdx].medSpread       = m_spread[tfIdx].Median();
      m_cal[tfIdx].medVolume       = m_vol[tfIdx].Median();
      m_cal[tfIdx].atrMed          = m_atr[tfIdx].Median();
      // ranks are fractions0..1 (library) - Percentile() takes0..100
      m_cal[tfIdx].climaxRange     = m_rng[tfIdx].Percentile(p.climaxRank * 100.0);
      m_cal[tfIdx].spikeRange      = m_rng[tfIdx].Percentile(p.spikeRank * 100.0);
      m_cal[tfIdx].sampleCount     = n;
      m_cal[tfIdx].calWindowUsed   = na;

      //--- thresholds (library values, clamped + smoothed) --------------
      //|  G.1/J: climaxRank 0.97 and spikeRank 0.995 are library thresholds;
      //|  calibration re-states them against the library baseline with the
      //|  clamp result logged (safety rules 1 and 2 of G.2).
      string tfName = EnumToString(tf);
      if(initial)
        {
         m_cal[tfIdx].climaxRank = p.climaxRank;
         m_cal[tfIdx].spikeRank  = p.spikeRank;
        }
      else
        {
         double libCl = p.climaxRank;
         double libSp = p.spikeRank;
         double newCl = SmoothStep(old.climaxRank > 0 ? old.climaxRank : libCl, libCl);
         double newSp = SmoothStep(old.spikeRank  > 0 ? old.spikeRank  : libSp, libSp);
         m_cal[tfIdx].climaxRank = ClampToLib("climaxRank", libCl, newCl);
         m_cal[tfIdx].spikeRank  = ClampToLib("spikeRank",  libSp, newSp);
        }

      //--- log old/new/clamp for every threshold (acceptance test 6) ----
      LogThreshold(tfName, "climaxRank", initial ? p.climaxRank : old.climaxRank,
                   m_cal[tfIdx].climaxRank, p.climaxRank, reason);
      LogThreshold(tfName, "spikeRank", initial ? p.spikeRank : old.spikeRank,
                   m_cal[tfIdx].spikeRank, p.spikeRank, reason);

      //--- log the measured values --------------------------------------
      m_log.Info("CALIBRATE " + tfName + (initial ? " (initial)" : " (daily)")
                 + " reason=" + reason
                 + " samples=" + IntegerToString(n)
                 + " windowUsed=" + IntegerToString(na) + "/" + IntegerToString(p.calWindow)
                 + " medRange=" + DoubleToString(m_cal[tfIdx].medRange, m_prof.Digits())
                 + " medBody=" + DoubleToString(m_cal[tfIdx].medBody, m_prof.Digits())
                 + " medWick=" + DoubleToString(m_cal[tfIdx].medWick, m_prof.Digits())
                 + " medBodyRatio=" + DoubleToString(m_cal[tfIdx].medBodyRatio, 3)
                 + " medWickRatio=" + DoubleToString(m_cal[tfIdx].medWickRatio, 3)
                 + " medSpread=" + DoubleToString(m_cal[tfIdx].medSpread, m_prof.Digits())
                 + " medVolume=" + DoubleToString(m_cal[tfIdx].medVolume, 0)
                 + " atrMed=" + DoubleToString(m_cal[tfIdx].atrMed, m_prof.Digits())
                 + " climaxRange=" + DoubleToString(m_cal[tfIdx].climaxRange, m_prof.Digits())
                 + " spikeRange=" + DoubleToString(m_cal[tfIdx].spikeRange, m_prof.Digits())
                 + " tickSpread=" + IntegerToString((int)SymbolInfoInteger(m_symbol, SYMBOL_SPREAD))
                 + "pts");

      m_ready[tfIdx] = true;
      return(true);
     }

   //--- calibrate all three TFs ---------------------------------------
   bool CalibrateAll(const bool initial, const string reason)
     {
      bool ok = true;
      for(int t = 0; t < HB_TF_COUNT; t++)
         if(!CalibrateTF(t, initial, reason))
            ok = false;
      if(ok)
        {
         m_lastCalib = TimeCurrent();
         if(m_prof != NULL)
            m_prof.RefreshOffset();
        }
      return(ok);
     }

   //--- accessors ------------------------------------------------------
   double MedRange(const int t)   const { return(m_ready[t] ? m_cal[t].medRange : 0.0); }
   double MedBody(const int t)    const { return(m_ready[t] ? m_cal[t].medBody : 0.0); }
   double MedWick(const int t)    const { return(m_ready[t] ? m_cal[t].medWick : 0.0); }
   double MedBodyRatio(const int t) const { return(m_ready[t] ? m_cal[t].medBodyRatio : 0.0); }
   double MedWickRatio(const int t) const { return(m_ready[t] ? m_cal[t].medWickRatio : 0.0); }
   double MedSpread(const int t)  const { return(m_ready[t] ? m_cal[t].medSpread : 0.0); }
   double MedVolume(const int t)  const { return(m_ready[t] ? m_cal[t].medVolume : 0.0); }
   double AtrMed(const int t)     const { return(m_ready[t] ? m_cal[t].atrMed : 0.0); }
   double ClimaxRange(const int t)const { return(m_ready[t] ? m_cal[t].climaxRange : 0.0); }
   double SpikeRange(const int t) const { return(m_ready[t] ? m_cal[t].spikeRange : 0.0); }
   double ClimaxRank(const int t) const { return(m_ready[t] ? m_cal[t].climaxRank : 0.97); }
   double SpikeRank(const int t)  const { return(m_ready[t] ? m_cal[t].spikeRank : 0.995); }
   int    WindowUsed(const int t) const { return(m_ready[t] ? m_cal[t].calWindowUsed : 0); }
   int    SampleCount(const int t)const { return(m_ready[t] ? m_cal[t].sampleCount : 0); }

   double RankRange(const int t, const double v)   const
     { return(t >= 0 && t < HB_TF_COUNT && m_rng[t] != NULL ? m_rng[t].Rank(v) : 0.0); }
   double RankBody(const int t, const double v)    const
     { return(t >= 0 && t < HB_TF_COUNT && m_body[t] != NULL ? m_body[t].Rank(v) : 0.0); }
   double RankWick(const int t, const double v)    const
     { return(t >= 0 && t < HB_TF_COUNT && m_wick[t] != NULL ? m_wick[t].Rank(v) : 0.0); }
   double RankBodyRatio(const int t, const double v) const
     { return(t >= 0 && t < HB_TF_COUNT && m_bodyRatio[t] != NULL ? m_bodyRatio[t].Rank(v) : 0.0); }
   double RankWickRatio(const int t, const double v) const
     { return(t >= 0 && t < HB_TF_COUNT && m_wickRatio[t] != NULL ? m_wickRatio[t].Rank(v) : 0.0); }
   double RankATR(const int t, const double v)     const
     { return(t >= 0 && t < HB_TF_COUNT && m_atr[t] != NULL ? m_atr[t].Rank(v) : 0.0); }
   double RankSpread(const int t, const double v)  const
     { return(t >= 0 && t < HB_TF_COUNT && m_spread[t] != NULL ? m_spread[t].Rank(v) : 0.0); }
   double RankVolume(const int t, const double v)  const
     { return(t >= 0 && t < HB_TF_COUNT && m_vol[t] != NULL ? m_vol[t].Rank(v) : 0.0); }

   //+---------------------------------------------------------------+
   //| State persistence (skeleton): key=value lines per TF.         |
   //| Later Parts append their own keys to the same file (M).       |
   //+---------------------------------------------------------------+
   bool SaveState(const int handle)
     {
      if(handle == INVALID_HANDLE)
         return(false);
      FileWriteString(handle, "cal.version=1\n");
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         string pre = "cal." + IntegerToString(t) + ".";
         FileWriteString(handle, pre + "medRange=" + DoubleToString(m_cal[t].medRange, 10) + "\n");
         FileWriteString(handle, pre + "medBody=" + DoubleToString(m_cal[t].medBody, 10) + "\n");
         FileWriteString(handle, pre + "medWick=" + DoubleToString(m_cal[t].medWick, 10) + "\n");
         FileWriteString(handle, pre + "medBodyRatio=" + DoubleToString(m_cal[t].medBodyRatio, 10) + "\n");
         FileWriteString(handle, pre + "medWickRatio=" + DoubleToString(m_cal[t].medWickRatio, 10) + "\n");
         FileWriteString(handle, pre + "medSpread=" + DoubleToString(m_cal[t].medSpread, 10) + "\n");
         FileWriteString(handle, pre + "medVolume=" + DoubleToString(m_cal[t].medVolume, 4) + "\n");
         FileWriteString(handle, pre + "atrMed=" + DoubleToString(m_cal[t].atrMed, 10) + "\n");
         FileWriteString(handle, pre + "climaxRange=" + DoubleToString(m_cal[t].climaxRange, 10) + "\n");
         FileWriteString(handle, pre + "spikeRange=" + DoubleToString(m_cal[t].spikeRange, 10) + "\n");
         FileWriteString(handle, pre + "climaxRank=" + DoubleToString(m_cal[t].climaxRank, 4) + "\n");
         FileWriteString(handle, pre + "spikeRank=" + DoubleToString(m_cal[t].spikeRank, 4) + "\n");
         FileWriteString(handle, pre + "window=" + IntegerToString(m_cal[t].calWindowUsed) + "\n");
         FileWriteString(handle, pre + "samples=" + IntegerToString(m_cal[t].sampleCount) + "\n");
         FileWriteString(handle, pre + "ready=" + (m_ready[t] ? "1" : "0") + "\n");
        }
      FileFlush(handle);
      return(true);
     }

   //--- returns false only on a real read error; a missing file is ok
   bool LoadState(const int handle, bool &foundFile)
     {
      foundFile = false;
      if(handle == INVALID_HANDLE)
         return(true);
      foundFile = true;
      while(!FileIsEnding(handle))
        {
         string line = FileReadString(handle);
         if(StringLen(line) == 0)
            continue;
         int eq = StringFind(line, "=");
         if(eq <= 0)
            continue;
         string key = StringSubstr(line, 0, eq);
         string val = StringSubstr(line, eq + 1);
         for(int t = 0; t < HB_TF_COUNT; t++)
           {
            string pre = "cal." + IntegerToString(t) + ".";
            if(key == pre + "medRange")     m_cal[t].medRange = StringToDouble(val);
            else if(key == pre + "medBody") m_cal[t].medBody = StringToDouble(val);
            else if(key == pre + "medWick") m_cal[t].medWick = StringToDouble(val);
            else if(key == pre + "medBodyRatio") m_cal[t].medBodyRatio = StringToDouble(val);
            else if(key == pre + "medWickRatio") m_cal[t].medWickRatio = StringToDouble(val);
            else if(key == pre + "medSpread")m_cal[t].medSpread = StringToDouble(val);
            else if(key == pre + "medVolume")m_cal[t].medVolume = StringToDouble(val);
            else if(key == pre + "atrMed")  m_cal[t].atrMed = StringToDouble(val);
            else if(key == pre + "climaxRange") m_cal[t].climaxRange = StringToDouble(val);
            else if(key == pre + "spikeRange")  m_cal[t].spikeRange = StringToDouble(val);
            else if(key == pre + "climaxRank")  m_cal[t].climaxRank = StringToDouble(val);
            else if(key == pre + "spikeRank")   m_cal[t].spikeRank = StringToDouble(val);
            else if(key == pre + "window")      m_cal[t].calWindowUsed = (int)StringToInteger(val);
            else if(key == pre + "samples")     m_cal[t].sampleCount = (int)StringToInteger(val);
            else if(key == pre + "ready")       m_ready[t] = (StringToInteger(val) != 0);
           }
        }
      return(true);
     }
  };

#endif // HUBOT_CALIBRATOR_MQH
