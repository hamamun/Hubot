//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Candles/CandleMetrics.mqh                     |
//| HuBot Part 3: per-closed-candle metrics ring (section 3.2;       |
//| decisions D32, D33).                                              |
//|                                                                  |
//| Every closed candle is measured relative to the symbol's own     |
//| history (Calibrator percentile ranks, D32) and to its recent      |
//| neighbors (local 20-bar medians). Only closed bars are ever read |
//| (D33): shift 1 and older.                                        |
//+------------------------------------------------------------------+
#ifndef HUBOT_CANDLEMETRICS_MQH
#define HUBOT_CANDLEMETRICS_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>

//+------------------------------------------------------------------+
//| CHB_CandleMetrics - one instance owns all three timeframe rings.  |
//+------------------------------------------------------------------+
class CHB_CandleMetrics
  {
private:
   CHB_DataManager        *m_data;
   CHB_InstrumentProfile  *m_prof;
   CHB_ParamLibrary       *m_lib;
   CHB_Calibrator         *m_cal;
   CHB_Logger             *m_log;

   //--- flat rings: base = tfIdx * HB_CANDLE_RING + slot (Part 2 style)
   SHB_Candle m_ring[HB_TF_COUNT * HB_CANDLE_RING];
   long       m_head[HB_TF_COUNT];    // monotonic write counter (next slot = head % cap)
   int        m_filled[HB_TF_COUNT];  // bars ever written, capped at m_cap
   int        m_cap[HB_TF_COUNT];     // min(param candleBufferBars, HB_CANDLE_RING)
   SHB_Params m_ptf[HB_TF_COUNT];     // cached library set per TF
   double     m_tickSize;
   double     m_scratch[HB_CANDLE_RING];  // reusable median scratch (no per-bar alloc)

   //+---------------------------------------------------------------+
   //| median of the previous n closed candles (before the current)   |
   //| field: 0 = range, 1 = body, 2 = tick volume. Returns -1 if no |
   //| previous bars exist yet (caller substitutes a neutral value).  |
   //+---------------------------------------------------------------+
   double MedPrev(const int t, const int field, const int n)
     {
      int have = (int)MathMin((double)n, (double)m_filled[t]);
      if(have <= 0)
         return(-1.0);
      // MQL5 ArraySort takes no count argument: park the unused tail at
      // DBL_MAX so it sorts after the `have` real values (IConfirmation)
      ArrayInitialize(m_scratch, DBL_MAX);
      for(int k = 0; k < have; k++)
        {
         int slot = (int)(((m_head[t] - 1 - k) % m_cap[t] + m_cap[t]) % m_cap[t]);
         const SHB_Candle c = m_ring[t * HB_CANDLE_RING + slot];
         if(field == 0)      m_scratch[k] = c.range;
         else if(field == 1) m_scratch[k] = c.body;
         else                m_scratch[k] = (double)c.tickVolume;
        }
      ArraySort(m_scratch);
      if((have % 2) == 1)
         return(m_scratch[have / 2]);
      return(0.5 * (m_scratch[have / 2 - 1] + m_scratch[have / 2]));
     }

   //+---------------------------------------------------------------+
   //| build the metrics of one closed candle (3.2 table)             |
   //+---------------------------------------------------------------+
   void Build(const MqlRates &cur, const MqlRates &prev, const int t, SHB_Candle &out)
     {
      const SHB_Params p = m_ptf[t];
      out.time        = cur.time;
      out.tf          = m_data.Tf(t);
      out.open        = cur.open;
      out.high        = cur.high;
      out.low         = cur.low;
      out.close       = cur.close;
      out.tickVolume  = cur.tick_volume;
      out.spread      = (int)cur.spread;

      //--- range with the zero-range guard (3.10: never divide by zero)
      out.range = cur.high - cur.low;
      if(out.range <= 0.0)
         out.range = (m_tickSize > 0.0 ? m_tickSize : _Point);
      out.body      = MathAbs(cur.close - cur.open);
      out.bodyRatio = out.body / out.range;
      out.upperWick = cur.high - MathMax(cur.open, cur.close);
      out.lowerWick = MathMin(cur.open, cur.close) - cur.low;
      if(out.upperWick < 0.0) out.upperWick = 0.0;
      if(out.lowerWick < 0.0) out.lowerWick = 0.0;
      out.upperWickRatio = out.upperWick / out.range;
      out.lowerWickRatio = out.lowerWick / out.range;
      out.closePos = (cur.close - cur.low) / out.range;

      //--- direction: 0 for a doji (3.2)
      if(out.bodyRatio < p.dojiBodyRatio)
         out.direction = 0;
      else
         out.direction = (cur.close > cur.open ? 1 : (cur.close < cur.open ? -1 : 0));

      //--- ranks against the symbol's own history (D32)
      out.rangeRank = m_cal.RankRange(t, out.range);
      out.bodyRank  = m_cal.RankBody(t, out.body);
      out.wickRank  = m_cal.RankWick(t, MathMax(out.upperWick, out.lowerWick));
      out.isClimax  = (out.rangeRank >= p.climaxRank);
      out.isSpike   = (out.rangeRank >= p.spikeRank);

      //--- local 20-bar medians of the PREVIOUS candles (3.2)
      int    win  = p.localMedianWindow;
      double medR = MedPrev(t, 0, win);
      double medB = MedPrev(t, 1, win);
      double medV = MedPrev(t, 2, win);
      out.rangeRel = (medR > 0.0 ? out.range / medR : 1.0);
      out.bodyRel  = (medB > 0.0 ? out.body / medB : 1.0);
      out.volRel   = (medV > 0.0 ? (double)out.tickVolume / medV : 1.0);

      //--- spread vs the Calibrator's median spread (the row's own wording)
      double medS = m_cal.MedSpread(t);
      out.spreadRel = (medS > 0.0 ? (double)out.spread / medS : 1.0);

      //--- gap vs the Calibrator's median range (3.2 gapRel)
      double medCR = m_cal.MedRange(t);
      out.gapRel = (medCR > 0.0 ? (cur.open - prev.close) / medCR : 0.0);

      //--- relation to the previous candle
      double ov = MathMin(cur.high, prev.high) - MathMax(cur.low, prev.low);
      out.overlapPrev = (ov > 0.0 ? ov / out.range : 0.0);
      if(out.overlapPrev > 1.0) out.overlapPrev = 1.0;
      out.closeBeyondPrevHigh = (cur.close > prev.high);
      out.closeBeyondPrevLow  = (cur.close < prev.low);
     }

   //+---------------------------------------------------------------+
   //| append the freshly built candle to the ring                    |
   //+---------------------------------------------------------------+
   void Append(const int t, const SHB_Candle &c)
     {
      int slot = (int)(m_head[t] % m_cap[t]);
      m_ring[t * HB_CANDLE_RING + slot] = c;
      m_head[t]++;
      if(m_filled[t] < m_cap[t])
         m_filled[t]++;
     }

public:
   //+---------------------------------------------------------------+
   //| Init: pointers, tick size, cached params, pre-allocated rings  |
   //+---------------------------------------------------------------+
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log)
     {
      m_data = data; m_prof = prof; m_lib = lib; m_cal = cal; m_log = log;
      if(m_data == NULL || m_prof == NULL || m_lib == NULL || m_cal == NULL)
         return(false);
      m_tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(m_tickSize <= 0.0)
         m_tickSize = _Point;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_ptf[t]    = m_lib.Get(m_prof.Class(), m_data.Tf(t));
         m_cap[t]    = (int)MathMin(m_ptf[t].candleBufferBars, (double)HB_CANDLE_RING);
         if(m_cap[t] < 20)
            m_cap[t] = 20;
         m_head[t]   = 0;
         m_filled[t] = 0;
        }
      return(true);
     }

   //+---------------------------------------------------------------+
   //| WarmUp: replay the last cap closed bars, oldest first (D30)    |
   //+---------------------------------------------------------------+
   bool WarmUp()
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_head[t] = 0; m_filled[t] = 0;
         ENUM_TIMEFRAMES tf = m_data.Tf(t);
         int n = m_cap[t];
         MqlRates r[];
         //--- shift 1 = newest closed; fetch n+2 so the oldest fed bar has a prev
         if(!m_data.GetRates(tf, 1, n + 2, r) || ArraySize(r) < n + 2)
            return(false);
         for(int i = n; i >= 0; i--)
           {
            SHB_Candle c;
            Build(r[i], r[i + 1], t, c);
            Append(t, c);
           }
        }
      return(true);
     }

   //+---------------------------------------------------------------+
   //| OnClosedBar: metrics for the bar that just closed (shift 1)    |
   //+---------------------------------------------------------------+
   void OnClosedBar(const int t)
     {
      if(t < 0 || t >= HB_TF_COUNT)
         return;
      ENUM_TIMEFRAMES tf = m_data.Tf(t);
      MqlRates r[];
      if(!m_data.GetRates(tf, 1, 2, r) || ArraySize(r) < 2)
         return;
      SHB_Candle c;
      Build(r[0], r[1], t, c);
      Append(t, c);
     }

   //+---------------------------------------------------------------+
   //| GetCandle: shift 1 = last closed (3.7)                         |
   //+---------------------------------------------------------------+
   bool GetCandle(const int t, const int shiftClosed, SHB_Candle &out) const
     {
      if(t < 0 || t >= HB_TF_COUNT || shiftClosed < 1 || shiftClosed > m_filled[t])
         return(false);
      int slot = (int)(((m_head[t] - shiftClosed) % m_cap[t] + m_cap[t]) % m_cap[t]);
      out = m_ring[t * HB_CANDLE_RING + slot];
      return(true);
     }

   //+---------------------------------------------------------------+
   //| FeedBar: single-bar build + append (facade-driven warm-up, D30)|
   //+---------------------------------------------------------------+
   void FeedBar(const int t, const MqlRates &cur, const MqlRates &prev)
     {
      if(t < 0 || t >= HB_TF_COUNT)
         return;
      SHB_Candle c;
      Build(cur, prev, t, c);
      Append(t, c);
     }

   void Reset(const int t)
     {
      if(t >= 0 && t < HB_TF_COUNT)
        {
         m_head[t]   = 0;
         m_filled[t] = 0;
        }
     }

   int Filled(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_filled[t] : 0); }
   int Capacity(const int t) const { return(t >= 0 && t < HB_TF_COUNT ? m_cap[t] : 0); }
  };

#endif // HUBOT_CANDLEMETRICS_MQH
