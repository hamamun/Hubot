//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Structure/PhaseAnalyzer.mqh                   |
//| HuBot Part 2: trend phase, strength, exhaustion and structure    |
//| events (sections 2.4; decisions D24, D25).                       |
//|                                                                  |
//| Indicators are NEVER used here (D24): phase comes from market    |
//| structure alone. Every event requires a candle CLOSE beyond the  |
//| level plus BreakBuffer - a wick alone is only a sweep (D25).     |
//+------------------------------------------------------------------+
#ifndef HUBOT_PHASEANALYZER_MQH
#define HUBOT_PHASEANALYZER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\Structure\SwingDetector.mqh>

//--- internal per-(tf, layer) phase state (not a spec structure) ----
struct SHB_PhaseSlot
  {
   ENUM_HB_PHASE      phase;
   ENUM_HB_PHASE      trendBefore;      // pre-CHoCH trend, for the BOS-restore rule
   bool               afterChoch;       // sitting in TRANSITION because of a CHoCH
   double             rangeHigh, rangeLow;
   int                seqCount;
   int                protectedSwingId;
   int                barsInPhase;
   datetime           lastBosTime, lastChochTime;
   double             lastBosPrice, lastChochPrice;
   int                evCount, evHead;  // event ring bookkeeping
  };

//+------------------------------------------------------------------+
//| CHB_PhaseAnalyzer - one instance owns all timeframes and layers. |
//+------------------------------------------------------------------+
class CHB_PhaseAnalyzer
  {
private:
   CHB_SwingDetector     *m_sw;
   CHB_DataManager       *m_data;
   CHB_ParamLibrary      *m_lib;
   CHB_Calibrator        *m_cal;
   CHB_InstrumentProfile *m_prof;
   CHB_Logger            *m_log;

   SHB_PhaseSlot   m_slot[HB_TF_COUNT * 2];
   SHB_StructEvent m_ev[HB_TF_COUNT * 2 * HB_MAX_STRUCT_EVENTS];

   int Slot(const int tfIdx, const ENUM_HB_LAYER layer) const
     { return(layer == HB_LAYER_MAIN ? tfIdx : HB_TF_COUNT + tfIdx); }
   int EvBase(const int tfIdx, const ENUM_HB_LAYER layer) const
     { return(Slot(tfIdx, layer) * HB_MAX_STRUCT_EVENTS); }

   string PhaseName(const ENUM_HB_PHASE p) const
     {
      switch(p)
        {
         case HB_PHASE_UNDEFINED: return("UNDEFINED");
         case HB_PHASE_UPTREND:   return("UPTREND");
         case HB_PHASE_DOWNTREND: return("DOWNTREND");
         case HB_PHASE_RANGE:     return("RANGE");
         default:                 return("TRANSITION");
        }
     }

   string EventName(const ENUM_HB_EVENT_TYPE t) const
     {
      switch(t)
        {
         case HB_EVT_BOS_UP:         return("BOS_UP");
         case HB_EVT_BOS_DOWN:       return("BOS_DOWN");
         case HB_EVT_CHOCH_UP:       return("CHOCH_UP");
         case HB_EVT_CHOCH_DOWN:     return("CHOCH_DOWN");
         case HB_EVT_RANGE_BREAK_UP: return("RANGE_BREAK_UP");
         default:                    return("RANGE_BREAK_DOWN");
        }
     }

   //--- BreakBuffer (2.4.2) = max(BreakMinSpreadMult x medSpread,
   //|  BreakLegFrac x median leg amplitude)
   double BreakBuffer(const int tfIdx) const
     {
      SHB_Params p = m_lib.Get(m_prof.Class(), m_data.Tf(tfIdx));
      double a = p.breakMinSpreadMult * m_cal.MedSpread(tfIdx);
      double b = p.breakLegFrac * m_cal.MedLegAmp(tfIdx);
      return(MathMax(a, b));
     }

   //--- append one event to this slot's ring and log it (2.12: INFO)
   void Fire(const int tfIdx, const ENUM_HB_LAYER layer, const ENUM_HB_EVENT_TYPE type,
             const double level, const double closePrice, const ENUM_HB_PHASE phaseAfter,
             const datetime t)
     {
      int sl = Slot(tfIdx, layer);
      int eb = EvBase(tfIdx, layer);
      int idx = m_slot[sl].evHead % HB_MAX_STRUCT_EVENTS;
      SHB_StructEvent e;
      e.time       = t;
      e.tf         = m_data.Tf(tfIdx);
      e.layer      = layer;
      e.type       = type;
      e.level      = level;
      e.closePrice = closePrice;
      e.phaseAfter = phaseAfter;
      m_ev[eb + idx] = e;
      m_slot[sl].evHead++;
      if(m_slot[sl].evCount < HB_MAX_STRUCT_EVENTS)
         m_slot[sl].evCount++;
      if(m_log != NULL)
         m_log.Info("EVENT " + EnumToString(m_data.Tf(tfIdx))
                    + (layer == HB_LAYER_MINOR ? " minor" : "")
                    + " " + EventName(type)
                    + " level=" + DoubleToString(level, m_prof.Digits())
                    + " close=" + DoubleToString(closePrice, m_prof.Digits())
                    + " phase=" + PhaseName(phaseAfter)
                    + " " + TimeToString(t, TIME_DATE | TIME_SECONDS));
     }

   //--- consecutive HH+HL (dir +1) or LH+LL (dir -1) pair steps (2.4.1)
   int CountSeq(const SHB_Swing &sw[], const int n, const int dir) const
     {
      double hs[], ls[];
      int nh = 0, nl = 0;
      ArrayResize(hs, n);
      ArrayResize(ls, n);
      for(int i = 0; i < n; i++)
        {
         if(sw[i].type == HB_SWING_HIGH) hs[nh++] = sw[i].price;
         else                            ls[nl++] = sw[i].price;
        }
      int seq = 0;
      int h = nh - 1, l = nl - 1;   // newest pair first
      while(h > 0 && l > 0)
        {
         bool step = (dir > 0) ? (hs[h] > hs[h - 1] && ls[l] > ls[l - 1])
                               : (hs[h] < hs[h - 1] && ls[l] < ls[l - 1]);
         if(!step)
            break;
         seq++;
         h--;
         l--;
        }
      return(seq);
     }

   //--- derive the phase from the accepted swing sequence (2.4.1) ---
   ENUM_HB_PHASE DerivePhase(const int tfIdx, const ENUM_HB_LAYER layer, int &seqCount,
                             double &rangeHigh, double &rangeLow) const
     {
      seqCount = 0;
      rangeHigh = 0;
      rangeLow  = 0;
      SHB_Swing sw[];
      int n = m_sw.GetSwings(tfIdx, layer, sw, 12, false);
      if(n < 4)
         return(HB_PHASE_UNDEFINED);

      double hi[2], lo[2];
      int nh = 0, nl = 0;
      for(int i = n - 1; i >= 0 && (nh < 2 || nl < 2); i--)
        {
         if(sw[i].type == HB_SWING_HIGH && nh < 2)
            hi[nh++] = sw[i].price;
         if(sw[i].type == HB_SWING_LOW && nl < 2)
            lo[nl++] = sw[i].price;
        }
      if(nh < 2 || nl < 2)
         return(HB_PHASE_UNDEFINED);
      // hi[0]/lo[0] = newest (filled backwards)

      bool hh = hi[0] > hi[1];
      bool hl = lo[0] > lo[1];
      bool lh = hi[0] < hi[1];
      bool ll = lo[0] < lo[1];
      if(hh && hl)
        {
         seqCount = CountSeq(sw, n, +1);
         return(HB_PHASE_UPTREND);
        }
      if(lh && ll)
        {
         seqCount = CountSeq(sw, n, -1);
         return(HB_PHASE_DOWNTREND);
        }

      //--- RANGE: at least RangeMinSwings swings inside two narrow bands
      SHB_Params p = m_lib.Get(m_prof.Class(), m_data.Tf(tfIdx));
      double band = 0.5 * m_cal.MedLegAmp(tfIdx);
      double mxH = -1e300, mnH = 1e300, mxL = -1e300, mnL = 1e300;
      int cntH = 0, cntL = 0;
      int from = n - p.rangeMinSwings;
      if(from < 0)
         from = 0;
      for(int i = from; i < n; i++)
        {
         if(sw[i].type == HB_SWING_HIGH)
           {
            cntH++;
            mxH = MathMax(mxH, sw[i].price);
            mnH = MathMin(mnH, sw[i].price);
           }
         else
           {
            cntL++;
            mxL = MathMax(mxL, sw[i].price);
            mnL = MathMin(mnL, sw[i].price);
           }
        }
      if(cntH >= 2 && cntL >= 2 && (mxH - mnH) <= band && (mxL - mnL) <= band)
        {
         rangeHigh = mxH;
         rangeLow  = mnL;
         return(HB_PHASE_RANGE);
        }
      return(HB_PHASE_TRANSITION);
     }

   //--- strength and exhaustion from legs only (2.4.3 / 2.4.4) ------
   void ComputeScores(const int tfIdx, const ENUM_HB_LAYER layer, const ENUM_HB_PHASE phase,
                      const int seqCount, SHB_PhaseInfo &info) const
     {
      info.strength    = 0.0;
      info.exhaustion  = 0.0;
      info.isStrong    = false;
      info.isExhausted = false;
      if(phase != HB_PHASE_UPTREND && phase != HB_PHASE_DOWNTREND)
         return;

      SHB_Params p = m_lib.Get(m_prof.Class(), m_data.Tf(tfIdx));
      int dir = (phase == HB_PHASE_UPTREND) ? 1 : -1;
      SHB_Leg legs[];
      int nl = m_sw.GetLegs(tfIdx, layer, legs, 12);

      //--- strength (2.4.3): seq + impulse efficiency + amplitude ratio
      double t1 = HB_W_STRENGTH_A * MathMin(seqCount, 4) / 4.0;
      int impIdx[8], impN = 0;
      int corIdx[8], corN = 0;
      double impEffSum = 0, impCnt = 0, impAmpSum = 0, corrAmpSum = 0;
      for(int i = 0; i < nl; i++)
        {
         if(legs[i].direction == dir)
           {
            if(impN < 8) impIdx[impN++] = i;
            impAmpSum += legs[i].amplitude;
           }
         else
           {
            if(corN < 8) corIdx[corN++] = i;
            corrAmpSum += legs[i].amplitude;
           }
        }
      for(int k = MathMax(0, impN - 2); k < impN; k++)
        {
         impEffSum += legs[impIdx[k]].efficiency;
         impCnt++;
        }
      double t2 = (impCnt > 0) ? HB_W_STRENGTH_B * (impEffSum / impCnt) : 0.0;
      double t3 = 0.0;
      if(impN > 0 && corN > 0)
        {
         double meanImp  = impAmpSum / (double)impN;
         double meanCorr = corrAmpSum / (double)corN;
         if(meanCorr > 0.0)
            t3 = HB_W_STRENGTH_C * HB_Clamp01((meanImp / meanCorr - 1.0) / 2.0);
        }
      info.strength = HB_Clamp01(t1 + t2 + t3);

      //--- exhaustion (2.4.4): e1 amplitude, e2 speed, e3 failed extreme,
      //|  e4 deepening pullbacks - legs only, no indicators
      double e1 = 0, e2 = 0, e3 = 0, e4 = 0;
      if(impN >= 3)
        {
         int iLast = impIdx[impN - 1];
         int iP1   = impIdx[impN - 2];
         int iP2   = impIdx[impN - 3];
         double meanAmp = (legs[iP1].amplitude + legs[iP2].amplitude) / 2.0;
         double meanSpd = (legs[iP1].speed + legs[iP2].speed) / 2.0;
         if(meanAmp > 0.0)
            e1 = HB_Clamp01((1.0 - legs[iLast].amplitude / meanAmp) / 0.5);
         if(meanSpd > 0.0)
            e2 = HB_Clamp01((1.0 - legs[iLast].speed / meanSpd) / 0.5);
        }
      //--- e3: latest swing in trend direction vs the previous one
      SHB_Swing sNew, sPrev;
      ENUM_HB_SWING_TYPE dirType = (dir > 0) ? HB_SWING_HIGH : HB_SWING_LOW;
      if(m_sw.GetLastSwing(tfIdx, layer, dirType, 0, sNew)
         && m_sw.GetLastSwing(tfIdx, layer, dirType, 1, sPrev))
        {
         double pen  = m_cal.PenetrationHigh(tfIdx);
         double diff = (dir > 0) ? (sNew.price - sPrev.price) : (sPrev.price - sNew.price);
         if(diff <= 0.0)      e3 = 1.0;
         else if(diff < pen)  e3 = 0.6;
         else                 e3 = 0.0;
        }
      //--- e4: correction/impulse ratio rising versus the previous pair
      if(impN >= 2 && corN >= 2)
        {
         //--- legs are oldest -> newest: the LAST pair sits at index n-1
         double impLast = legs[impIdx[impN - 1]].amplitude;
         double impPrev = legs[impIdx[impN - 2]].amplitude;
         double corLast = legs[corIdx[corN - 1]].amplitude;
         double corPrev = legs[corIdx[corN - 2]].amplitude;
         if(impLast > 0.0 && impPrev > 0.0)
           {
            double ratioLast = corLast / impLast;
            double ratioPrev = corPrev / impPrev;
            e4 = HB_Clamp01((ratioLast - ratioPrev) / 0.3);
           }
        }
      info.exhaustion  = HB_W_EXH_1 * e1 + HB_W_EXH_2 * e2 + HB_W_EXH_3 * e3 + HB_W_EXH_4 * e4;
      info.isExhausted = (info.exhaustion >= p.exhaustionThresh);
      info.isStrong    = (info.strength >= p.strongTrendThresh) && !info.isExhausted;
      m_sw.MarkImpulses(tfIdx, layer, dir);   // stamp the legs (2.3.6)
     }

   //--- price of a swing by id (protected-swing level) ---------------
   double PriceOfId(const int tfIdx, const ENUM_HB_LAYER layer, const int id) const
     {
      if(id < 0)
         return(0.0);
      SHB_Swing arr[];
      int n = m_sw.GetSwings(tfIdx, layer, arr, 12, true);
      for(int i = 0; i < n; i++)
         if(arr[i].id == id)
            return(arr[i].price);
      return(0.0);
     }

   //--- the protected swing: the swing that launched the latest swing
   //|  in the trend direction (2.4.2)
   int FindProtected(const int tfIdx, const ENUM_HB_LAYER layer, const ENUM_HB_PHASE phase) const
     {
      if(phase != HB_PHASE_UPTREND && phase != HB_PHASE_DOWNTREND)
         return(-1);
      ENUM_HB_SWING_TYPE anchor = (phase == HB_PHASE_UPTREND) ? HB_SWING_HIGH : HB_SWING_LOW;
      SHB_Swing arr[];
      int n = m_sw.GetSwings(tfIdx, layer, arr, 12, false);
      for(int i = n - 1; i >= 1; i--)
         if(arr[i].type == anchor)
            return(arr[i - 1].id);   // alternation: predecessor launched it
      return(-1);
     }

   //--- the full per-layer step: derive -> events -> scores (2.4) ---
   //--- PHASE change log (2.12: every phase change is an INFO line) --
   void LogPhase(const int tfIdx, const ENUM_HB_LAYER layer, const ENUM_HB_PHASE a,
                 const ENUM_HB_PHASE b, const datetime t) const
     {
      if(m_log == NULL || a == b)
         return;
      m_log.Info("PHASE " + EnumToString(m_data.Tf(tfIdx))
                 + (layer == HB_LAYER_MINOR ? " minor" : "")
                 + " " + PhaseName(a) + "->" + PhaseName(b)
                 + " " + TimeToString(t, TIME_DATE | TIME_SECONDS));
     }

   void ProcessLayer(const int tfIdx, const ENUM_HB_LAYER layer, const double close,
                     const double prevClose, const bool prevValid, const datetime t)
     {
      int sl = Slot(tfIdx, layer);
      m_slot[sl].barsInPhase++;
      double buf = BreakBuffer(tfIdx);

      //--- 1. derive from the swing sequence ------------------------
      int seq = 0;
      double rH = 0, rL = 0;
      ENUM_HB_PHASE derived  = DerivePhase(tfIdx, layer, seq, rH, rL);
      ENUM_HB_PHASE oldPhase = m_slot[sl].phase;
      ENUM_HB_PHASE newPhase = oldPhase;
      bool adopt = true;

      if(oldPhase == HB_PHASE_TRANSITION && m_slot[sl].afterChoch)
        {
         //--- a CHoCH TRANSITION only leaves when a NEW swing sequence
         //|  qualifies (swing confirmed after the CHoCH) - 2.4.2
         SHB_Swing sH, sL;
         datetime newestT = 0;
         if(m_sw.GetLastSwing(tfIdx, layer, HB_SWING_HIGH, 0, sH))
            newestT = sH.time;
         if(m_sw.GetLastSwing(tfIdx, layer, HB_SWING_LOW, 0, sL))
            if(sL.time > newestT)
               newestT = sL.time;
         bool postChoch = (newestT > m_slot[sl].lastChochTime);
         if(derived == HB_PHASE_UPTREND || derived == HB_PHASE_DOWNTREND || derived == HB_PHASE_RANGE)
           {
            if(postChoch)
              {
               newPhase = derived;
               m_slot[sl].afterChoch = false;
              }
            else
               adopt = false;   // keep TRANSITION until a fresh swing speaks
           }
         else
            adopt = false;
        }
      else
         newPhase = derived;    // UNDEFINED / trend / RANGE / mixed-TRANSITION

      if(adopt)
        {
         m_slot[sl].seqCount = seq;
         if(newPhase == HB_PHASE_RANGE)
           {
            m_slot[sl].rangeHigh = rH;
            m_slot[sl].rangeLow  = rL;
           }
         if(newPhase != oldPhase)
           {
            m_slot[sl].phase = newPhase;
            m_slot[sl].barsInPhase = 0;
            if(newPhase != HB_PHASE_TRANSITION)
               m_slot[sl].afterChoch = false;   // a clean sequence ends the CHoCH window
            if(m_log != NULL)
               m_log.Info("PHASE " + EnumToString(m_data.Tf(tfIdx))
                          + (layer == HB_LAYER_MINOR ? " minor" : "")
                          + " " + PhaseName(oldPhase) + "->" + PhaseName(newPhase)
                          + " seq=" + IntegerToString(seq)
                          + " " + TimeToString(t, TIME_DATE | TIME_SECONDS));
           }
        }

      ENUM_HB_PHASE phase = m_slot[sl].phase;

      //--- 2. events: close beyond level + BreakBuffer (D25) ---------
      SHB_Swing sH, sL;
      bool hOK = m_sw.GetLastSwing(tfIdx, layer, HB_SWING_HIGH, 0, sH);
      bool lOK = m_sw.GetLastSwing(tfIdx, layer, HB_SWING_LOW, 0, sL);
      int protId = FindProtected(tfIdx, layer, phase);
      m_slot[sl].protectedSwingId = protId;

      //--- crossing tests: an event fires when the close CROSSES the level,
      //|  not on every later close beyond it (no duplicate events, D25)
      bool canCross = (!prevValid);
      if(phase == HB_PHASE_UPTREND && hOK)
        {
         bool crossUp = close >= sH.price + buf
                        && (canCross || prevClose < sH.price + buf);
         if(crossUp)
           {
            Fire(tfIdx, layer, HB_EVT_BOS_UP, sH.price, close, phase, t);
            m_slot[sl].lastBosTime  = t;
            m_slot[sl].lastBosPrice = sH.price;
           }
         else if(protId >= 0)
           {
            double lvl = PriceOfId(tfIdx, layer, protId);
            if(close <= lvl - buf && (canCross || prevClose > lvl - buf))
              {
               Fire(tfIdx, layer, HB_EVT_CHOCH_DOWN, lvl, close, HB_PHASE_TRANSITION, t);
               LogPhase(tfIdx, layer, HB_PHASE_UPTREND, HB_PHASE_TRANSITION, t);
               m_slot[sl].lastChochTime  = t;
               m_slot[sl].lastChochPrice = lvl;
               m_slot[sl].afterChoch     = true;
               m_slot[sl].trendBefore    = HB_PHASE_UPTREND;
               m_slot[sl].phase          = HB_PHASE_TRANSITION;   // same-bar rule (2.4.2, test 8)
               m_slot[sl].barsInPhase    = 0;
              }
           }
        }
      else if(phase == HB_PHASE_DOWNTREND && lOK)
        {
         bool crossDn = close <= sL.price - buf
                        && (canCross || prevClose > sL.price - buf);
         if(crossDn)
           {
            Fire(tfIdx, layer, HB_EVT_BOS_DOWN, sL.price, close, phase, t);
            m_slot[sl].lastBosTime  = t;
            m_slot[sl].lastBosPrice = sL.price;
           }
         else if(protId >= 0)
           {
            double lvl = PriceOfId(tfIdx, layer, protId);
            if(close >= lvl + buf && (canCross || prevClose < lvl + buf))
              {
               Fire(tfIdx, layer, HB_EVT_CHOCH_UP, lvl, close, HB_PHASE_TRANSITION, t);
               LogPhase(tfIdx, layer, HB_PHASE_DOWNTREND, HB_PHASE_TRANSITION, t);
               m_slot[sl].lastChochTime  = t;
               m_slot[sl].lastChochPrice = lvl;
               m_slot[sl].afterChoch     = true;
               m_slot[sl].trendBefore    = HB_PHASE_DOWNTREND;
               m_slot[sl].phase          = HB_PHASE_TRANSITION;
               m_slot[sl].barsInPhase    = 0;
              }
           }
        }
      else if(phase == HB_PHASE_TRANSITION && m_slot[sl].afterChoch)
        {
         //--- BOS in the OLD direction restores the old trend (2.4.2)
         ENUM_HB_PHASE tb = m_slot[sl].trendBefore;
         if(tb == HB_PHASE_UPTREND && hOK && close >= sH.price + buf
            && (canCross || prevClose < sH.price + buf))
           {
            Fire(tfIdx, layer, HB_EVT_BOS_UP, sH.price, close, tb, t);
            LogPhase(tfIdx, layer, HB_PHASE_TRANSITION, tb, t);
            m_slot[sl].lastBosTime  = t;
            m_slot[sl].lastBosPrice = sH.price;
            m_slot[sl].phase       = tb;
            m_slot[sl].afterChoch  = false;
            m_slot[sl].barsInPhase = 0;
           }
         else if(tb == HB_PHASE_DOWNTREND && lOK && close <= sL.price - buf
                 && (canCross || prevClose > sL.price - buf))
           {
            Fire(tfIdx, layer, HB_EVT_BOS_DOWN, sL.price, close, tb, t);
            LogPhase(tfIdx, layer, HB_PHASE_TRANSITION, tb, t);
            m_slot[sl].lastBosTime  = t;
            m_slot[sl].lastBosPrice = sL.price;
            m_slot[sl].phase       = tb;
            m_slot[sl].afterChoch  = false;
            m_slot[sl].barsInPhase = 0;
           }
        }
      else if(phase == HB_PHASE_RANGE && m_slot[sl].rangeHigh > 0)
        {
         //--- range break: event only; the sequence re-derives later
         if(close >= m_slot[sl].rangeHigh + buf
            && (canCross || prevClose < m_slot[sl].rangeHigh + buf))
            Fire(tfIdx, layer, HB_EVT_RANGE_BREAK_UP, m_slot[sl].rangeHigh, close, phase, t);
         else if(close <= m_slot[sl].rangeLow - buf
                 && (canCross || prevClose > m_slot[sl].rangeLow - buf))
            Fire(tfIdx, layer, HB_EVT_RANGE_BREAK_DOWN, m_slot[sl].rangeLow, close, phase, t);
        }

      //--- 3. scores refreshed from legs (also stamps isImpulse) ----
      SHB_PhaseInfo info;
      ComputeScores(tfIdx, layer, m_slot[sl].phase, m_slot[sl].seqCount, info);
     }

public:
   bool Init(CHB_SwingDetector *sw, CHB_DataManager *data, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_InstrumentProfile *prof, CHB_Logger *log)
     {
      m_sw = sw; m_data = data; m_lib = lib; m_cal = cal; m_prof = prof; m_log = log;
      for(int i = 0; i < HB_TF_COUNT * 2; i++)
        {
         m_slot[i].phase = HB_PHASE_UNDEFINED;
         m_slot[i].trendBefore = HB_PHASE_UNDEFINED;
         m_slot[i].afterChoch = false;
         m_slot[i].rangeHigh = 0;
         m_slot[i].rangeLow = 0;
         m_slot[i].seqCount = 0;
         m_slot[i].protectedSwingId = -1;
         m_slot[i].barsInPhase = 0;
         m_slot[i].lastBosTime = 0;
         m_slot[i].lastChochTime = 0;
         m_slot[i].lastBosPrice = 0;
         m_slot[i].lastChochPrice = 0;
         m_slot[i].evCount = 0;
         m_slot[i].evHead = 0;
        }
      return(m_sw != NULL && m_data != NULL && m_lib != NULL && m_cal != NULL
             && m_prof != NULL && m_log != NULL);
     }

   //--- one closed bar of tfIdx, AFTER the SwingDetector processed it
   //|  (engine order: swings -> sweeps -> phase and events, 2.9)
   void OnClosedBar(const int tfIdx, const int closedShift)
     {
      if(tfIdx < 0 || tfIdx >= HB_TF_COUNT || closedShift < 1)
         return;
      ENUM_TIMEFRAMES tf = m_data.Tf(tfIdx);
      MqlRates bar[];
      if(!m_data.GetRates(tf, closedShift, 1, bar))
         return;
      double prevClose = 0;
      bool prevValid = false;
      MqlRates pb[];
      if(m_data.GetRates(tf, closedShift + 1, 1, pb))
        {
         prevClose = pb[0].close;
         prevValid = true;
        }
      ProcessLayer(tfIdx, HB_LAYER_MAIN, bar[0].close, prevClose, prevValid, bar[0].time);
      if(tfIdx == 0)
         ProcessLayer(tfIdx, HB_LAYER_MINOR, bar[0].close, prevClose, prevValid, bar[0].time);
     }

   //--- queries (spec 2.9, served through CHB_StructureEngine) -------
   bool GetInfo(const int tfIdx, const ENUM_HB_LAYER layer, SHB_PhaseInfo &out) const
     {
      int sl = Slot(tfIdx, layer);
      out.phase            = m_slot[sl].phase;
      out.strength         = 0.0;
      out.exhaustion       = 0.0;
      out.isStrong         = false;
      out.isExhausted      = false;
      out.seqCount         = m_slot[sl].seqCount;
      out.protectedSwingId = m_slot[sl].protectedSwingId;
      out.lastBosTime      = m_slot[sl].lastBosTime;
      out.lastChochTime    = m_slot[sl].lastChochTime;
      out.lastBosPrice     = m_slot[sl].lastBosPrice;
      out.lastChochPrice   = m_slot[sl].lastChochPrice;
      out.phaseAgeBars     = m_slot[sl].barsInPhase;
      return(true);
     }

   //--- info plus live strength/exhaustion (recomputed on demand)
   bool GetScores(const int tfIdx, const ENUM_HB_LAYER layer, SHB_PhaseInfo &out) const
     {
      if(!GetInfo(tfIdx, layer, out))
         return(false);
      ComputeScores(tfIdx, layer, out.phase, out.seqCount, out);
      return(true);
     }

   //--- the stored RANGE band (GetContext row 2, 2.7) ---------------
   bool GetRangeBand(const int tfIdx, const ENUM_HB_LAYER layer, double &highV, double &lowV) const
     {
      int sl = Slot(tfIdx, layer);
      if(m_slot[sl].phase != HB_PHASE_RANGE || m_slot[sl].rangeHigh <= 0)
         return(false);
      highV = m_slot[sl].rangeHigh;
      lowV  = m_slot[sl].rangeLow;
      return(true);
     }

   //--- newest event regardless of type (GetContext row 6) ----------
   bool GetLastEventAny(const int tfIdx, const ENUM_HB_LAYER layer, SHB_StructEvent &out) const
     {
      int sl = Slot(tfIdx, layer);
      int eb = EvBase(tfIdx, layer);
      if(m_slot[sl].evCount <= 0)
         return(false);
      int idx = ((m_slot[sl].evHead - 1) % HB_MAX_STRUCT_EVENTS + HB_MAX_STRUCT_EVENTS)
                % HB_MAX_STRUCT_EVENTS;
      out = m_ev[eb + idx];
      return(true);
     }

   bool GetLastEvent(const int tfIdx, const ENUM_HB_LAYER layer, const ENUM_HB_EVENT_TYPE type,
                     SHB_StructEvent &out) const
     {
      int sl = Slot(tfIdx, layer);
      int eb = EvBase(tfIdx, layer);
      int n = m_slot[sl].evCount;
      for(int k = 0; k < n; k++)
        {
         int idx = ((m_slot[sl].evHead - 1 - k) % HB_MAX_STRUCT_EVENTS
                    + HB_MAX_STRUCT_EVENTS) % HB_MAX_STRUCT_EVENTS;
         if(m_ev[eb + idx].type == type)
           {
            out = m_ev[eb + idx];
            return(true);
           }
        }
      return(false);
     }

   int EventCount(const int tfIdx, const ENUM_HB_LAYER layer) const
     { return(m_slot[Slot(tfIdx, layer)].evCount); }

   //--- persistence helpers (M): events survive via StateStore ------
   bool GetEventAt(const int tfIdx, const ENUM_HB_LAYER layer, const int k, SHB_StructEvent &out) const
     {
      int sl = Slot(tfIdx, layer);
      if(k < 0 || k >= m_slot[sl].evCount)
         return(false);
      int eb = EvBase(tfIdx, layer);
      int idx = ((m_slot[sl].evHead - 1 - k) % HB_MAX_STRUCT_EVENTS
                 + HB_MAX_STRUCT_EVENTS) % HB_MAX_STRUCT_EVENTS;
      out = m_ev[eb + idx];
      return(true);
     }

   void ClearEvents(const int tfIdx, const ENUM_HB_LAYER layer)
     {
      int sl = Slot(tfIdx, layer);
      m_slot[sl].evCount = 0;
      m_slot[sl].evHead  = 0;
     }

   void AddEventRaw(const int tfIdx, const ENUM_HB_LAYER layer, const SHB_StructEvent &e)
     {
      int sl = Slot(tfIdx, layer);
      int eb = EvBase(tfIdx, layer);
      int idx = m_slot[sl].evHead % HB_MAX_STRUCT_EVENTS;
      m_ev[eb + idx] = e;
      m_slot[sl].evHead++;
      if(m_slot[sl].evCount < HB_MAX_STRUCT_EVENTS)
         m_slot[sl].evCount++;
     }

   //--- phase state for persistence (M) ------------------------------
   bool GetSlotState(const int tfIdx, const ENUM_HB_LAYER layer, SHB_PhaseSlot &out) const
     {
      out = m_slot[Slot(tfIdx, layer)];
      return(true);
     }

   void SetSlotState(const int tfIdx, const ENUM_HB_LAYER layer, const SHB_PhaseSlot &in)
     { m_slot[Slot(tfIdx, layer)] = in; }
  };

#endif // HUBOT_PHASEANALYZER_MQH
