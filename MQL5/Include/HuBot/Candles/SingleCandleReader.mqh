//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Candles/SingleCandleReader.mqh                |
//| HuBot Part 3: soft single-candle traits (section 3.3).           |
//|                                                                  |
//| Every trait has strength 0..1 (D34) - a candle can carry several |
//| traits at once. Only REJECT_* is promoted directly to a story;   |
//| the rest feed the story detectors (3.4).                         |
//+------------------------------------------------------------------+
#ifndef HUBOT_SINGLECANDLEREADER_MQH
#define HUBOT_SINGLECANDLEREADER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\ParamLibrary.mqh>

//--- HB_Norm / HB_Clamp01 live in Config.mqh (shared by all detectors)

//+------------------------------------------------------------------+
//| CHB_SingleCandleReader - traits per closed candle + read ring.    |
//+------------------------------------------------------------------+
class CHB_SingleCandleReader
  {
private:
   SHB_CandleRead m_ring[HB_TF_COUNT * HB_CANDLE_RING];
   long           m_head[HB_TF_COUNT];
   int            m_filled[HB_TF_COUNT];
   int            m_cap[HB_TF_COUNT];

public:
   void Init(const int capM5, const int capM15, const int capM30)
     {
      int caps[3];
      caps[0] = capM5; caps[1] = capM15; caps[2] = capM30;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_cap[t]    = caps[t];
         m_head[t]   = 0;
         m_filled[t] = 0;
        }
     }

   //+---------------------------------------------------------------+
   //| traits for one closed candle (3.3 table) - bearish = mirror    |
   //+---------------------------------------------------------------+
   void Read(const SHB_Candle &c, const SHB_Params &p, SHB_CandleRead &out)
     {
      out.traits       = 0;
      out.rejectUp     = 0.0;
      out.rejectDown   = 0.0;
      out.indecision   = 0.0;
      out.momentumUp   = 0.0;
      out.momentumDown = 0.0;

      bool doji = (c.bodyRatio < p.dojiBodyRatio);
      if(doji)
         out.traits |= HB_CT_DOJI;
      if(c.isClimax)
         out.traits |= HB_CT_CLIMAX;
      if(c.isSpike)
         out.traits |= HB_CT_SPIKE;

      //--- REJECT_UP: long lower wick, close up top, small body (3.3)
      if(c.lowerWickRatio >= p.rejWickLo && c.closePos >= p.rejCloseLo
         && c.bodyRatio <= p.rejBodyMax && c.wickRank >= p.rejRankLo)
        {
         out.rejectUp = 0.40 * HB_Norm(c.lowerWickRatio, p.rejWickLo, p.rejWickHi)
                        + 0.25 * HB_Norm(c.closePos, p.rejCloseLo, p.rejCloseHi)
                        + 0.20 * HB_Norm(c.wickRank, p.rejRankLo, p.rejRankHi)
                        + 0.15 * HB_Norm(c.rangeRel, p.rejRangeLo, p.rejRangeHi);
         out.traits |= HB_CT_REJECT_UP;
        }

      //--- REJECT_DOWN: exact mirror (closePos <= 1 - rejCloseLo = 0.40)
      double mcp = 1.0 - c.closePos;
      if(c.upperWickRatio >= p.rejWickLo && c.closePos <= 1.0 - p.rejCloseLo
         && c.bodyRatio <= p.rejBodyMax && c.wickRank >= p.rejRankLo)
        {
         out.rejectDown = 0.40 * HB_Norm(c.upperWickRatio, p.rejWickLo, p.rejWickHi)
                          + 0.25 * HB_Norm(mcp, p.rejCloseLo, p.rejCloseHi)
                          + 0.20 * HB_Norm(c.wickRank, p.rejRankLo, p.rejRankHi)
                          + 0.15 * HB_Norm(c.rangeRel, p.rejRangeLo, p.rejRangeHi);
         out.traits |= HB_CT_REJECT_DOWN;
        }

      //--- INDECISION: tiny body with real wicks (or a doji)
      if(c.bodyRatio <= p.indecBodyMax
         && ((c.lowerWickRatio >= p.indecWickMin && c.upperWickRatio >= p.indecWickMin) || doji))
        {
         out.indecision = 1.0 - HB_Norm(c.bodyRatio, p.indecBodyLo, p.indecBodyMax);
         out.traits |= HB_CT_INDECISION;
        }

      //--- MOMENTUM_UP: big body, closes at the top, normal+ range
      if(c.bodyRatio >= p.momBodyGate && c.closePos >= p.momCloseGate
         && c.rangeRel >= p.momRangeGate)
        {
         out.momentumUp = 0.40 * HB_Norm(c.bodyRatio, p.momBodyGate, p.momBodyHi)
                          + 0.30 * HB_Norm(c.closePos, p.momCloseGate, p.momCloseHi)
                          + 0.30 * HB_Norm(c.rangeRel, p.momRangeGate, p.momRangeHi);
         out.traits |= HB_CT_MOMENTUM_UP;
        }

      //--- MOMENTUM_DOWN: mirror (closes at the bottom)
      if(c.bodyRatio >= p.momBodyGate && c.closePos <= 1.0 - p.momCloseGate
         && c.rangeRel >= p.momRangeGate)
        {
         out.momentumDown = 0.40 * HB_Norm(c.bodyRatio, p.momBodyGate, p.momBodyHi)
                            + 0.30 * HB_Norm(mcp, p.momCloseGate, p.momCloseHi)
                            + 0.30 * HB_Norm(c.rangeRel, p.momRangeGate, p.momRangeHi);
         out.traits |= HB_CT_MOMENTUM_DN;
        }
     }

   //+---------------------------------------------------------------+
   //| compute + store the read of a freshly closed candle            |
   //+---------------------------------------------------------------+
   void OnClosedBar(const int t, const SHB_Candle &c, const SHB_Params &p)
     {
      if(t < 0 || t >= HB_TF_COUNT || m_cap[t] < 1)
         return;
      SHB_CandleRead r;
      Read(c, p, r);
      int slot = (int)(m_head[t] % m_cap[t]);
      m_ring[t * HB_CANDLE_RING + slot] = r;
      m_head[t]++;
      if(m_filled[t] < m_cap[t])
         m_filled[t]++;
     }

   void Reset(const int t)
     {
      if(t >= 0 && t < HB_TF_COUNT)
        {
         m_head[t] = 0; m_filled[t] = 0;
        }
     }

   bool GetRead(const int t, const int shiftClosed, SHB_CandleRead &out) const
     {
      if(t < 0 || t >= HB_TF_COUNT || shiftClosed < 1 || shiftClosed > m_filled[t])
         return(false);
      int slot = (int)(((m_head[t] - shiftClosed) % m_cap[t] + m_cap[t]) % m_cap[t]);
      out = m_ring[t * HB_CANDLE_RING + slot];
      return(true);
     }
  };

#endif // HUBOT_SINGLECANDLEREADER_MQH
