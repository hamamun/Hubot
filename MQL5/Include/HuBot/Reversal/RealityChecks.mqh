//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Reversal/RealityChecks.mqh                             |
//| HuBot - Part 4, section 4.5: the seven reality checks and the     |
//| price-action score PA = sum(w_i x c_i), 0..100. Also the retest   |
//| definition of 4.5 (retestDone/retestHeld) feeding C6. Every check  |
//| is stored as an SHB_RealityCheck row so decisions stay explainable|
//| Self-test: C1 uses zone score / swing amplitude / band amplitude  |
//| with the breakRisk discount; C3 uses rawStrength only (never      |
//| contextual); C4 counts only post-extreme events with the 0.5/0.8/ |
//| 1.0 layer values; C5 = follow + speed; C7 = alignment table;      |
//| retest: touch + correct close + next bar not through = HELD,      |
//| close through by BreakBuffer = FAILED (invalidates).              |
//+------------------------------------------------------------------+
#ifndef HUBOT_REVERSAL_REALITYCHECKS_MQH
#define HUBOT_REVERSAL_REALITYCHECKS_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\CandleReader.mqh>
#include <HuBot\Reversal\SetupBook.mqh>

//+------------------------------------------------------------------+
//| CHB_RealityChecks                                                  |
//+------------------------------------------------------------------+
class CHB_RealityChecks
  {
private:
   CHB_StructureEngine *m_struct;
   CHB_CandleReader    *m_candles;
   CHB_Calibrator      *m_cal;
   CHB_ParamLibrary    *m_lib;
   CHB_SetupBook       *m_book;
   CHB_Logger          *m_log;
   SHB_Params           m_ptf[3];

   //--- retest tracking per book slot (indices are stable in the book)
   int      m_rsId[HB_MAX_SETUPS];
   datetime m_rsStart[HB_MAX_SETUPS];
   bool     m_rsPending[HB_MAX_SETUPS];

   int Tfi(const ENUM_TIMEFRAMES tf) const
     {
      if(tf == PERIOD_M15) return(1);
      if(tf == PERIOD_M30) return(2);
      return(0);
     }

   double BreakBuffer(const ENUM_TIMEFRAMES tf) const
     {
      int t = Tfi(tf);
      double a = m_ptf[t].breakMinSpreadMult * m_cal.MedSpread(t);
      double b = m_ptf[t].breakLegFrac * m_cal.MedLegAmp(t);
      return(MathMax(a, b));
     }

   ENUM_HB_CHECK_RESULT Res(const double c) const
     {
      if(c >= 0.70) return(HB_CHK_PASS);
      if(c >= 0.40) return(HB_CHK_PARTIAL);
      return(HB_CHK_FAIL);
     }

   //--- C4: structure break after candidateExtremeTime (4.5)
   double C4Value(const SHB_Setup &s)
     {
      if(s.candidateExtremeTime == 0)
         return(0.0);
      double best = 0.0;
      ENUM_HB_EVENT_TYPE want[3];
      if(s.direction > 0)
        { want[0] = HB_EVT_CHOCH_UP; want[1] = HB_EVT_BOS_UP; want[2] = HB_EVT_RANGE_BREAK_UP; }
      else
        { want[0] = HB_EVT_CHOCH_DOWN; want[1] = HB_EVT_BOS_DOWN; want[2] = HB_EVT_RANGE_BREAK_DOWN; }
      //--- (tf, layer, points) per 4.5
      ENUM_TIMEFRAMES tfs[3]     = { PERIOD_M5,  PERIOD_M5,  PERIOD_M15 };
      ENUM_HB_LAYER   layers[3]  = { HB_LAYER_MINOR, HB_LAYER_MAIN, HB_LAYER_MAIN };
      double          pts[3]     = { 0.5, 0.8, 1.0 };
      SHB_StructEvent ev[64];
      for(int combo = 0; combo < 3; combo++)
        {
         int n = m_struct.GetEvents(tfs[combo], layers[combo], ev, 64);
         for(int i = 0; i < n; i++)
           {
            if(ev[i].time <= s.candidateExtremeTime)
               continue;
            for(int w = 0; w < 3; w++)
               if(ev[i].type == want[w] && pts[combo] > best)
                  best = pts[combo];
           }
        }
      return(best);
     }

   //--- C5 follow term (4.5): confirmed supporting stories or a
   //|  same-direction DISPLACEMENT, best followStrength
   double FollowTerm(const SHB_Setup &s, const datetime now)
     {
      double best = 0.0;
      SHB_Story tmp[32];
      for(int tfi = 0; tfi < 2; tfi++)
        {
         ENUM_TIMEFRAMES tf = (tfi == 0) ? PERIOD_M15 : PERIOD_M5;
         int n = m_candles.GetStories(tf, m_ptf[0].confirmWindowBars, tmp, 32);
         for(int i = 0; i < n; i++)
           {
            if(tmp[i].direction != s.direction)
               continue;
            if(tmp[i].completionTime != 0 && tmp[i].completionTime > now)
               continue;
            if(tmp[i].followStatus == HB_FOLLOW_CONFIRMED && tmp[i].followStrength > best)
               best = tmp[i].followStrength;
            if(tmp[i].type == HB_ST_DISPLACEMENT && tmp[i].followStrength > best)
               best = tmp[i].followStrength;
           }
        }
      return(HB_Clamp01(best));
     }

   //--- C5 speed term (4.5): moved-away distance x reaction speed
   double SpeedTerm(const SHB_Setup &s, const datetime now, const int barShift = 1)
     {
      if(s.candidateExtremeTime == 0)
         return(0.0);
      int barsSince = (int)((now - s.candidateExtremeTime) / 60);
      if(barsSince < 1)
         barsSince = 1;
      double bestClose = s.candidateExtreme;
      for(int shift = barShift; shift < barShift + 96; shift++)
        {
         SHB_Candle c;
         if(!m_candles.GetCandle(PERIOD_M5, shift, c))
            break;
         if(c.time <= s.candidateExtremeTime)
            break;
         if(s.direction > 0)
            bestClose = MathMax(bestClose, c.close);
         else
            bestClose = MathMin(bestClose, c.close);
        }
      double moved = (s.direction > 0)
                     ? (bestClose - s.candidateExtreme)
                     : (s.candidateExtreme - bestClose);
      double medLeg = m_cal.MedLegAmp(Tfi(PERIOD_M15));
      double legsAway = (medLeg > 0) ? moved / medLeg : 0.0;
      double spd = HB_Norm(legsAway, 0.3, 1.2)
                   * HB_Clamp01((double)m_ptf[0].reactionFastBars / (double)barsSince);
      return(HB_Clamp01(spd));
     }

   //--- C1 location bracket (4.5): zone / swing / band variants
   double C1Bracket(const SHB_Setup &s, const double sweepTerm)
     {
      double medLeg = m_cal.MedLegAmp(Tfi(PERIOD_M15));
      if(s.anchorKind == HB_ANCHOR_ZONE)
        {
         SHB_Zone z;
         if(!m_struct.GetZoneById(s.anchorId, z))
            return(0.0);
         double zoneScoreNorm = HB_Clamp01(z.score / 100.0);
         return(HB_Clamp01(0.75 * zoneScoreNorm + 0.25 * HB_Clamp01(sweepTerm)));
        }
      if(s.anchorKind == HB_ANCHOR_SWING)
        {
         double ratio = (medLeg > 0) ? s.anchorScore / medLeg : 1.0;
         return(HB_Clamp01(0.6 * HB_Norm(ratio, 1.0, 2.5)));
        }
      //--- pullback band
      double ratio = (medLeg > 0) ? s.anchorScore / medLeg : 1.0;
      return(HB_Clamp01(0.5 * HB_Norm(ratio, 1.0, 2.5)));
     }

   //--- C7 alignment table (4.5 / 4.13)
   double C7Value(const int direction, const ENUM_HB_ALIGNMENT a) const
     {
      if(a == HB_ALIGN_SUPPORTS)      return(m_ptf[0].alignSupports);
      if(a == HB_ALIGN_NEUTRAL)       return(m_ptf[0].alignNeutral);
      if(a == HB_ALIGN_AGAINST)       return(m_ptf[0].alignAgainst);
      if(a == HB_ALIGN_AGAINST_STRONG)return(m_ptf[0].alignAgainstStrong);
      return(m_ptf[0].alignNeutral);
     }

   string AlignName(const ENUM_HB_ALIGNMENT a) const
     {
      if(a == HB_ALIGN_SUPPORTS) return("SUPPORTS");
      if(a == HB_ALIGN_NEUTRAL) return("NEUTRAL");
      if(a == HB_ALIGN_AGAINST) return("AGAINST");
      if(a == HB_ALIGN_AGAINST_STRONG) return("AGAINST_STRONG");
      return("?");
     }

public:
   CHB_RealityChecks()
     {
      m_struct = NULL; m_candles = NULL; m_cal = NULL; m_lib = NULL;
      m_book = NULL; m_log = NULL;
      for(int i = 0; i < HB_MAX_SETUPS; i++)
        { m_rsId[i] = -1; m_rsStart[i] = 0; m_rsPending[i] = false; }
     }

   bool Init(CHB_StructureEngine *st, CHB_CandleReader *cd, CHB_Calibrator *cal,
             CHB_ParamLibrary *lib, CHB_SetupBook *book,
             const ENUM_HB_INSTRUMENT_CLASS cls, CHB_Logger *log)
     {
      m_struct = st; m_candles = cd; m_cal = cal; m_lib = lib;
      m_book = book; m_log = log;
      for(int i = 0; i < HB_MAX_SETUPS; i++)
        { m_rsId[i] = -1; m_rsStart[i] = 0; m_rsPending[i] = false; }
      for(int t = 0; t < 3; t++)
         m_ptf[t] = m_lib.Get(cls,
                              (t == 0) ? PERIOD_M5 : (t == 1) ? PERIOD_M15 : PERIOD_M30);
      return(m_struct != NULL && m_candles != NULL && m_cal != NULL
             && m_lib != NULL && m_book != NULL);
     }

   //+------------------------------------------------------------------+
   //| Evaluate: compute c1..c7, PA and the check rows for one setup    |
   //+------------------------------------------------------------------+
   bool Evaluate(const int idx, const datetime now, const int barShift = 1)
     {
      SHB_Setup s;
      if(!m_book.Get(idx, s))
         return(false);

      SHB_Evidence ev15 = m_candles.GetEvidence(PERIOD_M15, s.direction,
                                                m_ptf[0].confirmWindowBars);
      SHB_Evidence ev5  = m_candles.GetEvidence(PERIOD_M5, s.direction,
                                                m_ptf[0].confirmWindowBars);
      SHB_Evidence ev30 = m_candles.GetEvidence(PERIOD_M30, s.direction,
                                                m_ptf[0].confirmWindowBars);

      double c[7];
      string note[7];

      //--- C1 location (18)
      c[0] = HB_Clamp01(C1Bracket(s, ev15.sweepLevelTerm)
                        * (1.0 - 0.5 * s.breakRisk));
      note[0] = "brk=" + DoubleToString(s.breakRisk, 2)
                + " lq=" + IntegerToString((int)s.locationQuality);

      //--- C2 something to reverse (12) - Part 3 terms, anchor tf
      c[1] = HB_Clamp01(0.5 * ev15.priorMoveTerm + 0.5 * ev15.exhaustionTerm);
      note[1] = "prior=" + DoubleToString(ev15.priorMoveTerm, 2)
                + " exh=" + DoubleToString(ev15.exhaustionTerm, 2);

      //--- C3 candle evidence (15) - rawStrength only, never contextual
      c[2] = HB_Clamp01(m_ptf[0].evidM15 * ev15.rawStrength
                        + m_ptf[0].evidM5 * ev5.rawStrength
                        + m_ptf[0].evidM30 * ev30.rawStrength);
      note[2] = "raw15=" + DoubleToString(ev15.rawStrength, 2)
                + " raw5=" + DoubleToString(ev5.rawStrength, 2)
                + " raw30=" + DoubleToString(ev30.rawStrength, 2);

      //--- C4 structure break (20)
      c[3] = C4Value(s);
      note[3] = "evt=" + DoubleToString(c[3], 1);

      //--- C5 follow-through and speed (12)
      double follow = FollowTerm(s, now);
      double speed  = SpeedTerm(s, now, barShift);
      c[4] = HB_Clamp01(0.5 * follow + 0.5 * speed);
      note[4] = "follow=" + DoubleToString(follow, 2)
                + " spd=" + DoubleToString(speed, 2);

      //--- C6 retest (8)
      c[5] = s.retestHeld ? 1.0 : 0.0;
      note[5] = s.retestHeld ? "held" : (s.retestDone ? "failed" : "none");

      //--- C7 higher-timeframe alignment (15)
      SHB_MapContext ctx = m_struct.GetContext(s.direction);
      c[6] = C7Value(s.direction, ctx.alignment);
      note[6] = AlignName(ctx.alignment);

      //--- PA = sum(w_i x c_i), weights sum to 100
      double w[7];
      w[0] = m_ptf[0].wtC1; w[1] = m_ptf[0].wtC2; w[2] = m_ptf[0].wtC3;
      w[3] = m_ptf[0].wtC4; w[4] = m_ptf[0].wtC5; w[5] = m_ptf[0].wtC6;
      w[6] = m_ptf[0].wtC7;
      double pa = 0;
      for(int i = 0; i < 7; i++)
         pa += w[i] * c[i];

      s.paScore = pa;
      for(int i = 0; i < 7; i++)
         s.comp[i] = c[i];

      //--- check rows (4.5 reality-check log)
      string names[7] = {"C1 location", "C2 prior-move/exhaustion", "C3 candle evidence",
                         "C4 structure break", "C5 follow/speed", "C6 retest",
                         "C7 HTF alignment"};
      s.checkCount = 7;
      for(int i = 0; i < 7; i++)
        {
         s.checks[i].name      = names[i];
         s.checks[i].result    = (i == 5 && !s.retestDone && !s.retestHeld)
                                 ? HB_CHK_NA : Res(c[i]);
         s.checks[i].points    = c[i] * w[i];
         s.checks[i].maxPoints = w[i];
         s.checks[i].note      = note[i];
        }
      s.lastUpdateTime = now;
      return(m_book.Put(idx, s));
     }

   //+------------------------------------------------------------------+
   //| UpdateRetest: the retest definition of section 4.5, per closed   |
   //| M5 bar. Returns 0 = nothing, 1 = held, 2 = failed (invalidates)  |
   //+------------------------------------------------------------------+
   int UpdateRetest(const int idx, const datetime now, const int barShift = 1)
     {
      if(idx < 0 || idx >= HB_MAX_SETUPS)
         return(0);
      SHB_Setup s;
      if(!m_book.Get(idx, s))
         return(0);
      //--- slot reuse: reset the tracking when the setup id changes
      if(m_rsId[idx] != s.id)
        {
         m_rsId[idx] = s.id;
         m_rsStart[idx] = 0;
         m_rsPending[idx] = false;
        }
      if(s.confirmLevel == 0 || s.retestDone)
         return(0);
      if(m_rsStart[idx] == 0)
         m_rsStart[idx] = now;    // the break is observed on this bar
      if(now - m_rsStart[idx] > (datetime)(m_ptf[0].retestWindowBars * 60))
         return(0);               // window over: C6 stays 0

      SHB_Candle c;
      if(!m_candles.GetCandle(PERIOD_M5, barShift, c))
         return(0);
      double buf  = BreakBuffer(PERIOD_M5);
      double prox = m_ptf[0].retestProximityMult * m_cal.ZoneThickRef(Tfi(PERIOD_M5));
      double lvl  = s.confirmLevel;

      //--- failed: a close back through the level by BreakBuffer
      bool failed = (s.direction > 0) ? (c.close < lvl - buf)
                                      : (c.close > lvl + buf);
      if(failed)
        {
         s.retestDone = true;
         s.retestHeld = false;
         s.lastUpdateTime = now;
         m_book.Put(idx, s);
         if(m_log != NULL)
            m_log.Info("SETUP " + IntegerToString(s.id) + " RETEST FAILED level="
                       + DoubleToString(lvl, 5));
         return(2);
        }

      //--- touch: reach within proximity and close on the correct side
      bool touch = (s.direction > 0)
                   ? (c.low <= lvl + prox && c.close > lvl)
                   : (c.high >= lvl - prox && c.close < lvl);

      if(touch)
        {
         if(m_rsPending[idx])
           {
            //--- second consecutive acceptable bar after the touch
            s.retestDone = true;
            s.retestHeld = true;
            s.lastUpdateTime = now;
            m_book.Put(idx, s);
            if(m_log != NULL)
               m_log.Info("SETUP " + IntegerToString(s.id) + " RETEST HELD level="
                          + DoubleToString(lvl, 5));
            return(1);
           }
         m_rsPending[idx] = true;
         return(0);   // wait for the next bar
        }

      if(m_rsPending[idx])
        {
         //--- the bar after the touch did not close through -> held
         s.retestDone = true;
         s.retestHeld = true;
         s.lastUpdateTime = now;
         m_book.Put(idx, s);
         if(m_log != NULL)
            m_log.Info("SETUP " + IntegerToString(s.id) + " RETEST HELD level="
                       + DoubleToString(lvl, 5));
         return(1);
        }
      return(0);
     }
  };

#endif // HUBOT_REVERSAL_REALITYCHECKS_MQH
