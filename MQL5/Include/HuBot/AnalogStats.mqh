//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/AnalogStats.mqh                                |
//| HuBot - Part 6 (6.2): analog statistics - the evidence base.      |
//| Samples on every CONFIRMED setup (replay = historical, measured   |
//| forward in history; live = pending, advanced on each closed M5).   |
//| Query answers: how often did similar setups reach a favorable     |
//| move of D before an adverse move of S, and how fast (D65).        |
//| Never sends or modifies an order; no look-ahead (pending samples  |
//| are never used).                                                  |
//+------------------------------------------------------------------+
#ifndef HUBOT_ANALOGSTATS_MQH
#define HUBOT_ANALOGSTATS_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Calibrator.mqh>

//+------------------------------------------------------------------+
//| CHB_AnalogStats                                                   |
//+------------------------------------------------------------------+
class CHB_AnalogStats
  {
private:
   CHB_DataManager        *m_data;
   CHB_InstrumentProfile  *m_prof;
   CHB_ParamLibrary       *m_lib;
   CHB_Calibrator         *m_cal;
   CHB_Logger             *m_log;
   SHB_AnalogSample        m_ring[];     // ring of AnalogMaxSamples
   int                     m_head;       // registrations, monotonic; slot = head % max
   int                     m_max;        // AnalogMaxSamples
   long                    m_tfSec;      // PeriodSeconds(M5)
   SHB_Params              m_p;          // static baselines (6.12)
   string                  m_path;       // analogs_<symbol>.dat (6.2.2)
   bool                    m_fileOn;     // no file I/O in the tester (M)

   //--- stored sample count (capped at m_max) -------------------------
   int Stored() const
     {
      return((int)MathMin((double)m_head, (double)m_max));
     }
   //--- slot of the newestIdx-th newest sample (0 = newest) -----------
   int SlotOf(const int newestIdx) const
     {
      return((int)(((m_head - 1 - newestIdx) % m_max + m_max) % m_max));
     }
   //--- measuring unit: L15 = median M15 leg --------------------------
   double L15() const
     {
      return(m_cal != NULL ? m_cal.MedLegAmp(1) : 0.0);
     }
   //--- price per M5 bar = median M15 leg speed / 3 (6.7) -------------
   double SpeedM5() const
     {
      if(m_cal == NULL)
         return(0.0);
      double sp = m_cal.MedLegSpeed(1) / 3.0;
      if(sp > 1e-12)
         return(sp);
      double l15 = L15();
      double dur = m_cal.MedLegDur(1) * 3.0;      // M15 bars -> M5 bars
      return(dur > 0.0 ? l15 / dur : 0.0);
     }
   //--- nearest-rank quantile of a copy of vals -----------------------
   double Quantile(const double &vals[], const int n, const double q) const
     {
      if(n <= 0)
         return(0.0);
      double tmp[];
      ArrayResize(tmp, n);
      for(int i = 0; i < n; i++)
         tmp[i] = vals[i];
      ArraySort(tmp);
      int idx = (int)MathCeil(q * (double)n) - 1;
      if(idx < 0)
         idx = 0;
      if(idx >= n)
         idx = n - 1;
      return(tmp[idx]);
     }
   //--- similarity predicate (6.2.3 back-off levels) ------------------
   bool Matches(const SHB_AnalogSample &s, const SHB_Setup &setup, const int level) const
     {
      if(s.pending)
         return(false);
      if(level <= 1)
         return(s.reversalClass == setup.reversalClass
                && s.locationQuality == setup.locationQuality);
      if(level == 2)
         return(s.reversalClass == setup.reversalClass);
      return(true);                             // level 3: all finalized
     }
   //--- one closed bar of a sample window (6.2.1, adverse first) ------
   void MeasureBar(SHB_AnalogSample &s, const int idx,
                   const double high, const double low, const double l15) const
     {
      if(l15 <= 0.0)
         return;
      const double dir = (double)s.direction;
      const double fav = (dir > 0.0) ? (high - s.refEntry) / l15
                                     : (s.refEntry - low) / l15;
      const double adv = (dir > 0.0) ? (s.refEntry - low) / l15
                                     : (high - s.refEntry) / l15;
      if(adv > s.maeLegs)
         s.maeLegs = adv;
      //--- adverse counted first on a bar that reaches both (6.2.1)
      for(int g = 0; g < 7; g++)
         if(adv >= m_p.advGrid[g] && s.advPass[g] < 0)
            s.advPass[g] = idx;
      if(fav > s.mfeLegs)
         s.mfeLegs = fav;
      for(int g = 0; g < 8; g++)
         if(fav >= m_p.favGrid[g] && s.favPass[g] < 0)
            s.favPass[g] = idx;
     }
   //--- measure the already-closed bars after confirmTime (history) --
   //|  returns with pending=false only when the full window is covered
   void ForwardScan(SHB_AnalogSample &s)
     {
      int sh = iBarShift(m_prof.Symbol(), PERIOD_M5, s.confirmTime, false);
      if(sh <= 0)
         return;                                // confirm bar is the newest closed one
      //--- bars after the confirm bar = shifts sh-1 .. 0, so up to sh of them
      int k = (int)MathMin((double)m_p.analogWindowBars, (double)sh);
      if(k <= 0)
         return;
      MqlRates r[];
      //--- copies shifts (sh-k) .. (sh-1): r[0] oldest of the range,
      //|  r[k-1] = first window bar (chronological idx 0)
      if(!m_data.GetRates(PERIOD_M5, sh - k, k, r))
         return;
      const double l15 = L15();
      if(l15 <= 0.0)
         return;
      for(int w = 0; w < k; w++)
        {
         const int ai = k - 1 - w;              // chronological order
         MeasureBar(s, w, r[ai].high, r[ai].low, l15);
        }
      if(k >= m_p.analogWindowBars)
         s.pending = false;
     }
   //--- serialization shared by StateStore and analogs_<sym>.dat -----
   bool WriteAll(const int h) const
     {
      if(h == INVALID_HANDLE)
         return(false);
      FileWriteString(h, "analog.version=1\n");
      const int n = Stored();
      FileWriteString(h, "analog.count=" + IntegerToString(n) + "\n");
      for(int i = n - 1; i >= 0; i--)           // oldest first (ring-safe)
        {
         const SHB_AnalogSample s = m_ring[SlotOf(i)];   // copy: no element refs
         string line = IntegerToString((long)s.confirmTime) + ","
                       + IntegerToString(s.direction) + ","
                       + IntegerToString((int)s.reversalClass) + ","
                       + IntegerToString((int)s.locationQuality) + ","
                       + IntegerToString((int)s.tier) + ","
                       + DoubleToString(s.refEntry, 10) + ","
                       + DoubleToString(s.extreme, 10) + ","
                       + IntegerToString(s.historical ? 1 : 0) + ","
                       + IntegerToString(s.pending ? 1 : 0) + ","
                       + DoubleToString(s.mfeLegs, 8) + ","
                       + DoubleToString(s.maeLegs, 8);
         for(int g = 0; g < 8; g++)
            line += "," + IntegerToString(s.favPass[g]);
         for(int g = 0; g < 7; g++)
            line += "," + IntegerToString(s.advPass[g]);
         FileWriteString(h, "analog.s=" + line + "\n");
        }
      FileWriteString(h, "analog.end=1\n");
      return(true);
     }
   void ReadAll(const int h)
     {
      if(h == INVALID_HANDLE)
         return;
      m_head = 0;
      while(!FileIsEnding(h))
        {
         string line = FileReadString(h);
         if(StringLen(line) == 0)
            continue;
         if(StringFind(line, "analog.s=") != 0)
            continue;                           // ignore other modules' keys
         string cells[];
         string payload = StringSubstr(line, 9);
         int nc = StringSplit(payload, ',', cells);
         if(nc < 26)                           // 11 scalars + 8 fav + 7 adv
            continue;
         SHB_AnalogSample s;
         s.confirmTime     = (datetime)StringToInteger(cells[0]);
         s.direction       = (int)StringToInteger(cells[1]);
         s.reversalClass   = (ENUM_HB_REVERSAL_CLASS)StringToInteger(cells[2]);
         s.locationQuality = (ENUM_HB_LOC_QUALITY)StringToInteger(cells[3]);
         s.tier            = (ENUM_HB_TIER)StringToInteger(cells[4]);
         s.refEntry        = StringToDouble(cells[5]);
         s.extreme         = StringToDouble(cells[6]);
         s.historical      = StringToInteger(cells[7]) != 0;
         s.pending         = StringToInteger(cells[8]) != 0;
         s.mfeLegs         = StringToDouble(cells[9]);
         s.maeLegs         = StringToDouble(cells[10]);
         for(int g = 0; g < 8; g++)
            s.favPass[g] = (int)StringToInteger(cells[11 + g]);
         for(int g = 0; g < 7; g++)
            s.advPass[g] = (int)StringToInteger(cells[19 + g]);
         const int slot = m_head % m_max;       // oldest->newest: wrap keeps newest
         m_ring[slot] = s;
         m_head++;
        }
     }

public:
   CHB_AnalogStats()
     {
      m_data = NULL; m_prof = NULL; m_lib = NULL; m_cal = NULL; m_log = NULL;
      m_head = 0; m_max = 2000; m_tfSec = 300; m_fileOn = false;
     }
   ~CHB_AnalogStats() { ArrayFree(m_ring); }

   //+---------------------------------------------------------------+
   //| Init (6.11): exact signature                                   |
   //+---------------------------------------------------------------+
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *profile, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log)
     {
      m_data = data; m_prof = profile; m_lib = lib; m_cal = cal; m_log = log;
      if(m_data == NULL || m_prof == NULL || m_lib == NULL || m_cal == NULL)
         return(false);
      m_p      = m_lib.Get(m_prof.Class(), PERIOD_M5);
      m_max    = (m_p.analogMaxSamples > 0 ? m_p.analogMaxSamples : 2000);
      m_tfSec  = PeriodSeconds(PERIOD_M5);
      m_path   = HB_FILES_DIR + "analogs_" + HB_SanitizeName(m_prof.Symbol()) + ".dat";
      m_fileOn = !MQLInfoInteger(MQL_TESTER);   // clean, reproducible tester runs (M)
      ArrayResize(m_ring, m_max);
      for(int i = 0; i < m_max; i++)
        {
         m_ring[i].confirmTime = 0;
         m_ring[i].pending     = false;
         for(int g = 0; g < 8; g++) m_ring[i].favPass[g] = -1;
         for(int g = 0; g < 7; g++) m_ring[i].advPass[g] = -1;
        }
      m_head = 0;
      LoadFile();                               // 6.2.2: analogs_<symbol>.dat
      if(m_log != NULL)
         m_log.Debug("AnalogStats: ready max=" + IntegerToString(m_max)
                     + " loaded=" + IntegerToString(Stored())
                     + (m_fileOn ? "" : " (tester: no file)"));
      return(true);
     }

   //+---------------------------------------------------------------+
   //| register a CONFIRMED setup (6.2.2): replay and live            |
   //+---------------------------------------------------------------+
   void RegisterConfirmed(const SHB_Setup &setup, const double refEntry, const bool historical)
     {
      if(m_head < 0 || ArraySize(m_ring) < m_max)
         return;
      //--- de-duplicate by (confirmTime, direction) - 6.2.2 restart rule
      const int n = Stored();
      for(int i = 0; i < n; i++)
        {
         const SHB_AnalogSample e = m_ring[SlotOf(i)];   // copy: no element refs
         if(e.confirmTime == setup.confirmTime && e.direction == setup.direction)
            return;
        }
      SHB_AnalogSample s;
      s.confirmTime     = setup.confirmTime;
      s.direction       = setup.direction;
      s.reversalClass   = setup.reversalClass;
      s.locationQuality = setup.locationQuality;
      s.tier            = setup.tier;
      s.refEntry        = refEntry;
      s.extreme         = setup.candidateExtreme;
      s.historical      = historical;
      s.pending         = true;
      s.mfeLegs         = 0.0;
      s.maeLegs         = 0.0;
      for(int g = 0; g < 8; g++) s.favPass[g] = -1;
      for(int g = 0; g < 7; g++) s.advPass[g] = -1;
      //--- measure what already exists (no-op for a live confirm);
      //|  a historical sample whose window runs past the available
      //|  bars stays pending and continues on the following bars
      ForwardScan(s);
      const int slot = m_head % m_max;         // ring full: evicts the oldest
      m_ring[slot] = s;
      m_head++;
      if(m_log != NULL)
         m_log.Debug("ANALOG registered " + TimeToString(s.confirmTime, TIME_DATE|TIME_SECONDS)
                     + " dir=" + IntegerToString(s.direction)
                     + (historical ? " hist" : " live")
                     + (s.pending ? " pending" : " finalized")
                     + " n=" + IntegerToString(Stored()));
     }

   //+---------------------------------------------------------------+
   //| M5: advance pending samples on a closed bar (no look-ahead)    |
   //+---------------------------------------------------------------+
   void OnNewBar(const ENUM_TIMEFRAMES tf)
     {
      if(tf != PERIOD_M5 || m_head <= 0)
         return;
      MqlRates r[];
      if(!m_data.GetRates(PERIOD_M5, 1, 1, r))
         return;
      const datetime t = r[0].time;            // newest closed bar
      const double l15 = L15();
      const int n = Stored();
      for(int i = 0; i < n; i++)
        {
         const int slot = SlotOf(i);
         if(!m_ring[slot].pending || m_ring[slot].confirmTime == 0)
            continue;
         if(t <= m_ring[slot].confirmTime)
            continue;                          // window starts on the next bar
         const long bars = (long)((t - m_ring[slot].confirmTime) / m_tfSec);
         const int idx = (int)bars - 1;        // 0 = first bar after confirm
         if(idx < 0)
            continue;
         if(idx >= m_p.analogWindowBars)
           {
            m_ring[slot].pending = false;      // window closed without this bar
            continue;
           }
         SHB_AnalogSample s = m_ring[slot];    // local copy (no element refs)
         MeasureBar(s, idx, r[0].high, r[0].low, l15);
         if(idx >= m_p.analogWindowBars - 1)
            s.pending = false;                 // last window bar processed
         m_ring[slot] = s;                     // write back
        }
     }

   //+---------------------------------------------------------------+
   //| the query (6.2.3)                                               |
   //+---------------------------------------------------------------+
   SHB_AnalogQuery Query(const SHB_Setup &setup, const double dLegs, const double sLegs)
     {
      SHB_AnalogQuery q;
      q.n = 0; q.level = 4; q.p = 0.0; q.pEmp = 0.0;
      q.capLegs65 = m_p.priorMfeCapLegs; q.durationBars = m_p.minDurationBars;
      q.coldStart = true;
      if(m_head <= 0)
        {
         //--- prior only: p = S/(D+S) + PriorEdge (cold start)
         const double dd = MathMax(dLegs, 1e-9), ss = MathMax(sLegs, 1e-9);
         q.p = q.pEmp = ss / (dd + ss) + m_p.priorEdge;
         return(q);
        }
      //--- conservative grid rounding: D up, S down (6.2.3) ----------
      int dIdx = 7;
      for(int g = 0; g < 8; g++)
         if(dLegs <= m_p.favGrid[g]) { dIdx = g; break; }
      int sIdx = 0;
      for(int g = 6; g >= 0; g--)
         if(sLegs >= m_p.advGrid[g]) { sIdx = g; break; }
      if(sLegs < m_p.advGrid[0])
         sIdx = 0;                             // smallest ADV level
      //--- back-off: L1 (class+lq) -> L2 (class) -> L3 (all) -> L4 ---
      int level = 4;
      const int total = Stored();
      int counts[4];
      for(int L = 1; L <= 3; L++)
        {
         int c = 0;
         for(int i = 0; i < total; i++)
            if(Matches(m_ring[SlotOf(i)], setup, L))
               c++;
         counts[L] = c;
         if(c >= m_p.analogMinN) { level = L; break; }
        }
      q.level = level;
      if(level >= 4)
        {
         //--- no data at any level: prior only (6.2.3 cold start)
         const double dd = m_p.favGrid[dIdx], ss = m_p.advGrid[sIdx];
         q.n = 0;
         q.p = q.pEmp = ss / (dd + ss) + m_p.priorEdge;
         q.coldStart = true;
         q.capLegs65 = m_p.priorMfeCapLegs;
         q.durationBars = ClampDur(FallbackDur(dLegs > 0.0 ? dLegs : m_p.favGrid[dIdx]));
         return(q);
        }
      //--- gather the chosen level's finalized samples ----------------
      double mfe[];
      double durReach[];
      int n = 0, wins = 0, nReach = 0;
      ArrayResize(mfe, total);
      ArrayResize(durReach, total);
      for(int i = 0; i < total; i++)
        {
         const SHB_AnalogSample s = m_ring[SlotOf(i)];   // copy: no element refs
         if(!Matches(s, setup, level))
            continue;
         mfe[n] = s.mfeLegs;
         n++;
         const int fp = s.favPass[dIdx];
         const int ap = s.advPass[sIdx];
         if(fp >= 0 && (ap < 0 || fp < ap))    // strict: same-bar tie = adverse
            wins++;
         if(fp >= 0)
           {
            durReach[nReach] = (double)fp;
            nReach++;
           }
        }
      q.n = n;
      //--- empirical odds + shrinkage toward the no-edge prior --------
      const double dFav = m_p.favGrid[dIdx];
      const double sAdv = m_p.advGrid[sIdx];
      const double pPrior = sAdv / (dFav + sAdv) + m_p.priorEdge;
      q.pEmp = (n > 0) ? ((double)wins / (double)n) : pPrior;
      q.p = ((double)n * q.pEmp + m_p.analogPriorWeight * pPrior)
            / ((double)n + m_p.analogPriorWeight);
      //--- reach cap (6.2.3) ------------------------------------------
      //--- distance that at least TargetReachShare of the samples reached
      q.capLegs65 = (n > 0) ? Quantile(mfe, n, 1.0 - m_p.targetReachShare)
                            : m_p.priorMfeCapLegs;
      //--- duration (6.7) ---------------------------------------------
      if(nReach >= 10)
         q.durationBars = ClampDur((int)MathRound(Quantile(durReach, nReach, m_p.durationQuantile)));
      else
         q.durationBars = ClampDur(FallbackDur(dLegs > 0.0 ? dLegs : dFav));
      q.coldStart = (n < m_p.analogMinN);
      return(q);
     }

   //--- 6.7 fallback: ceil(DurationFallbackFactor x D / speedM5) -----
   int FallbackDur(const double dLegs) const
     {
      const double l15 = L15();
      const double sp  = SpeedM5();
      if(sp <= 1e-12 || l15 <= 0.0)
         return(m_p.analogWindowBars);
      const double dPrice = dLegs * l15;
      return((int)MathCeil(m_p.durationFallbackFactor * dPrice / sp));
     }
   int ClampDur(const int d) const
     {
      int lo = m_p.minDurationBars;
      int hi = m_p.analogWindowBars;
      if(hi < lo) hi = lo;
      if(d < lo) return(lo);
      if(d > hi) return(hi);
      return(d);
     }

   int SampleCount(const bool finalizedOnly = true)
     {
      int c = 0;
      const int n = Stored();
      for(int i = 0; i < n; i++)
         if(!finalizedOnly || !m_ring[SlotOf(i)].pending)
            c++;
      return(c);
     }

   //--- persistence: exact interface (6.11) + dedicated file (6.2.2) --
   bool SaveState(const int fileHandle)
     {
      return(WriteAll(fileHandle));
     }
   bool LoadState(const int fileHandle)
     {
      ReadAll(fileHandle);
      return(true);
     }
   bool SaveFile()
     {
      if(!m_fileOn)
         return(true);
      int h = FileOpen(m_path, FILE_WRITE | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
      if(h == INVALID_HANDLE)
        {
         if(m_log != NULL)
            m_log.Error("AnalogStats: cannot write " + m_path);
         return(false);
        }
      const bool ok = WriteAll(h);
      FileClose(h);
      return(ok);
     }
   bool LoadFile()
     {
      if(!m_fileOn)
         return(true);
      int h = FileOpen(m_path, FILE_READ | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
      if(h == INVALID_HANDLE)
         return(true);                          // first run - normal
      ReadAll(h);
      FileClose(h);
      return(true);
     }
  };

#endif // HUBOT_ANALOGSTATS_MQH
