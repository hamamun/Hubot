//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/ReversalStateMachine.mqh                               |
//| HuBot - Part 4, section 4.12: CHB_ReversalSM, the reversal engine |
//| facade. Orchestrates SetupScanner, RealityChecks, CautionRules,   |
//| ProofTracker, SetupBook and ShadowAudit on every closed M5 bar.   |
//| Reads only section L inputs (structure + candle reading); never   |
//| sends an order, never draws on the chart.                          |
//|                                                                    |
//| Replay (WarmUp, D48): runs the same pipeline per historical M5    |
//| bar with bar-shift-scoped reads and completionTime-filtered       |
//| stories (no future bars). Two documented warm-up approximations:  |
//| PriorMove/evidence aggregates read the latest state (Part 3 does  |
//| not expose as-of queries) - the LIVE path is fully look-ahead     |
//| free; C1's sweep term and C2 terms use those aggregates during    |
//| replay only. Any setup reaching CONFIRMED in replay becomes       |
//| EXPIRED with reason HISTORICAL (never executable; AnalogStats     |
//| registration arrives with Part 6).                                |
//+------------------------------------------------------------------+
#ifndef HUBOT_REVERSAL_STATEMACHINE_MQH
#define HUBOT_REVERSAL_STATEMACHINE_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\CandleReader.mqh>
#include <HuBot\Confirmations\ConfAggregator.mqh>
#include <HuBot\RiskManager.mqh>
#include <HuBot\AnalogStats.mqh>
#include <HuBot\Reversal\SetupBook.mqh>
#include <HuBot\Reversal\SetupScanner.mqh>
#include <HuBot\Reversal\RealityChecks.mqh>
#include <HuBot\Reversal\CautionRules.mqh>
#include <HuBot\Reversal\ProofTracker.mqh>
#include <HuBot\Reversal\ShadowAudit.mqh>

#define HB_DEC_SLOTS 32

//+------------------------------------------------------------------+
//| CHB_ReversalSM (4.12, exact interface)                             |
//+------------------------------------------------------------------+
class CHB_ReversalSM
  {
private:
   CHB_DataManager       *m_data;
   CHB_InstrumentProfile *m_prof;
   CHB_ParamLibrary      *m_lib;
   CHB_Calibrator        *m_cal;
   CHB_StructureEngine   *m_struct;
   CHB_CandleReader      *m_candles;
   CHB_ConfAggregator    *m_ind;
   CHB_RiskManager       *m_risk;
   CHB_AnalogStats       *m_analogs;   // Part 6 (6.2.2): CONFIRMED -> samples
   CHB_Logger            *m_log;
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   SHB_Params             m_p5;

   CHB_SetupBook      m_book;
   CHB_SetupScanner   m_scanner;
   CHB_RealityChecks  m_checks;
   CHB_CautionRules   m_caution;
   CHB_ProofTracker   m_proofs;
   CHB_ShadowAudit    m_shadow;

   bool     m_replay;
   bool     m_liveSet;
   datetime m_liveStart;
   bool     m_newsLogged;
   int      m_restoredN;   // setups restored from disk before a replay

   //--- state-change queue for the Controller's decisions CSV (4.15)
   SHB_Setup m_dec[HB_DEC_SLOTS];
   string    m_decEv[HB_DEC_SLOTS];
   int       m_decN;

   //--- funnel counters (4.15 OnTester report)
   int    m_fCreated, m_fW2C, m_fC2F, m_fConfExpired, m_fInv, m_fExpired, m_fClosed;
   int    m_fTierN[4];
   double m_fTierSum[4];
   int    m_fWaitHit[5];
   int    m_fCautHit[8];

   int Tfi(const ENUM_TIMEFRAMES tf) const
     {
      if(tf == PERIOD_M15) return(1);
      if(tf == PERIOD_M30) return(2);
      return(0);
     }

   void Push(const SHB_Setup &s, const string ev)
     {
      //--- funnel bookkeeping covers the whole run (replay + live)
      if(ev == "WATCHING") m_fCreated++;
      else if(ev == "CANDIDATE") m_fW2C++;
      else if(ev == "CONFIRMED") m_fC2F++;
      else if(ev == "EXPIRED")
        {
         if(s.endReason == "HISTORICAL" || s.endReason == "conflict-loser"
            || s.endReason == "no-confirm-window")
            m_fConfExpired++;
         else
            m_fExpired++;
        }
      else if(ev == "INVALIDATED") m_fInv++;
      else if(ev == "CLOSED") m_fClosed++;
      if(ev == "CONFIRMED" || ev == "ACTIVE")
        {
         m_fTierN[(int)s.tier]++;
         m_fTierSum[(int)s.tier] += s.confidence;
        }
      //--- waits and cautions by type (for the funnel report)
      for(int b = 0; b < 5; b++)
         if((s.waitMask & (1 << b)) != 0)
            m_fWaitHit[b]++;
      for(int b = 0; b < 8; b++)
         if((s.cautionMask & (1 << b)) != 0)
            m_fCautHit[b]++;
      //--- 4.15: every state change goes to the Experts log
      //|  (time is the log stamp; format: dir event, id, anchor, scores, reason)
      if(m_log != NULL)
        {
         string why = "";
         if(ev == "EXPIRED" || ev == "INVALIDATED" || ev == "CLOSED")
            why = " : " + s.endReason;
         m_log.Info("REV " + (s.direction > 0 ? "BUY " : "SELL ") + ev
                    + " id=" + IntegerToString(s.id)
                    + " anchor=" + IntegerToString(s.anchorId)
                    + " conf=" + DoubleToString(s.confidence, 1)
                    + " (PA " + DoubleToString(s.paScore, 1)
                    + ", IND " + DoubleToString(s.indScore, 1) + ")"
                    + why + (s.reasons != "" ? " | " + s.reasons : ""));
        }
      //--- replay state changes are not decisions (D48); the HISTORICAL
      //|  expiry is the exception - the audit trail for no-trade-on-past
      if(m_replay && !(ev == "EXPIRED" && s.endReason == "HISTORICAL"))
         return;
      int slot;
      if(m_decN < HB_DEC_SLOTS)
         slot = m_decN++;
      else
         slot = 0;   // ring: oldest decision row dropped (documented)
      m_dec[slot] = s;
      m_decEv[slot] = ev;
     }

   //--- last closed M5 bar time
   datetime LastBarTime()
     {
      SHB_Candle c;
      if(m_candles.GetCandle(PERIOD_M5, 1, c))
         return(c.time);
      return(TimeCurrent());
     }

   //--- W1: an isSpike candle on M5 or M15 at this bar (4.7.2)
   bool DetectSpike(const datetime now)
     {
      SHB_Story tmp[8];
      for(int tfi = 0; tfi < 2; tfi++)
        {
         ENUM_TIMEFRAMES tf = (tfi == 0) ? PERIOD_M5 : PERIOD_M15;
         int n = m_candles.GetStories(tf, 4, tmp, 8);
         for(int i = 0; i < n; i++)
            if(tmp[i].isSpike
               && tmp[i].firstBarTime >= now - PeriodSeconds(PERIOD_M15)
               && tmp[i].firstBarTime <= now)
               return(true);
        }
      return(false);
     }

   //--- G1 location for a candidate (band poke/proximity as in 4.4)
   bool SetupAtLocation(const SHB_Setup &s, const datetime now)
     {
      int t = 0;
      double thick = m_cal.ZoneThickRef(Tfi(PERIOD_M15));
      double poke = thick, prox = m_p5.locProximityMult * thick;
      if(s.anchorKind == HB_ANCHOR_ZONE)
        {
         SHB_Zone z;
         if(m_struct.GetZoneById(s.anchorId, z))
            poke = MathMax(z.penetrationHigh, thick);
        }
      return(m_scanner.AtLocation(s, poke, prox, now));
     }

   //--- tier from confidence (4.6): B 65-74, A 75-84, A+ >= 85
   ENUM_HB_TIER TierOf(const double conf) const
     {
      if(conf >= m_p5.tierAPlusCutoff) return(HB_TIER_APLUS);
      if(conf >= m_p5.tierACutoff)     return(HB_TIER_A);
      if(conf >= m_p5.confirmThreshold) return(HB_TIER_B);
      return(HB_TIER_NONE);
     }

   //--- refresh PA + IND + confidence for a setup (state unchanged)
   void RefreshScores(const int idx, const datetime now, const int barShift)
     {
      SHB_Setup s;
      if(!m_book.Get(idx, s))
         return;
      //--- caution ledger first (it sets the effective threshold)
      SHB_MapContext ctx = m_struct.GetContext(s.direction);
      //--- 4.11 fields: live alignment / reversal class (CSV + Part 5 read these)
      s.alignment     = ctx.alignment;
      s.reversalClass = ctx.reversalClass;
      int failAdd = m_scanner.AnchorThresholdAdd(s.anchorKind, s.anchorId,
                                                 s.direction, now);
      SHB_Caution acct;
      m_risk.GetAccountCaution(acct);
      SHB_IndicatorResult ind = m_ind.Evaluate(s.direction, s);
      m_caution.ApplyCaution(s, ctx.alignment, failAdd,
                             ind.thresholdAdd, ind.riskMult, acct, now);
      m_caution.SetIndicatorWait(s, ind.waitMask, now);
      m_book.Put(idx, s);
      //--- price-action score
      m_checks.Evaluate(idx, now, barShift);
      //--- blend (4.6): 0.70 PA + 0.30 IND
      if(!m_book.Get(idx, s))
         return;
      s.indScore    = ind.score;
      for(int i = 0; i < 7; i++)
         s.indS[i]   = ind.s[i];
      s.confidence  = m_p5.blendPA * s.paScore + m_p5.blendIND * ind.score;
      s.tier        = TierOf(s.confidence);
      s.lastUpdateTime = now;
      m_book.Put(idx, s);
     }

   //--- apply the 4.9 invalidation rules to one setup; true if it fired
   bool CheckInvalidation(const int idx, const SHB_Setup &s, const datetime now,
                          const SHB_Candle &bar, const double buf)
     {
      //--- close beyond the candidate extreme against the direction
      if(s.state == HB_SS_CANDIDATE || s.state == HB_SS_CONFIRMED
         || s.state == HB_SS_ACTIVE)
        {
         if(s.direction > 0 && bar.close < s.candidateExtreme - buf)
           {
            m_book.SetState(idx, HB_SS_INVALIDATED, now, "close-beyond-extreme");
            return(true);
           }
         if(s.direction < 0 && bar.close > s.candidateExtreme + buf)
           {
            m_book.SetState(idx, HB_SS_INVALIDATED, now, "close-beyond-extreme");
            return(true);
           }
        }
      //--- anchor zone broken/archived or swing taken out by a close
      if(s.anchorKind == HB_ANCHOR_ZONE)
        {
         SHB_Zone z;
         if(!m_struct.GetZoneById(s.anchorId, z)
            || z.state == HB_ZONE_BROKEN || z.state == HB_ZONE_ARCHIVED)
           {
            m_book.SetState(idx, HB_SS_INVALIDATED, now, "anchor-broken");
            return(true);
           }
        }
      else if(s.anchorKind == HB_ANCHOR_SWING)
        {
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
                    {
                     m_book.SetState(idx, HB_SS_INVALIDATED, now, "anchor-swept");
                     return(true);
                    }
                 }
           }
         if(!found)
           {
            m_book.SetState(idx, HB_SS_INVALIDATED, now, "anchor-swept");
            return(true);
           }
        }
      //--- after CONFIRMED: a CHOCH against the direction on M15 main
      if(s.state == HB_SS_CONFIRMED || s.state == HB_SS_ACTIVE)
        {
         ENUM_HB_EVENT_TYPE against = (s.direction > 0) ? HB_EVT_CHOCH_DOWN
                                                        : HB_EVT_CHOCH_UP;
         SHB_StructEvent e;
         if(m_struct.GetLastEvent(PERIOD_M15, HB_LAYER_MAIN, against, e)
            && e.time > s.confirmTime)
           {
            m_book.SetState(idx, HB_SS_INVALIDATED, now, "choch-against");
            return(true);
           }
        }
      return(false);
     }

   //+---------------------------------------------------------------+
   //| 4.3.1 band lapse: close beyond the 78.6% retracement or an M15 |
   //| CHoCH against the trend kills an existing pullback setup      |
   //+---------------------------------------------------------------+
   bool PullbackLapsed(const SHB_Setup &s)
     {
      if(s.anchorKind != HB_ANCHOR_PULLBACK)
         return(false);
      //--- band width = (0.618 - 0.382) x amplitude -> recover the leg
      double width = s.anchorUpper - s.anchorLower;
      if(width <= 0)
         return(false);
      double amp      = width / (m_p5.fibHigh - m_p5.fibLow);
      double endPrice = (s.direction > 0)
                        ? s.anchorUpper + m_p5.fibLow * amp
                        : s.anchorLower - m_p5.fibLow * amp;
      SHB_Candle c;
      if(m_candles.GetCandle(PERIOD_M5, 1, c))
        {
         if(s.direction > 0 && c.close < endPrice - m_p5.fibLapse * amp)
            return(true);
         if(s.direction < 0 && c.close > endPrice + m_p5.fibLapse * amp)
            return(true);
        }
      //--- M15 CHoCH against the trend since the band was created
      ENUM_HB_EVENT_TYPE against = (s.direction > 0) ? HB_EVT_CHOCH_DOWN : HB_EVT_CHOCH_UP;
      SHB_StructEvent ev;
      if(m_struct.GetLastEvent(PERIOD_M15, HB_LAYER_MAIN, against, ev)
         && ev.time >= s.createdTime)
         return(true);
      return(false);
     }

   //--- conflict rule (4.10): both directions CONFIRMED within margin
   void HandleConflicts(const int idx, const datetime now)
     {
      SHB_Setup s;
      if(!m_book.Get(idx, s) || s.state != HB_SS_CONFIRMED)
         return;
      int oppIdx = -1;
      for(int i = 0; i < m_book.Count(); i++)
        {
         SHB_Setup o;
         if(!m_book.Get(i, o))
            continue;
         if(o.state == HB_SS_CONFIRMED && o.direction == -s.direction)
            oppIdx = i;
        }
      if(oppIdx < 0)
        {
         //--- no conflict: make sure W3 is not lingering
         if((s.waitMask & HB_WAIT_CONFLICT) != 0)
           {
            s.waitMask &= ~HB_WAIT_CONFLICT;
            m_book.Put(idx, s);
           }
         return;
        }
      SHB_Setup o;
      m_book.Get(oppIdx, o);
      double gap = MathAbs(s.confidence - o.confidence);
      if(gap < m_p5.conflictMargin)
        {
         //--- neither proceeds until one leads by the margin
         m_caution.SetWait(s, HB_WAIT_CONFLICT, m_p5.confirmedHoldBars, now);
         m_book.Put(idx, s);
         m_book.Get(oppIdx, o);
         m_caution.SetWait(o, HB_WAIT_CONFLICT, m_p5.confirmedHoldBars, now);
         m_book.Put(oppIdx, o);
        }
      else
        {
         //--- one leads: the weaker expires (CONFLICT_LOSER)
         int loser = (s.confidence < o.confidence) ? idx : oppIdx;
         int leader = (loser == idx) ? oppIdx : idx;
         m_book.SetState(loser, HB_SS_EXPIRED, now, "CONFLICT_LOSER");
         SHB_Setup l;
         if(m_book.Get(loser, l))
            Push(l, "EXPIRED");
         m_book.Get(leader, l);
         if((l.waitMask & HB_WAIT_CONFLICT) != 0)
           {
            l.waitMask &= ~HB_WAIT_CONFLICT;
            m_book.Put(leader, l);
           }
        }
     }

   //+------------------------------------------------------------------+
   //| EvalBar: the full per-bar pipeline (4.2 steps 4+5, 4.4, 4.8)     |
   //+------------------------------------------------------------------+
   void EvalBar(const datetime now, const int barShift)
     {
      SHB_Params p = m_p5;
      SHB_Candle bar;
      bool haveBar = m_candles.GetCandle(PERIOD_M5, barShift, bar);
      double buf = MathMax(p.breakMinSpreadMult * m_cal.MedSpread(0),
                           p.breakLegFrac * m_cal.MedLegAmp(0));

      //--- shadow audit advances with this closed bar (never orders)
      if(haveBar)
         m_shadow.OnNewBar(bar, now);

      //--- session/weekend gap larger than MaxBarGapPeriods: non-ACTIVE expire
      if(haveBar && barShift + 1 <= 96)
        {
         SHB_Candle prev;
         if(m_candles.GetCandle(PERIOD_M5, barShift + 1, prev))
            if((long)bar.time - (long)prev.time
               > (long)p.maxBarGapPeriods * PeriodSeconds(PERIOD_M5))
              {
               for(int i = 0; i < m_book.Count(); i++)
                 {
                  SHB_Setup g;
                  if(!m_book.Get(i, g))
                     continue;
                  if(g.state == HB_SS_WATCHING || g.state == HB_SS_CANDIDATE
                     || g.state == HB_SS_CONFIRMED)
                    {
                     m_book.SetState(i, HB_SS_EXPIRED, now, "gap-expired");
                     Push(g, "EXPIRED");
                    }
                 }
              }
        }

      //--- anchors -> new WATCHING setups (4.3.2) and W4 pauses
      m_scanner.Scan(now, barShift);
      //--- decision rows for state changes fired inside Scan (4.15):
      //|  WATCHING creation and the replaced-lower-score EXPIRED
      for(int e = 0; e < m_scanner.EventCount(); e++)
        {
         int eid = 0;
         string eev;
         if(m_scanner.GetEvent(e, eid, eev))
           {
            int j = m_book.FindById(eid);
            SHB_Setup g;
            if(j >= 0 && m_book.Get(j, g))
               Push(g, eev);
           }
        }
      m_scanner.ApplyPauses(now);

      //--- per-setup evaluation
      for(int idx = 0; idx < m_book.Count(); idx++)
        {
         SHB_Setup s;
         if(!m_book.Get(idx, s))
            continue;
         if(!m_book.IsLive(s.state))
            continue;
         //--- during a replay, never touch setups restored from disk
         if(m_replay && idx < m_restoredN)
            continue;

         //--- band lapse (4.3.1): the anchor itself is gone
         if((s.state == HB_SS_WATCHING || s.state == HB_SS_CANDIDATE
             || s.state == HB_SS_CONFIRMED)
            && PullbackLapsed(s))
           {
            m_book.SetState(idx, HB_SS_INVALIDATED, now, "ANCHOR_LAPSED");
            m_scanner.NoteInvalidation(s.direction, s.anchorKind, s.anchorId, now);
            m_book.Get(idx, s);
            Push(s, "INVALIDATED");
            continue;
           }

         //--- 4.9 invalidations (immediate)
         if(CheckInvalidation(idx, s, now, bar, buf))
           {
            m_book.Get(idx, s);
            m_scanner.NoteInvalidation(s.direction, s.anchorKind, s.anchorId, now);
            Push(s, "INVALIDATED");
            continue;
           }
         //--- failed retest invalidates (4.5 / 4.9)
         int r = m_checks.UpdateRetest(idx, now, barShift);
         if(r == 2)
           {
            m_book.Get(idx, s);
            m_scanner.NoteInvalidation(s.direction, s.anchorKind, s.anchorId, now);
            Push(s, "INVALIDATED");
            continue;
           }
         //--- W1 spike wait
         if(DetectSpike(now))
           {
            m_book.Get(idx, s);
            m_caution.SetWait(s, HB_WAIT_SPIKE, p.spikeCooldownBars, now);
            m_book.Put(idx, s);
           }
         //--- W2 news: live only; no calendar API yet -> log once (OPEN-11)
         if(!m_replay && !m_newsLogged)
           {
            m_log.Info("NEWS wait not available (calendar cannot be mapped) - skipped (OPEN-11)");
            m_newsLogged = true;
           }

         if(s.state == HB_SS_WATCHING)
           {
            int mask = m_scanner.WatchFailMask(idx, now);
            if(mask == 0)
              {
               if(m_scanner.RecordCandidateData(idx, now, barShift))
                 {
                  RefreshScores(idx, now, barShift);
                  SHB_Setup c;
                  if(m_book.Get(idx, c) && c.state == HB_SS_WATCHING
                     && c.confidence >= p.candidateThreshold)
                    {
                     m_scanner.CommitCandidate(idx, now);
                     if(m_book.Get(idx, c))
                        Push(c, "CANDIDATE");
                    }
                 }
              }
            m_book.Get(idx, s);   // reload after possible changes
           }

         if(s.state == HB_SS_CANDIDATE)
           {
            RefreshScores(idx, now, barShift);
            m_book.Get(idx, s);
            //--- refresh P1..P5 + confirmLevel (uses the caution mask set above
            //|  for the AGAINST_STRONG M15-main P1 rule)
            m_proofs.UpdateProofs(idx, now, barShift);
            m_book.Get(idx, s);
            //--- shadow: G1..G3 pass, base score reached, held by wait/caution
            bool locOk = SetupAtLocation(s, now);
            string gwhy;
            bool g123 = m_proofs.Gates123(idx, locOk, now, gwhy);
            m_shadow.Consider(s, g123, s.confidence, now,
                              haveBar ? bar.close : s.candidateExtreme);
            //--- gates G1..G4 -> CONFIRMED
            string why;
            if(m_proofs.GatesPass(idx, locOk, now, why))
              {
               if(m_replay && (!m_liveSet || now <= m_liveStart))
                 {
                  //--- D48: CONFIRMED during replay is never executable
                  m_book.Get(idx, s);
                  s.historical = true;
                  s.confirmTime = now;    // gates-passed moment (6.2.2)
                  m_book.Put(idx, s);
                  m_book.SetState(idx, HB_SS_EXPIRED, now, "HISTORICAL");
                  m_book.Get(idx, s);
                  Push(s, "EXPIRED");
                  //--- 6.2.2: history replay sample (never executable)
                  m_analogs.RegisterConfirmed(s, haveBar ? bar.close : s.candidateExtreme, true);
                 }
               else
                 {
                  m_book.SetState(idx, HB_SS_CONFIRMED, now, "gates-pass");
                  m_book.Get(idx, s);
                  Push(s, "CONFIRMED");
                  string dirName = (s.direction > 0 ? "BUY" : "SELL");
                  m_log.Info(dirName + " CONFIRMED conf " + DoubleToString(s.confidence, 0)
                             + " (PA " + DoubleToString(s.paScore, 0)
                             + ", IND " + DoubleToString(s.indScore, 0)
                             + "): " + s.reasons);
                  //--- Part 5 (5.12): reference trade for every CONFIRMED setup
                  m_shadow.RecordReference(s, m_ind.Evaluate(s.direction, s),
                                           now, haveBar ? bar.close : s.candidateExtreme);
                  //--- 6.2.2: live sample (pending until its window closes)
                  m_analogs.RegisterConfirmed(s, haveBar ? bar.close : s.candidateExtreme, false);
                 }
              }
            m_book.Get(idx, s);
           }

         if(s.state == HB_SS_CONFIRMED)
           {
            RefreshScores(idx, now, barShift);
            HandleConflicts(idx, now);
            m_book.Get(idx, s);
           }

         //--- wait expiry (every wait has a maximum duration)
         m_book.Get(idx, s);
         if(m_caution.WaitExpired(idx, s, now))
            m_book.Put(idx, s);
        }

      //--- mark setups opposite to an ACTIVE trade (4.10)
      for(int i = 0; i < m_book.Count(); i++)
        {
         SHB_Setup s;
         if(!m_book.Get(i, s) || !m_book.IsLive(s.state))
            continue;
         bool activeOpp = false;
         if(s.state != HB_SS_ACTIVE)
            activeOpp = (m_book.FindActiveOpposite(s.direction) >= 0);
         if(s.oppositeToActive != activeOpp)
           {
            s.oppositeToActive = activeOpp;
            m_book.Put(i, s);
           }
        }

      //--- age-based expiry (4.9): watch 144, candidate 36, confirmed 12
      m_book.EvictExpired(now, p.watchMaxBars, p.confirmWindowBars,
                           p.confirmedHoldBars, m_replay ? m_restoredN : 0);
      //--- queue age expiries for the CSV/log (endReason set this bar)
      for(int i = 0; i < m_book.Count(); i++)
        {
         SHB_Setup s;
         if(!m_book.Get(i, s))
            continue;
         if((s.state == HB_SS_EXPIRED) && s.endTime == now
            && (s.endReason == "watch-expired" || s.endReason == "no-confirm-window"
                || s.endReason == "not-executed" || s.endReason == "replaced-lower-score"))
            Push(s, "EXPIRED");
        }
     }

public:
   //+------------------------------------------------------------------+
   //| 4.12 Init (exact signature)                                       |
   //+------------------------------------------------------------------+
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *profile,
             CHB_ParamLibrary *lib, CHB_Calibrator *cal,
             CHB_StructureEngine *structure, CHB_CandleReader *candles,
             CHB_ConfAggregator *indicators, CHB_RiskManager *risk,
             CHB_AnalogStats *analogs, CHB_Logger *log)
     {
      m_data = data; m_prof = profile; m_lib = lib; m_cal = cal;
      m_struct = structure; m_candles = candles; m_ind = indicators;
      m_risk = risk; m_analogs = analogs; m_log = log;
      if(m_data == NULL || m_prof == NULL || m_lib == NULL || m_cal == NULL
         || m_struct == NULL || m_candles == NULL || m_ind == NULL
         || m_risk == NULL || m_analogs == NULL || m_log == NULL)
         return(false);
      m_cls = m_prof.Class();
      m_p5 = m_lib.Get(m_cls, PERIOD_M5);
      m_replay = false; m_liveSet = false; m_liveStart = 0; m_newsLogged = false;
      m_restoredN = 0;
      m_decN = 0;
      m_fCreated = m_fW2C = m_fC2F = m_fConfExpired = m_fInv = m_fExpired = m_fClosed = 0;
      for(int i = 0; i < 4; i++) { m_fTierN[i] = 0; m_fTierSum[i] = 0; }
      for(int i = 0; i < 5; i++) m_fWaitHit[i] = 0;
      for(int i = 0; i < 8; i++) m_fCautHit[i] = 0;
      bool ok = true;
      ok = m_book.Init(m_log) && ok;
      ok = m_scanner.Init(m_struct, m_candles, m_cal, m_lib, &m_book, m_cls, m_log) && ok;
      ok = m_checks.Init(m_struct, m_candles, m_cal, m_lib, &m_book, m_cls, m_log) && ok;
      ok = m_caution.Init(m_lib, m_cls, m_log) && ok;
      ok = m_proofs.Init(m_struct, m_candles, m_cal, m_lib, &m_book, m_cls, m_log) && ok;
      ok = m_shadow.Init(m_cal, m_lib, m_cls, _Symbol, m_log) && ok;
      return(ok);
     }

   //+------------------------------------------------------------------+
   //| WarmUp: replay mode (4.10 / D48)                                  |
   //+------------------------------------------------------------------+
   bool WarmUp()
     {
      m_replay = true;
      int depth = m_p5.warmupBars;
      if(depth < 144)
         depth = 144;
      for(int sh = depth; sh >= 1; sh--)
        {
         SHB_Candle c;
         if(!m_candles.GetCandle(PERIOD_M5, sh, c))
            continue;
         EvalBar(c.time, sh);
        }
      m_replay = false;
      if(m_log != NULL)
         m_log.Info("REVERSAL warm-up replay done (depth=" + IntegerToString(depth)
                    + ") setups=" + IntegerToString(m_book.Count()));
      return(true);
     }

   void SetLiveStart(const datetime t)
     {
      m_liveStart = t;
      m_liveSet = true;
      m_replay = false;
     }

   //+------------------------------------------------------------------+
   //| OnNewBar: full evaluation on M5; M15/M30 only refresh caches     |
   //| (the caches live in StructureEngine/CandleReader, so nothing to  |
   //| do here for those timeframes)                                    |
   //+------------------------------------------------------------------+
   void OnNewBar(const ENUM_TIMEFRAMES tf)
     {
      if(tf != PERIOD_M5)
         return;
      datetime now = LastBarTime();
      EvalBar(now, 1);
     }

   //+------------------------------------------------------------------+
   //| queries and hand-off (4.10 / 4.12)                                |
   //+------------------------------------------------------------------+
   int GetSetups(SHB_Setup &out[], const int maxCount, const bool activeOnly = true)
     {
      int n = 0;
      for(int i = 0; i < m_book.Count() && n < maxCount; i++)
        {
         SHB_Setup s;
         if(!m_book.Get(i, s))
            continue;
         if(activeOnly && !m_book.IsLive(s.state))
            continue;
         out[n++] = s;
        }
      return(n);
     }

   bool GetSetupById(const int id, SHB_Setup &out)
     {
      int idx = m_book.FindById(id);
      if(idx < 0)
         return(false);
      return(m_book.Get(idx, out));
     }

   //--- best executable CONFIRMED after the conflict rule; HISTORICAL
   //|  setups are never returned
   bool GetBestConfirmed(SHB_Setup &out)
     {
      int best = -1;
      double bestConf = -1;
      for(int i = 0; i < m_book.Count(); i++)
        {
         SHB_Setup s;
         if(!m_book.Get(i, s))
            continue;
         if(s.state != HB_SS_CONFIRMED || s.historical || s.waitMask != 0)
            continue;
         if(s.confidence > bestConf)
           { bestConf = s.confidence; best = i; }
        }
      if(best < 0)
         return(false);
      return(m_book.Get(best, out));
     }

   void MarkActive(const int setupId, const ulong ticket)
     {
      int idx = m_book.FindById(setupId);
      if(idx < 0)
         return;
      SHB_Setup s;
      if(!m_book.Get(idx, s))
         return;
      s.state = HB_SS_ACTIVE;
      s.ticket = ticket;
      s.lastUpdateTime = TimeCurrent();
      m_book.Put(idx, s);
      Push(s, "ACTIVE");
      if(m_log != NULL)
         m_log.Info("SETUP " + IntegerToString(s.id) + " -> ACTIVE ticket="
                    + IntegerToString((long)ticket)
                    + " conf=" + DoubleToString(s.confidence, 1)
                    + " tier-risk=" + DoubleToString(s.riskMult, 2));
     }

   void MarkClosed(const int setupId, const double resultR, const string reason)
     {
      int idx = m_book.FindById(setupId);
      if(idx < 0)
         return;
      SHB_Setup s;
      if(!m_book.Get(idx, s))
         return;
      s.state = HB_SS_CLOSED;
      s.resultR = resultR;
      s.endReason = reason;
      s.endTime = TimeCurrent();
      s.lastUpdateTime = s.endTime;
      m_book.Put(idx, s);
      Push(s, "CLOSED");
      if(m_log != NULL)
         m_log.Info("SETUP " + IntegerToString(s.id) + " CLOSED R="
                    + DoubleToString(resultR, 2) + " reason=" + reason);
     }

   //--- 4.9 re-evaluation for an ACTIVE setup (Part 7 early exit)
   bool IsStillValid(const int setupId, string &reason)
     {
      int idx = m_book.FindById(setupId);
      reason = "";
      if(idx < 0)
        { reason = "unknown setup"; return(false); }
      SHB_Setup s;
      if(!m_book.Get(idx, s))
        { reason = "read failed"; return(false); }
      if(s.state != HB_SS_ACTIVE)
        { reason = "not active"; return(false); }
      SHB_Candle bar;
      if(!m_candles.GetCandle(PERIOD_M5, 1, bar))
        { reason = "no bar"; return(true); }
      double buf = MathMax(m_p5.breakMinSpreadMult * m_cal.MedSpread(0),
                           m_p5.breakLegFrac * m_cal.MedLegAmp(0));
      if(s.direction > 0 && bar.close < s.candidateExtreme - buf)
        { reason = "close-beyond-extreme"; }
      else if(s.direction < 0 && bar.close > s.candidateExtreme + buf)
        { reason = "close-beyond-extreme"; }
      else if(s.anchorKind == HB_ANCHOR_ZONE)
        {
         SHB_Zone z;
         if(!m_struct.GetZoneById(s.anchorId, z)
            || z.state == HB_ZONE_BROKEN || z.state == HB_ZONE_ARCHIVED)
            reason = "anchor-broken";
        }
      if(reason != "")
        {
         m_book.SetState(idx, HB_SS_INVALIDATED, TimeCurrent(), reason);
         m_book.Get(idx, s);
         m_scanner.NoteInvalidation(s.direction, s.anchorKind, s.anchorId,
                                    TimeCurrent());
         Push(s, "INVALIDATED");
         return(false);
        }
      reason = "valid";
      return(true);
     }

   //+------------------------------------------------------------------+
   //| persistence (4.14)                                                |
   //+------------------------------------------------------------------+
   bool SaveState(const int fileHandle)
     {
      bool ok = m_book.SaveState(fileHandle);
      ok = m_scanner.SaveState(fileHandle) && ok;
      return(ok);
     }

   bool LoadState(const int fileHandle)
     {
      bool foundBook = false, foundFail = false;
      bool ok = m_book.LoadState(fileHandle, foundBook);
      ok = m_scanner.LoadState(fileHandle, foundFail) && ok;
      //--- 4.14: invalidation/expiry are re-applied on the next EvalBar;
      //|  a restored CONFIRMED setup ages out via ConfirmedHoldBars
      if(foundBook)
         m_restoredN = m_book.Count();
      if((foundBook || foundFail) && m_log != NULL)
         m_log.Info("REVERSAL state restored (" + IntegerToString(m_book.Count())
                    + " setups)");
      return(ok);
     }

   //+------------------------------------------------------------------+
   //| verification output (4.15): drain state-change rows               |
   //+------------------------------------------------------------------+
   int DrainDecisions(SHB_Setup &out[], string &events[], const int maxCount)
     {
      int n = m_decN;
      if(n > maxCount)
         n = maxCount;
      for(int i = 0; i < n; i++)
        {
         out[i] = m_dec[i];
         events[i] = m_decEv[i];
        }
      m_decN = 0;
      return(n);
     }

   //--- funnel counters for the OnTester report (4.15)
   void FunnelCounts(int &created, int &w2c, int &c2f, int &confExp,
                     int &inv, int &exp, int &closed,
                     int &tierN[], double &tierSum[],
                     int &waitHit[], int &cautHit[])
     {
      created = m_fCreated; w2c = m_fW2C; c2f = m_fC2F;
      confExp = m_fConfExpired; inv = m_fInv; exp = m_fExpired; closed = m_fClosed;
      for(int i = 0; i < 4; i++) { tierN[i] = m_fTierN[i]; tierSum[i] = m_fTierSum[i]; }
      for(int i = 0; i < 5; i++) waitHit[i] = m_fWaitHit[i];
      for(int i = 0; i < 8; i++) cautHit[i] = m_fCautHit[i];
     }

   CHB_SetupBook *Book() { return(GetPointer(m_book)); }
   CHB_ShadowAudit *Shadow() { return(GetPointer(m_shadow)); }
  };

#endif // HUBOT_REVERSAL_STATEMACHINE_MQH
