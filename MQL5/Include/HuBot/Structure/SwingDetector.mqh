//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Structure/SwingDetector.mqh                   |
//| HuBot Part 2: raw pivots, significance filter, supersede, sweep   |
//| flags and legs (sections 2.3; decisions D23, D25).               |
//|                                                                  |
//| No repaint (D23): a pivot candidate is evaluated EXACTLY once,   |
//| R closed bars after its bar, through the shared HB_IsRawPivot*   |
//| rule - the same helper the Calibrator's raw-leg scan uses, so    |
//| warm-up and live can never disagree (acceptance test 2).         |
//+------------------------------------------------------------------+
#ifndef HUBOT_SWINGDETECTOR_MQH
#define HUBOT_SWINGDETECTOR_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>

//+------------------------------------------------------------------+
//| CHB_SwingDetector - one instance owns all timeframes and layers. |
//+------------------------------------------------------------------+
class CHB_SwingDetector
  {
private:
   CHB_DataManager       *m_data;
   CHB_InstrumentProfile *m_prof;
   CHB_ParamLibrary      *m_lib;
   CHB_Calibrator        *m_cal;
   CHB_Logger            *m_log;

   //--- fixed pools (2.11: pre-allocated and capped): MAIN covers three
   //|  timeframes, MINOR exists on M5 only. Structs are plain values.
   SHB_Swing m_sw[HB_TF_COUNT * HB_MAX_SWINGS_MAIN + HB_MAX_SWINGS_MINOR];
   int       m_swN[HB_TF_COUNT * 2];
   SHB_Leg   m_legs[HB_TF_COUNT * HB_MAX_LEGS + HB_MAX_LEGS];
   int       m_legN[HB_TF_COUNT * 2];
   int       m_nextId;

   int Slot(const int tfIdx, const ENUM_HB_LAYER layer) const
     { return(layer == HB_LAYER_MAIN ? tfIdx : HB_TF_COUNT + tfIdx); }
   int SwBase(const int tfIdx, const ENUM_HB_LAYER layer) const
     { return(layer == HB_LAYER_MAIN ? tfIdx * HB_MAX_SWINGS_MAIN
                                     : HB_TF_COUNT * HB_MAX_SWINGS_MAIN + tfIdx * HB_MAX_SWINGS_MINOR); }
   int LegBase(const int tfIdx, const ENUM_HB_LAYER layer) const
     { return(layer == HB_LAYER_MAIN ? tfIdx * HB_MAX_LEGS
                                     : HB_TF_COUNT * HB_MAX_LEGS + tfIdx * HB_MAX_LEGS); }

   //--- SwingMinAmplitude (2.3.3): max(P(pct) of the calibrated raw-leg
   //|  amplitude distribution, SwingSpreadFloorMult x median spread)
   double SwingMinAmplitude(const int tfIdx, const ENUM_HB_LAYER layer) const
     {
      SHB_Params p = m_lib.Get(m_prof.Class(), m_data.Tf(tfIdx));
      double pct = (layer == HB_LAYER_MINOR) ? (double)p.swingAmpPctMinor
                                             : (double)p.swingAmpPctMain;
      double fromDist = m_cal.LegAmpPercentile(tfIdx, pct);
      double floor    = p.swingSpreadFloorMult * m_cal.MedSpread(tfIdx);
      return(MathMax(fromDist, floor));
     }

   //--- efficiency of a leg = |close_end - close_start| / sum(|close deltas|)
   double LegEfficiency(const ENUM_TIMEFRAMES tf, const int endShift, const int bars) const
     {
      if(bars <= 0)
         return(0.0);
      MqlRates cl[];
      if(!m_data.GetRates(tf, endShift, bars + 1, cl) || ArraySize(cl) < bars + 1)
         return(0.5);   // history edge: neutral value, never look-ahead
      double sum = 0.0;
      for(int i = 1; i <= bars; i++)
         sum += MathAbs(cl[i].close - cl[i - 1].close);
      double net = MathAbs(cl[0].close - cl[bars].close);
      if(sum <= 0.0)
         return(0.0);
      return(HB_Clamp01(net / sum));
     }

   //--- append an accepted swing plus its leg from the previous one ----
   void Accept(const int tfIdx, const ENUM_HB_LAYER layer, const ENUM_TIMEFRAMES tf,
               const ENUM_HB_SWING_TYPE typ, const double px, const double body,
               const datetime tPivot, const datetime tConfirmed,
               const int endShift)
     {
      int slot  = Slot(tfIdx, layer);
      int base  = SwBase(tfIdx, layer);
      int n     = m_swN[slot];
      if(n >= (layer == HB_LAYER_MAIN ? HB_MAX_SWINGS_MAIN : HB_MAX_SWINGS_MINOR))
        {
         m_log.Debug("SwingDetector: swing cap reached slot=" + IntegerToString(slot)
                     + " - oldest swing drops out of the query window");
         return;   // hard cap: history kept in ZoneBuilder-independent form
        }
      int prev = (n > 0) ? base + n - 1 : -1;
      SHB_Swing s;
      s.id              = m_nextId++;
      s.tf              = tf;
      s.layer           = layer;
      s.type            = typ;
      s.status          = HB_SWING_CONFIRMED;
      s.time            = tPivot;
      s.confirmedTime   = tConfirmed;
      s.price           = px;
      s.bodyEdge        = body;
      s.amplitudeFromPrev = (prev >= 0) ? MathAbs(px - m_sw[prev].price) : 0.0;
      s.barsFromPrev    = (prev >= 0)
                          ? (int)MathRound((double)(tPivot - m_sw[prev].time)
                                           / (double)PeriodSeconds(tf)) : 0;
      s.swept           = false;
      s.sweptByClose    = false;
      s.sweptTime       = 0;
      m_sw[base + n]    = s;
      m_swN[slot]       = n + 1;

      //--- leg from the previous accepted swing (2.3.6) ---------------
      if(prev >= 0)
        {
         SHB_Leg leg;
         leg.startSwingId = m_sw[prev].id;
         leg.endSwingId   = s.id;
         leg.direction    = (s.type == HB_SWING_HIGH) ? 1 : -1;
         leg.amplitude    = MathAbs(s.price - m_sw[prev].price);
         leg.bars         = (s.barsFromPrev > 0) ? s.barsFromPrev : 1;
         leg.speed        = leg.amplitude / (double)leg.bars;
         leg.efficiency   = LegEfficiency(tf, endShift, leg.bars);
         leg.isImpulse    = false;   // PhaseAnalyzer assigns against the phase (2.4.3)
         int ln = m_legN[slot];
         if(ln < HB_MAX_LEGS)
           {
            m_legs[LegBase(tfIdx, layer) + ln] = leg;
            m_legN[slot] = ln + 1;
           }
        }
      if(m_log != NULL)
        m_log.Debug("SWING " + EnumToString(tf)
                    + (layer == HB_LAYER_MINOR ? " minor" : "")
                    + (s.type == HB_SWING_HIGH ? " HIGH " : " LOW ")
                    + DoubleToString(s.price, m_prof.Digits())
                    + " amp=" + DoubleToString(s.amplitudeFromPrev, m_prof.Digits())
                    + " bars=" + IntegerToString(s.barsFromPrev)
                    + " id=" + IntegerToString(s.id));
     }

   //--- evaluate the pivot candidate sitting at window index R --------
   void ProcessPivot(const int tfIdx, const ENUM_HB_LAYER layer, const ENUM_TIMEFRAMES tf,
                     MqlRates &w[], const int closedShift, const int L, const int R)
     {
      int wsz = ArraySize(w);
      if(wsz < L + R + 1)
         return;
      double hi[], lo[];
      ArrayResize(hi, wsz);
      ArrayResize(lo, wsz);
      for(int i = 0; i < wsz; i++)
        {
         hi[i] = w[i].high;
         lo[i] = w[i].low;
        }
      bool isH = HB_IsRawPivotHigh(hi, R, L, R);
      bool isL = HB_IsRawPivotLow(lo, R, L, R);
      if(!isH && !isL)
         return;

      int slot = Slot(tfIdx, layer);
      int base = SwBase(tfIdx, layer);
      int n    = m_swN[slot];
      ENUM_HB_SWING_TYPE typ = isH ? HB_SWING_HIGH : HB_SWING_LOW;
      if(isH && isL && n > 0 && m_sw[base + n - 1].type == HB_SWING_HIGH)
         typ = HB_SWING_LOW;   // both true: prefer the type that continues the alternation

      double px   = (typ == HB_SWING_HIGH) ? w[R].high : w[R].low;
      double body = (typ == HB_SWING_HIGH) ? MathMax(w[R].open, w[R].close)
                                           : MathMin(w[R].open, w[R].close);
      datetime tPivot    = w[R].time;
      datetime tConfirmed = w[0].time;

      if(n == 0)
        {
         //--- first swing of the slot: accepted without an amplitude test
         Accept(tfIdx, layer, tf, typ, px, body, tPivot, tConfirmed, closedShift + R);
         return;
        }
      int last = base + n - 1;
      if(typ == m_sw[last].type)
        {
         //--- same type: keep the more extreme, the other is SUPERSEDED (2.3.3)
         bool more = (typ == HB_SWING_HIGH) ? (px > m_sw[last].price) : (px < m_sw[last].price);
         if(!more)
            return;   // earlier extreme wins on ties and on smaller probes
         m_sw[last].status = HB_SWING_SUPERSEDED;
         //--- the leg that ended at the superseded swing is replaced
         int ln = m_legN[slot];
         if(ln > 0 && m_legs[LegBase(tfIdx, layer) + ln - 1].endSwingId == m_sw[last].id)
            m_legN[slot] = ln - 1;
         Accept(tfIdx, layer, tf, typ, px, body, tPivot, tConfirmed, closedShift + R);
         return;
        }
      //--- opposite type: significance filter against the symbol's own history
      double amp = MathAbs(px - m_sw[last].price);
      if(amp < SwingMinAmplitude(tfIdx, layer))
         return;   // noise - ignored, not stored (2.3.3)
      Accept(tfIdx, layer, tf, typ, px, body, tPivot, tConfirmed, closedShift + R);
     }

   //--- sweep flags for the last SweepLookback accepted swings (2.3.5)
   void UpdateSweeps(const int tfIdx, const ENUM_HB_LAYER layer, const MqlRates &bar)
     {
      int slot = Slot(tfIdx, layer);
      int base = SwBase(tfIdx, layer);
      int n    = m_swN[slot];
      if(n <= 0)
         return;
      SHB_Params p = m_lib.Get(m_prof.Class(), m_data.Tf(tfIdx));
      int from = n - p.sweepLookback;
      if(from < 0)
         from = 0;
      for(int i = n - 1; i >= from; i--)
        {
         int ix = base + i;
         if(m_sw[ix].swept)
            continue;
         if(m_sw[ix].type == HB_SWING_HIGH)
           {
            if(bar.high > m_sw[ix].price)
              {
               m_sw[ix].swept       = true;
               m_sw[ix].sweptTime   = bar.time;
               m_sw[ix].sweptByClose = (bar.close > m_sw[ix].price);
              }
           }
         else
           {
            if(bar.low < m_sw[ix].price)
              {
               m_sw[ix].swept       = true;
               m_sw[ix].sweptTime   = bar.time;
               m_sw[ix].sweptByClose = (bar.close < m_sw[ix].price);
              }
           }
        }
     }

public:
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log)
     {
      m_data   = data;
      m_prof   = prof;
      m_lib    = lib;
      m_cal    = cal;
      m_log    = log;
      m_nextId = 1;
      for(int i = 0; i < HB_TF_COUNT * 2; i++)
        {
         m_swN[i]  = 0;
         m_legN[i] = 0;
        }
      return(m_data != NULL && m_prof != NULL && m_lib != NULL && m_cal != NULL && m_log != NULL);
     }

   //--- floor term of SwingMinAmplitude (used by the threshold log)
   double AmplitudeFloor(const int tfIdx) const
     {
      SHB_Params p = m_lib.Get(m_prof.Class(), m_data.Tf(tfIdx));
      return(p.swingSpreadFloorMult * m_cal.MedSpread(tfIdx));
     }

   //--- log the per-timeframe amplitude thresholds (acceptance test 5)
   void LogThresholds()
     {
      if(m_log == NULL)
         return;
      string names[3] = {"M5", "M15", "M30"};
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         SHB_Params p = m_lib.Get(m_prof.Class(), m_data.Tf(t));
         m_log.Info("SWINGTHRESH " + names[t]
                    + " main=" + DoubleToString(SwingMinAmplitude(t, HB_LAYER_MAIN), m_prof.Digits())
                    + (t == 0 ? " minor=" + DoubleToString(SwingMinAmplitude(t, HB_LAYER_MINOR), m_prof.Digits()) : "")
                    + " floor=" + DoubleToString(AmplitudeFloor(t), m_prof.Digits())
                    + " pct=" + IntegerToString(p.swingAmpPctMain)
                    + (t == 0 ? "/" + IntegerToString(p.swingAmpPctMinor) : ""));
        }
     }

   //--- one closed bar of tfIdx (live: closedShift = 1; warm-up replays
   //|  the same call with historical shifts - identical code path, D30)
   void OnClosedBar(const int tfIdx, const int closedShift)
     {
      if(tfIdx < 0 || tfIdx >= HB_TF_COUNT || closedShift < 1)
         return;
      ENUM_TIMEFRAMES tf = m_data.Tf(tfIdx);
      SHB_Params p = m_lib.Get(m_prof.Class(), tf);

      //--- MAIN layer -------------------------------------------------
      int L = p.pivotLeftMain, R = p.pivotRightMain;
      MqlRates w[];
      if(m_data.GetRates(tf, closedShift, L + R + 1, w))
         ProcessPivot(tfIdx, HB_LAYER_MAIN, tf, w, closedShift, L, R);

      //--- MINOR layer (M5 only, 2.3.1) -------------------------------
      if(tfIdx == 0)
        {
         int L2 = p.pivotLeftMinor, R2 = p.pivotRightMinor;
         MqlRates w2[];
         if(m_data.GetRates(tf, closedShift, L2 + R2 + 1, w2))
            ProcessPivot(tfIdx, HB_LAYER_MINOR, tf, w2, closedShift, L2, R2);
        }

      //--- sweep flags on this closed bar (2.3.5) ---------------------
      MqlRates bar[];
      if(m_data.GetRates(tf, closedShift, 1, bar))
        {
         UpdateSweeps(tfIdx, HB_LAYER_MAIN, bar[0]);
         if(tfIdx == 0)
            UpdateSweeps(tfIdx, HB_LAYER_MINOR, bar[0]);
        }
     }

   //--- queries (spec 2.9, served through CHB_StructureEngine) -------
   //|  out[] is filled oldest -> newest; at most maxCount of the NEWEST
   int GetSwings(const int tfIdx, const ENUM_HB_LAYER layer, SHB_Swing &out[],
                 const int maxCount, const bool includeSuperseded = false) const
     {
      int slot = Slot(tfIdx, layer);
      int base = SwBase(tfIdx, layer);
      int n = m_swN[slot];
      int total = 0;
      for(int i = 0; i < n; i++)
         if(includeSuperseded || m_sw[base + i].status == HB_SWING_CONFIRMED)
            total++;
      int skip = total - maxCount;
      if(skip < 0)
         skip = 0;
      int k = 0, seen = 0;
      ArrayResize(out, total - skip > 0 ? total - skip : 0);
      for(int i = 0; i < n; i++)
        {
         if(!(includeSuperseded || m_sw[base + i].status == HB_SWING_CONFIRMED))
            continue;
         if(seen++ < skip)
            continue;
         out[k++] = m_sw[base + i];
        }
      return(k);
     }

   bool GetLastSwing(const int tfIdx, const ENUM_HB_LAYER layer, const ENUM_HB_SWING_TYPE type,
                     const int nth, SHB_Swing &out) const
     {
      int slot = Slot(tfIdx, layer);
      int base = SwBase(tfIdx, layer);
      int seen = 0;
      for(int i = m_swN[slot] - 1; i >= 0; i--)
        {
         if(m_sw[base + i].status != HB_SWING_CONFIRMED || m_sw[base + i].type != type)
            continue;
         if(seen == nth)
           {
            out = m_sw[base + i];
            return(true);
           }
         seen++;
        }
      return(false);
     }

   int GetLegs(const int tfIdx, const ENUM_HB_LAYER layer, SHB_Leg &out[], const int maxCount) const
     {
      int slot = Slot(tfIdx, layer);
      int base = LegBase(tfIdx, layer);
      int n = m_legN[slot];
      int skip = n - maxCount;
      if(skip < 0)
         skip = 0;
      ArrayResize(out, n - skip);
      int k = 0;
      for(int i = skip; i < n; i++)
         out[k++] = m_legs[base + i];
      return(k);
     }

   int SwingCount(const int tfIdx, const ENUM_HB_LAYER layer) const
     { return(m_swN[Slot(tfIdx, layer)]); }

   //--- stamp isImpulse on every leg against the current phase direction
   //|  (2.3.6: impulse = leg in the phase direction); phaseDir 0 = none
   void MarkImpulses(const int tfIdx, const ENUM_HB_LAYER layer, const int phaseDir)
     {
      int base = LegBase(tfIdx, layer);
      int n = m_legN[Slot(tfIdx, layer)];
      for(int i = 0; i < n; i++)
         m_legs[base + i].isImpulse = (phaseDir != 0 && m_legs[base + i].direction == phaseDir);
     }
  };

#endif // HUBOT_SWINGDETECTOR_MQH
