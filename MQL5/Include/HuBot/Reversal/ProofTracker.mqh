//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Reversal/ProofTracker.mqh                             |
//| HuBot - Part 4, section 4.8: proofs P1..P5 and gates G1..G4.      |
//| P1 structure (mandatory), P2 follow-through, P3 no-new-extreme,   |
//| P4 retest held, P5 reaction. G3 = P1 AND (1 + extraProofs) of     |
//| P2..P5; with the AGAINST_STRONG caution P1 must be an M15 main    |
//| event. Never orders; readings only. Self-test: proofs measured    |
//| only after candidateExtremeTime; P3 needs a CONFIRMED M5 minor    |
//| swing beyond BreakBuffer; P5 = favorable close - extreme >=       |
//| ReactionMinLegs x median leg within ReactionBars; G1..G4 each     |
//| block on its own; below-65 stays CANDIDATE (G4).                  |
//+------------------------------------------------------------------+
#ifndef HUBOT_REVERSAL_PROOFTRACKER_MQH
#define HUBOT_REVERSAL_PROOFTRACKER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\CandleReader.mqh>
#include <HuBot\Reversal\SetupBook.mqh>

//+------------------------------------------------------------------+
//| CHB_ProofTracker                                                   |
//+------------------------------------------------------------------+
class CHB_ProofTracker
  {
private:
   CHB_StructureEngine *m_struct;
   CHB_CandleReader    *m_candles;
   CHB_Calibrator      *m_cal;
   CHB_ParamLibrary    *m_lib;
   CHB_SetupBook       *m_book;
   CHB_Logger          *m_log;
   SHB_Params           m_ptf[3];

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

   int CountBits(const int mask) const
     {
      int n = 0;
      for(int i = 0; i < 5; i++)
         if((mask & (1 << i)) != 0)
            n++;
      return(n);
     }

   //--- P1: a direction event after candidateExtremeTime (4.8)
   bool FindP1(const SHB_Setup &s, double &level)
     {
      if(s.candidateExtremeTime == 0)
         return(false);
      bool m15MainOnly = ((s.cautionMask & HB_CAUTION_ALIGN_STRONG) != 0);
      ENUM_HB_EVENT_TYPE want[3];
      if(s.direction > 0)
        { want[0] = HB_EVT_CHOCH_UP; want[1] = HB_EVT_BOS_UP; want[2] = HB_EVT_RANGE_BREAK_UP; }
      else
        { want[0] = HB_EVT_CHOCH_DOWN; want[1] = HB_EVT_BOS_DOWN; want[2] = HB_EVT_RANGE_BREAK_DOWN; }
      ENUM_TIMEFRAMES tfs[3]    = { PERIOD_M5,  PERIOD_M5,  PERIOD_M15 };
      ENUM_HB_LAYER   layers[3] = { HB_LAYER_MINOR, HB_LAYER_MAIN, HB_LAYER_MAIN };
      SHB_StructEvent ev[64];
      for(int combo = 0; combo < 3; combo++)
        {
         if(m15MainOnly && !(tfs[combo] == PERIOD_M15 && layers[combo] == HB_LAYER_MAIN))
            continue;   // caution: P1 must come from an M15 main-layer event
         int n = m_struct.GetEvents(tfs[combo], layers[combo], ev, 64);
         for(int i = 0; i < n; i++)   // newest first
           {
            if(ev[i].time <= s.candidateExtremeTime)
               break;
            for(int w = 0; w < 3; w++)
               if(ev[i].type == want[w])
                 {
                  level = ev[i].level;
                  return(true);
                 }
           }
        }
      return(false);
     }

   //--- P2: a completed supporting story, or a same-dir DISPLACEMENT
   bool FindP2(const SHB_Setup &s, const datetime now)
     {
      SHB_Story tmp[32];
      for(int tfi = 0; tfi < 2; tfi++)
        {
         ENUM_TIMEFRAMES tf = (tfi == 0) ? PERIOD_M15 : PERIOD_M5;
         int n = m_candles.GetStories(tf, m_ptf[0].confirmWindowBars, tmp, 32);
         for(int i = 0; i < n; i++)
           {
            if(tmp[i].direction != s.direction)
               continue;
            if(tmp[i].completionTime != 0 && tmp[i].completionTime <= now)
               return(true);
            if(tmp[i].type == HB_ST_DISPLACEMENT)
               return(true);
           }
        }
      return(false);
     }

   //--- P3: a confirmed M5 minor swing after the extreme, beyond BreakBuffer
   bool FindP3(const SHB_Setup &s)
     {
      if(s.candidateExtremeTime == 0)
         return(false);
      double buf = BreakBuffer(PERIOD_M5);
      SHB_Swing sw[64];
      int n = m_struct.GetSwings(PERIOD_M5, HB_LAYER_MINOR, sw, 64, false);
      for(int i = 0; i < n; i++)
        {
         if(sw[i].status != HB_SWING_CONFIRMED)
            continue;
         if(sw[i].confirmedTime <= s.candidateExtremeTime)
            continue;
         if(s.direction > 0 && sw[i].price > s.candidateExtreme + buf)
            return(true);
         if(s.direction < 0 && sw[i].price < s.candidateExtreme - buf)
            return(true);
        }
      return(false);
     }

   //--- P5: favorable close - extreme >= ReactionMinLegs x median leg,
   //|  within ReactionBars M5 bars of the extreme (4.8)
   bool FindP5(const SHB_Setup &s, const datetime now, const int barShift)
     {
      if(s.candidateExtremeTime == 0)
         return(false);
      int barsSince = (int)((now - s.candidateExtremeTime) / 60);
      if(barsSince > m_ptf[0].reactionBars)
         return(false);
      double medLeg = m_cal.MedLegAmp(Tfi(PERIOD_M15));
      double need   = m_ptf[0].reactionMinLegs * medLeg;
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
      return(moved >= need);
     }

public:
   CHB_ProofTracker()
     {
      m_struct = NULL; m_candles = NULL; m_cal = NULL; m_lib = NULL;
      m_book = NULL; m_log = NULL;
     }

   bool Init(CHB_StructureEngine *st, CHB_CandleReader *cd, CHB_Calibrator *cal,
             CHB_ParamLibrary *lib, CHB_SetupBook *book,
             const ENUM_HB_INSTRUMENT_CLASS cls, CHB_Logger *log)
     {
      m_struct = st; m_candles = cd; m_cal = cal; m_lib = lib;
      m_book = book; m_log = log;
      for(int t = 0; t < 3; t++)
         m_ptf[t] = m_lib.Get(cls,
                              (t == 0) ? PERIOD_M5 : (t == 1) ? PERIOD_M15 : PERIOD_M30);
      return(m_struct != NULL && m_candles != NULL && m_cal != NULL
             && m_lib != NULL && m_book != NULL);
     }

   //+------------------------------------------------------------------+
   //| UpdateProofs: refresh proofMask + confirmLevel for one setup     |
   //+------------------------------------------------------------------+
   void UpdateProofs(const int idx, const datetime now, const int barShift = 1)
     {
      SHB_Setup s;
      if(!m_book.Get(idx, s))
         return;
      if(s.state != HB_SS_CANDIDATE && s.state != HB_SS_CONFIRMED
         && s.state != HB_SS_ACTIVE)
         return;
      int mask = 0;
      double level = 0;
      if(FindP1(s, level))
        {
         mask |= HB_PROOF_STRUCTURE;
         s.confirmLevel = level;
        }
      if(FindP2(s, now))
         mask |= HB_PROOF_FOLLOW;
      if(FindP3(s))
         mask |= HB_PROOF_HIGHERLOW;
      if(s.retestDone && s.retestHeld)
         mask |= HB_PROOF_RETEST;
      if(FindP5(s, now, barShift))
         mask |= HB_PROOF_REACTION;
      s.proofMask     = mask;
      s.lastUpdateTime = now;
      m_book.Put(idx, s);
     }

   //+------------------------------------------------------------------+
   //| G1..G4 (4.8). locationOk comes from the scanner's location check |
   //| (4.4 condition 1); confidence and caution are already on the     |
   //| setup. Returns false with a reason when any gate fails.          |
   //+------------------------------------------------------------------+
   bool Gates123(const int idx, const bool locationOk, const datetime now,
                  string &why)
     {
      SHB_Setup s;
      if(!m_book.Get(idx, s))
        { why = "no setup"; return(false); }

      //--- G1: anchor still valid and price at the location
      bool anchorOk = true;
      if(s.anchorKind == HB_ANCHOR_ZONE)
        {
         SHB_Zone z;
         if(!m_struct.GetZoneById(s.anchorId, z))
            anchorOk = false;
         else if(z.state == HB_ZONE_BROKEN || z.state == HB_ZONE_ARCHIVED)
            anchorOk = false;
        }
      else if(s.anchorKind == HB_ANCHOR_SWING)
        {
         //--- an anchor swing taken out by a close is no longer valid
         SHB_Swing sw[64];
         bool found = false;
         for(int tfi = 0; tfi < 2 && !found; tfi++)
           {
            ENUM_TIMEFRAMES tf = (tfi == 0) ? PERIOD_M30 : PERIOD_M15;
            int n = m_struct.GetSwings(tf, HB_LAYER_MAIN, sw, 64, false);
            for(int i = 0; i < n; i++)
               if(sw[i].id == s.anchorId)
                 {
                  found = true;
                  if(sw[i].sweptByClose)
                     anchorOk = false;
                 }
           }
         if(!found)
            anchorOk = false;
        }
      if(!anchorOk || !locationOk)
        { why = "G1 anchor/location"; return(false); }

      //--- G2: prior-move rule satisfied
      if(s.priorMoveLegs < m_ptf[0].priorMoveMinLegs)
        { why = "G2 prior-move " + DoubleToString(s.priorMoveLegs, 2); return(false); }

      //--- G3: P1 present AND at least 1 + extraProofs of P2..P5
      if((s.proofMask & HB_PROOF_STRUCTURE) == 0)
        { why = "G3 no P1"; return(false); }
      int others = CountBits(s.proofMask & (HB_PROOF_FOLLOW | HB_PROOF_HIGHERLOW
                                            | HB_PROOF_RETEST | HB_PROOF_REACTION));
      if(others < 1 + s.extraProofs)
        { why = "G3 proofs " + IntegerToString(others) + "/needed "
                + IntegerToString(1 + s.extraProofs); return(false); }

      why = "G1-G3 pass";
      return(true);
     }

   //+------------------------------------------------------------------+
   //| G4 (score and waits) plus G1..G3                                  |
   //+------------------------------------------------------------------+
   bool GatesPass(const int idx, const bool locationOk, const datetime now,
                  string &why)
     {
      if(!Gates123(idx, locationOk, now, why))
         return(false);
      SHB_Setup s;
      if(!m_book.Get(idx, s))
        { why = "no setup"; return(false); }
      if(s.waitMask != 0)
        { why = "G4 wait " + IntegerToString(s.waitMask); return(false); }
      if(s.confidence < s.confirmThresholdEff)
        { why = "G4 conf " + DoubleToString(s.confidence, 1) + "/needed "
                + DoubleToString(s.confirmThresholdEff, 1); return(false); }
      why = "all gates pass";
      return(true);
     }
  };

#endif // HUBOT_REVERSAL_PROOFTRACKER_MQH
