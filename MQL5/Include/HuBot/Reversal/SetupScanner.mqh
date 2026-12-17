//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Reversal/SetupScanner.mqh                             |
//| HuBot - Part 4, sections 4.3 and 4.4: finds anchors, creates      |
//| WATCHING setups (creation rule 4.3.2), evaluates the WATCHING to  |
//| CANDIDATE conditions, maintains candidate extremes and the        |
//| failure ledger (4.9). Reads Part 2 (zones/swings/legs/context)    |
//| and Part 3 (stories/evidence/prior move) only. Never orders.      |
//| Self-test: qualified-zone filter (class, tfMask, state, role);    |
//| swing anchors need confirmed+not-swept+amplitude; band anchors    |
//| only with-trend and lapse at 78.6%; creation conditions 1-4;      |
//| competition within 2x thickness; max 3 slots with lowest-WATCHING |
//| replacement; location quality + breakRisk + clutter at creation;  |
//| candidate conditions 1-4 (condition 5 = confidence, facade);      |
//| wick extension vs close invalidation (BreakBuffer).               |
//+------------------------------------------------------------------+
#ifndef HUBOT_REVERSAL_SETUPSCANNER_MQH
#define HUBOT_REVERSAL_SETUPSCANNER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\CandleReader.mqh>
#include <HuBot\Reversal\SetupBook.mqh>
#include <HuBot\Reversal\LocationAssessor.mqh>

#define HB_TFMASK_M5    1
#define HB_TFMASK_M15   2
#define HB_TFMASK_M30   4
#define HB_FAIL_LEDGER  32

//+------------------------------------------------------------------+
//| CHB_SetupScanner                                                  |
//+------------------------------------------------------------------+
class CHB_SetupScanner
  {
private:
   CHB_StructureEngine *m_struct;
   CHB_CandleReader    *m_candles;
   CHB_Calibrator      *m_cal;
   CHB_ParamLibrary    *m_lib;
   CHB_SetupBook       *m_book;
   CHB_Logger          *m_log;
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   SHB_Params           m_ptf[3];

   //--- failure ledger (4.9): same (direction, anchor) history
   struct SFailRec
     {
      int    kind;         // ENUM_HB_ANCHOR_KIND
      int    anchorId;
      int    dir;
      int    failCount;
      datetime lastFail;
      datetime pauseUntil;    // wait W4
      datetime cooldownUntil; // threshold +10
     };
   SFailRec m_fail[HB_FAIL_LEDGER];
   int      m_failN;
   //--- state changes fired during Scan, drained by the facade (4.15 rows)
   int      m_evtN;
   int      m_evtId[16];
   string   m_evtEv[16];

   int Tfi(const ENUM_TIMEFRAMES tf) const
     {
      if(tf == PERIOD_M15) return(1);
      if(tf == PERIOD_M30) return(2);
      return(0);
     }

   int FindFail(const int kind, const int anchorId, const int dir) const
     {
      for(int i = 0; i < m_failN; i++)
         if(m_fail[i].kind == kind && m_fail[i].anchorId == anchorId && m_fail[i].dir == dir)
            return(i);
      return(-1);
     }

   double BreakBuffer(const ENUM_TIMEFRAMES tf) const
     {
      int t = Tfi(tf);
      double a = m_ptf[t].breakMinSpreadMult * m_cal.MedSpread(t);
      double b = m_ptf[t].breakLegFrac * m_cal.MedLegAmp(t);
      return(MathMax(a, b));
     }

   double LocProximity(const int t) const
     { return(m_ptf[t].locProximityMult * m_cal.ZoneThickRef(t)); }

   double AllowedPoke(const SHB_Zone &z, const bool isZone, const int t) const
     {
      double thick = m_cal.ZoneThickRef(t);
      if(isZone)
         return(MathMax(z.penetrationHigh, thick));
      return(thick);
     }

   //--- 4.3.4 location quality at creation
   ENUM_HB_LOC_QUALITY ZoneQuality(const SHB_Zone &z, const bool downgraded) const
     {
      ENUM_HB_ZONE_CLASS c = z.scoreClass;
      if(downgraded && c > HB_ZCLASS_WEAK)
         c = (ENUM_HB_ZONE_CLASS)((int)c - 1);
      if(c == HB_ZCLASS_MAJOR) return(HB_LQ_MAJOR);
      if(c == HB_ZCLASS_STRONG) return(HB_LQ_STRONG);
      if(c == HB_ZCLASS_NORMAL) return(HB_LQ_NORMAL);
      return(HB_LQ_NONE);   // WEAK is not eligible (checked by caller)
     }

   //--- 4.3.5 break risk from how price arrives at the anchor
   double BreakRisk(const int dir, const bool isZone, const SHB_Zone &z,
                    const double anchorMid, const datetime now)
     {
      double impulse = 0.0;
      SHB_Leg legs[64];
      int nl = m_struct.GetLegs(PERIOD_M15, HB_LAYER_MAIN, legs, 64);
      //--- the arriving leg: the latest M15 main leg INTO the anchor
      for(int i = nl - 1; i >= 0; i--)
         if(legs[i].direction == -dir)
           {
            double normEff  = HB_Norm(legs[i].efficiency, 0.5, 0.9);
            double medSpd   = m_cal.MedLegSpeed(Tfi(PERIOD_M15));
            double rank     = (medSpd > 0)
                              ? HB_Clamp01(legs[i].speed / (2.0 * medSpd)) : 0.5;
            double normSpd  = HB_Norm(rank, 0.6, 0.95);
            double fade     = StrongestFading();
            impulse = 0.4 * normEff + 0.3 * normSpd + 0.3 * (1.0 - fade);
            break;
           }
      double weakened = (isZone && z.state == HB_ZONE_WEAKENED) ? 1.0 : 0.0;
      double usedUp   = 0.0;
      if(isZone)
        {
         int recent = 0;
         datetime cut = now - m_ptf[1].usedUpWindowBars
                      * PeriodSeconds(PERIOD_M15);
         for(int k = 0; k < z.touchCount && k < 8; k++)
            if(z.touches[k].time >= cut)
               recent++;
         if(recent >= 3)
            usedUp = 1.0;
        }
      double br = m_ptf[0].brWeightImpulse * impulse
                  + m_ptf[0].brWeightWeakened * weakened
                  + m_ptf[0].brWeightUsedUp * usedUp;
      return(HB_Clamp01(br));
     }

   double StrongestFading()
     {
      double best = 0.0;
      SHB_Story tmp[32];
      for(int tfi = 0; tfi < 2; tfi++)
        {
         ENUM_TIMEFRAMES tf = (tfi == 0) ? PERIOD_M15 : PERIOD_M5;
         int n = m_candles.GetStories(tf, 24, tmp, 32);
         for(int i = 0; i < n; i++)
            if(tmp[i].type == HB_ST_FADING && tmp[i].strength > best)
               best = tmp[i].strength;
        }
      return(best);
     }

   //--- 4.3.6 clutter: other qualified zones near the anchor midpoint
   int Clutter(const int anchorId, const double mid)
     {
      SHB_Zone all[HB_MAX_ZONES_TOTAL];
      int n = m_struct.GetZones(-DBL_MAX, DBL_MAX, 0.0, all);
      double range = m_ptf[1].clutterRangeLegs * m_cal.MedLegAmp(Tfi(PERIOD_M15));
      int cnt = 0;
      for(int i = 0; i < n; i++)
        {
         if(all[i].id == anchorId)
            continue;
         if(all[i].state == HB_ZONE_BROKEN || all[i].state == HB_ZONE_ARCHIVED)
            continue;
         bool down = false;
         if(m_struct.GetEffectiveClass(all[i], down) < HB_ZCLASS_NORMAL)
            continue;
         double zmid = 0.5 * (all[i].lower + all[i].upper);
         if(MathAbs(zmid - mid) <= range)
            cnt++;
        }
      return(cnt);
     }

   //--- creation condition 2: prior move into the anchor (4.3.2)
   //--- 4.3.2 cond2: net move of the last priorMoveBars M15 bars toward the
   //|  anchor, at least priorMoveMinLegs median legs. Reads the newest M15
   //|  bar already closed at the evaluated bar (as-of), so replay evaluation
   //|  never sees future bars; magnitude is absolute, direction is checked
   //|  separately (a buy needs a DOWN move, whose signed net is negative).
   bool PriorMoveInto(const int dir, const int t, const datetime now)
     {
      int bars = m_ptf[t].priorMoveBars;
      if(bars < 1)
         return(false);
      double med = m_cal.MedLegAmp(Tfi(PERIOD_M15));
      if(med <= 0.0)
         return(false);
      const datetime closeTime = now + PeriodSeconds(PERIOD_M5);
      int s1 = 1;
      SHB_Candle c;
      while(s1 < 4000 && m_candles.GetCandle(PERIOD_M15, s1, c))
        {
         if(c.time + PeriodSeconds(PERIOD_M15) <= closeTime)
            break;
         s1++;
        }
      if(!m_candles.GetCandle(PERIOD_M15, s1, c))
         return(false);
      double cNew = c.close;
      if(!m_candles.GetCandle(PERIOD_M15, s1 + bars, c))
         return(false);
      double net = cNew - c.close;
      int moveDir = (net > 0.0 ? 1 : (net < 0.0 ? -1 : 0));
      //--- toward the anchor: for a buy price must have moved DOWN into it
      return(moveDir == -dir && MathAbs(net) / med >= m_ptf[t].priorMoveMinLegs);
     }

   //--- does this anchor already have a live setup (4.3.2 rule 3)?
   bool AnchorTaken(const int kind, const int anchorId, const int dir) const
     {
      for(int i = 0; i < m_book.Count(); i++)
        {
         SHB_Setup s;
         if(!m_book.Get(i, s))
            continue;
         if(s.direction == dir && s.anchorKind == kind && s.anchorId == anchorId
            && m_book.IsLive(s.state))
            return(true);
        }
      return(false);
     }

   //--- nearest live setup of the same cluster (within 2 x thickness)
   int ClusterTaken(const int kind, const int anchorId, const int dir,
                    const double mid) const
     {
      double tol = 2.0 * m_cal.ZoneThickRef(Tfi(PERIOD_M15));
      for(int i = 0; i < m_book.Count(); i++)
        {
         SHB_Setup s;
         if(!m_book.Get(i, s))
            continue;
         if(s.direction != dir || !m_book.IsLive(s.state))
            continue;
         if(s.anchorKind == kind && s.anchorId == anchorId)
            return(i);
         double smid = 0.5 * (s.anchorLower + s.anchorUpper);
         if(MathAbs(smid - mid) <= tol)
            return(i);   // a competing anchor inside the same cluster
        }
      return(-1);
     }

   //--- 4.3.2 rule 4: free slot, else replace the lowest WATCHING
   int PlaceSetup(const int dir, const int kind, const int anchorId,
                  const double lo, const double hi, const double score,
                  const ENUM_HB_LOC_QUALITY lq, const double brisk,
                  const int clutter, const datetime now)
     {
      if(m_book.SlotCount(dir) < m_ptf[0].maxSetupsPerDirection)
         return(m_book.CreateWatching(dir, (ENUM_HB_ANCHOR_KIND)kind, anchorId,
                                      lo, hi, score, now));
      //--- full: replace the lowest-scoring WATCHING only if we score higher
      int lowest = -1;
      double lowScore = 0;
      for(int i = 0; i < m_book.Count(); i++)
        {
         SHB_Setup s;
         if(!m_book.Get(i, s))
            continue;
         if(s.direction == dir && s.state == HB_SS_WATCHING)
            if(lowest < 0 || s.anchorScore < lowScore)
              { lowest = i; lowScore = s.anchorScore; }
        }
      if(lowest >= 0 && score > lowScore)
        {
         SHB_Setup old;
         if(m_book.Get(lowest, old))
            Fire(old.id, "EXPIRED");
         m_book.SetState(lowest, HB_SS_EXPIRED, now, "replaced-lower-score");
         int slot = m_book.CreateWatching(dir, (ENUM_HB_ANCHOR_KIND)kind, anchorId,
                                          lo, hi, score, now);
         if(slot >= 0)
           {
            SHB_Setup s;
            if(m_book.Get(slot, s))
              {
               s.locationQuality = lq;
               s.breakRisk       = brisk;
               s.clutter         = clutter;
               s.riskMult        = HB_QualityRiskMult(lq);
               m_book.Put(slot, s);
              }
           }
         return(slot);
        }
      if(m_log != NULL)
         m_log.Debug("SETUP no slot (dir=" + IntegerToString(dir)
                     + " max=" + IntegerToString(m_ptf[0].maxSetupsPerDirection) + ")");
      return(-1);
     }

   //--- band anchors (4.3.1 pullback): with-trend only
   bool PullbackBand(const int dir, double &lo, double &hi, double &amp)
     {
      SHB_MapContext ctx = m_struct.GetContext(dir);
      if(ctx.alignment != HB_ALIGN_SUPPORTS || ctx.reversalClass != HB_RCLASS_WITH_TREND)
         return(false);
      SHB_Leg legs[64];
      int nl = m_struct.GetLegs(PERIOD_M15, HB_LAYER_MAIN, legs, 64);
      for(int i = nl - 1; i >= 0; i--)
        {
         if(!legs[i].isImpulse || legs[i].direction != dir)
            continue;
         double legAmp = legs[i].amplitude;
         if(legAmp < m_cal.MedLegAmp(Tfi(PERIOD_M15)))
            continue;
         double amp = legAmp;   // used below for the band bounds
         //--- end price of the leg = the ending swing's price
         SHB_Swing sw[64];
         int ns = m_struct.GetSwings(PERIOD_M15, HB_LAYER_MAIN, sw, 64, false);
         double endPrice = 0;
         bool found = false;
         for(int k = 0; k < ns; k++)
            if(sw[k].id == legs[i].endSwingId)
              { endPrice = sw[k].price; found = true; }
         if(!found)
            continue;
         amp = legAmp;
         double f618 = m_ptf[0].fibHigh;    // 0.618
         double f382 = m_ptf[0].fibLow;     // 0.382
         double f786 = m_ptf[0].fibLapse;   // 0.786
         SHB_Candle dummyC;
         bool haveBar = m_candles.GetCandle(PERIOD_M15, 1, dummyC);
         if(dir > 0)
           {
            lo = endPrice - f618 * amp;
            hi = endPrice - f382 * amp;
            //--- lapse: a close beyond the 78.6% retracement
            if(haveBar && dummyC.close < endPrice - f786 * amp)
               return(false);
           }
         else
           {
            lo = endPrice + f382 * amp;
            hi = endPrice + f618 * amp;
            if(haveBar && dummyC.close > endPrice + f786 * amp)
               return(false);
           }
         return(true);
        }
      return(false);
     }

public:
   CHB_SetupScanner()
     {
      m_struct = NULL; m_candles = NULL; m_cal = NULL; m_lib = NULL;
      m_book = NULL; m_log = NULL; m_failN = 0;
     }

   bool Init(CHB_StructureEngine *st, CHB_CandleReader *cd, CHB_Calibrator *cal,
             CHB_ParamLibrary *lib, CHB_SetupBook *book,
             const ENUM_HB_INSTRUMENT_CLASS cls, CHB_Logger *log)
     {
      m_struct = st; m_candles = cd; m_cal = cal; m_lib = lib;
      m_book = book; m_log = log; m_cls = cls;
      m_failN = 0;
      for(int t = 0; t < 3; t++)
         m_ptf[t] = m_lib.Get(cls, (t == 0) ? PERIOD_M5 : (t == 1) ? PERIOD_M15 : PERIOD_M30);
      return(m_struct != NULL && m_candles != NULL && m_cal != NULL
             && m_lib != NULL && m_book != NULL);
     }

   //+------------------------------------------------------------------+
   //| Scan: create WATCHING setups from qualified anchors (4.3.2)      |
   //+------------------------------------------------------------------+
   void Fire(const int id, const string ev)
     {
      if(m_evtN < 16)
        {
         m_evtId[m_evtN] = id;
         m_evtEv[m_evtN] = ev;
         m_evtN++;
        }
     }
   int EventCount() const { return(m_evtN); }
   bool GetEvent(const int i, int &id, string &ev) const
     {
      if(i < 0 || i >= m_evtN)
         return(false);
      id = m_evtId[i];
      ev = m_evtEv[i];
      return(true);
     }

   void Scan(const datetime now, const int barShift = 1)
     {
      m_evtN = 0;
      SHB_Zone zones[HB_MAX_ZONES_TOTAL];
      int nz = m_struct.GetZones(-DBL_MAX, DBL_MAX, 0.0, zones);

      //--- 1) zone anchors, both directions
      for(int i = 0; i < nz; i++)
        {
         if(zones[i].state == HB_ZONE_BROKEN || zones[i].state == HB_ZONE_ARCHIVED)
            continue;
         if((zones[i].tfMask & (HB_TFMASK_M15 | HB_TFMASK_M30)) == 0)
            continue;
         bool down = false;
         ENUM_HB_ZONE_CLASS eff = m_struct.GetEffectiveClass(zones[i], down);
         if(eff < HB_ZCLASS_NORMAL)      // WEAK is not eligible (4.3.4)
            continue;
         for(int d = 0; d < 2; d++)
           {
            int dir = (d == 0) ? +1 : -1;
            //--- role compatible with the direction
            if(dir > 0 && zones[i].role == HB_ROLE_RESISTANCE) continue;
            if(dir < 0 && zones[i].role == HB_ROLE_SUPPORT)     continue;
            TryCreate(dir, HB_ANCHOR_ZONE, zones[i].id,
                      zones[i].lower, zones[i].upper, zones[i].score,
                      ZoneQuality(zones[i], down), now, true, zones[i], barShift);
           }
        }

      //--- 2) swing anchors (main layer, M30 and M15)
      for(int tfi = 0; tfi < 2; tfi++)
        {
         ENUM_TIMEFRAMES tf = (tfi == 0) ? PERIOD_M30 : PERIOD_M15;
         SHB_Swing sw[64];
         int ns = m_struct.GetSwings(tf, HB_LAYER_MAIN, sw, 64, false);
         for(int i = 0; i < ns; i++)
           {
            if(sw[i].status != HB_SWING_CONFIRMED || sw[i].swept)
               continue;
            if(sw[i].amplitudeFromPrev < 1.0 * m_cal.MedLegAmp(Tfi(tf)))
               continue;
            //--- inside a zone? then the zone is the anchor (4.3.1)
            SHB_Zone hit;
            if(m_struct.GetZoneAtPrice(sw[i].price, m_cal.ZoneThickRef(Tfi(tf)), hit))
               continue;
            int dir = (sw[i].type == HB_SWING_LOW) ? +1 : -1;
            ENUM_HB_LOC_QUALITY lq = HB_LQ_SOFT;
            if(sw[i].amplitudeFromPrev >= 2.0 * m_cal.MedLegAmp(Tfi(tf)))
               lq = HB_LQ_NORMAL;              // 4.3.4 upgrade
            TryCreate(dir, HB_ANCHOR_SWING, sw[i].id,
                      MathMin(sw[i].price, sw[i].bodyEdge),
                      MathMax(sw[i].price, sw[i].bodyEdge),
                      sw[i].amplitudeFromPrev, lq, now, false, hit, barShift);
           }
        }

      //--- 3) pullback-band anchors (with-trend only, 4.3.1)
      for(int d = 0; d < 2; d++)
        {
         int dir = (d == 0) ? +1 : -1;
         double lo = 0, hi = 0, amp = 0;
         if(!PullbackBand(dir, lo, hi, amp))
            continue;
         //--- zone overlap: the zone is the anchor instead
         SHB_Zone ov;
         bool overZone = false;
         double mid = 0.5 * (lo + hi);
         if(m_struct.GetZoneAtPrice(mid, 0.5 * (hi - lo) + m_cal.ZoneThickRef(Tfi(PERIOD_M15)), ov))
            overZone = true;
         if(overZone)
            continue;    // handled by the zone loop (confluence noted at C7)
         TryCreate(dir, HB_ANCHOR_PULLBACK, -1, lo, hi,
                   amp, HB_LQ_SOFT, now, false, ov, barShift);
        }
     }

   //--- shared creation gate (4.3.2 conditions 1-4 + pause + competition)
   void TryCreate(const int dir, const ENUM_HB_ANCHOR_KIND kind, const int anchorId,
                  const double lo, const double hi, const double score,
                  const ENUM_HB_LOC_QUALITY lq, const datetime now,
                  const bool isZone, const SHB_Zone &zref, const int barShift = 1)
     {
      if(lq == HB_LQ_NONE)
         return;                                   // WEAK / not eligible
      if(kind != HB_ANCHOR_PULLBACK && AnchorTaken(kind, anchorId, dir))
         return;                                   // rule 3: no duplicate (bands: ClusterTaken)
      if(AnchorPaused(kind, anchorId, dir, now))
         return;                                   // rule 3: repeat-failure wait
      double mid = 0.5 * (lo + hi);
      int taken = ClusterTaken(kind, anchorId, dir, mid);
      if(taken >= 0)
        {
         //--- competition: only the highest-scoring one creates a setup
         SHB_Setup s;
         if(m_book.Get(taken, s) && s.anchorScore >= score)
            return;
         if(taken >= 0 && m_book.Get(taken, s) && m_book.IsLive(s.state)
            && s.state != HB_SS_WATCHING)
            return;                                // never replace a stronger state
        }
      //--- condition 1: close on the approach side within ApproachDistance
      SHB_Candle c;
      if(!m_candles.GetCandle(PERIOD_M5, barShift, c))
         return;
      int t = 0;
      double approach = m_ptf[t].approachDistanceLegs * m_cal.MedLegAmp(Tfi(PERIOD_M15));
      double poke = AllowedPoke(zref, isZone, t);
      bool inBand = (dir > 0)
                    ? (c.close >= lo - poke && c.close <= hi + approach)
                    : (c.close >= lo - approach && c.close <= hi + poke);
      if(!inBand)
         return;
      //--- condition 2: prior move into the anchor
      if(!PriorMoveInto(dir, t, now))
         return;
      //--- place it (rule 4: slot limit / replacement)
      int slot = PlaceSetup(dir, (int)kind, anchorId, lo, hi, score, lq,
                            BreakRisk(dir, isZone, zref, mid, now),
                            Clutter(anchorId, mid), now);
      if(slot < 0)
         return;
      SHB_Setup s;
      if(m_book.Get(slot, s))
        {
         s.locationQuality   = lq;
         s.breakRisk         = BreakRisk(dir, isZone, zref, mid, now);
         s.clutter           = Clutter(anchorId, mid);
         s.riskMult          = HB_QualityRiskMult(lq);
         s.thresholdAdd      = HB_QualityAdd(lq);
         s.extraProofs       = HB_QualityExtraProofs(lq);
         s.confirmThresholdEff = m_ptf[t].confirmThreshold + s.thresholdAdd;
         s.reasons           = "watch-created " + AnchorName(kind)
                               + " score=" + DoubleToString(score, 2);
         m_book.Put(slot, s);
         Fire(s.id, "WATCHING");
        }
      if(m_log != NULL)
         m_log.Info("SETUP " + IntegerToString(s.id) + " "
                    + (dir > 0 ? "BUY" : "SELL") + " WATCHING anchor="
                    + IntegerToString(anchorId) + " lq=" + QualityName(lq)
                    + " brisk=" + DoubleToString(s.breakRisk, 2)
                    + " clutter=" + IntegerToString(s.clutter));
     }

   //+------------------------------------------------------------------+
   //| 4.4 condition 1 / gate G1 location: a supporting story extreme   |
   //| inside the anchor band (poke outside, proximity inside)          |
   //+------------------------------------------------------------------+
   bool AtLocation(const SHB_Setup &s, const double poke, const double prox,
                  const datetime now)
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
            if(tmp[i].completionTime != 0 && tmp[i].completionTime > now)
               continue;
            double ext = tmp[i].invalidationPrice;
            bool inBand = (s.direction > 0)
                          ? (ext >= s.anchorLower - poke && ext <= s.anchorUpper + prox)
                          : (ext >= s.anchorLower - prox && ext <= s.anchorUpper + poke);
            if(inBand)
               return(true);
           }
        }
      return(false);
     }

   //+------------------------------------------------------------------+
   //| WATCHING -> CANDIDATE conditions 1-4 (4.4); condition 5 is the   |
   //| confidence check, evaluated by the facade with the blended score |
   //| returns a mask of FAILED conditions (0 = all four pass)          |
   //+------------------------------------------------------------------+
   int WatchFailMask(const int idx, const datetime now)
     {
      SHB_Setup s;
      if(!m_book.Get(idx, s) || s.state != HB_SS_WATCHING)
         return(-1);
      int t = 0;
      int failed = 0;
      //--- band anchors: the with-trend context must still hold (lapse)
      if(s.anchorKind == HB_ANCHOR_PULLBACK)
        {
         SHB_MapContext ctx = m_struct.GetContext(s.direction);
         if(ctx.alignment != HB_ALIGN_SUPPORTS || ctx.reversalClass != HB_RCLASS_WITH_TREND)
            return(1 | 2 | 4);   // lapsed: fail everything
        }
      //--- gather supporting stories on M5 and M15
      SHB_Story all[64];
      int nAll = 0;
      SHB_Story tmp[32];
      for(int tfi = 0; tfi < 2; tfi++)
        {
         ENUM_TIMEFRAMES tf = (tfi == 0) ? PERIOD_M15 : PERIOD_M5;
         int n = m_candles.GetStories(tf, m_ptf[t].confirmWindowBars, tmp, 32);
         for(int i = 0; i < n && nAll < 64; i++)
            all[nAll++] = tmp[i];
        }
      double poke = 0, prox = LocProximity(Tfi(PERIOD_M15));
      SHB_Zone z;
      bool isZone = (s.anchorKind == HB_ANCHOR_ZONE);
      if(isZone && m_struct.GetZoneById(s.anchorId, z))
         poke = AllowedPoke(z, true, t);
      else
         poke = AllowedPoke(z, false, t);

      //--- condition 1: a supporting story extreme at the location
      int    strongestIdx = -1;
      double strongestLegs = 0;
      bool atLocation = AtLocation(s, poke, prox, now);
      for(int i = 0; i < nAll; i++)
        {
         if(all[i].direction != s.direction)
            continue;
         if(all[i].completionTime != 0 && all[i].completionTime > now)
            continue;
         double ext = all[i].invalidationPrice;
         bool inBand = (s.direction > 0)
                      ? (ext >= s.anchorLower - poke && ext <= s.anchorUpper + prox)
                      : (ext >= s.anchorLower - prox && ext <= s.anchorUpper + poke);
         if(!inBand)
            continue;
         if(all[i].priorMoveLegs > strongestLegs)
           { strongestLegs = all[i].priorMoveLegs; strongestIdx = i; }
        }
      if(!atLocation)
         failed |= 1;

      //--- condition 2: evidence raw strength >= CandidateMinRaw with a story
      bool evOk = false;
      for(int tfi = 0; tfi < 3 && !evOk; tfi++)
        {
         ENUM_TIMEFRAMES tf = (tfi == 0) ? PERIOD_M15
                              : (tfi == 1) ? PERIOD_M5 : PERIOD_M30;
         SHB_Evidence ev = m_candles.GetEvidence(tf, s.direction, m_ptf[t].confirmWindowBars);
         if(ev.rawStrength >= m_ptf[t].candidateMinRaw && ev.storyCount >= 1 && atLocation)
            evOk = true;
        }
      if(!evOk)
         failed |= 2;

      //--- condition 3: prior-move rule of the strongest supporting story
      if(strongestIdx < 0 || strongestLegs < m_ptf[t].priorMoveMinLegs)
         failed |= 4;

      //--- condition 4: no active wait (caution does not block a candidate)
      if(s.waitMask != 0)
         failed |= 8;

      return(failed);
     }

   //--- candidate data (4.4): extreme, trigger, up to 8 story ids.
   //|  Fills the setup but keeps WATCHING; the facade commits with
   //|  CommitCandidate once condition 5 (confidence) has passed.
   bool RecordCandidateData(const int idx, const datetime now, const int barShift = 1)
     {
      SHB_Setup s;
      if(!m_book.Get(idx, s) || s.state != HB_SS_WATCHING)
         return(false);
      int t = 0;
      double poke = 0, prox = LocProximity(Tfi(PERIOD_M15));
      SHB_Zone z;
      if(s.anchorKind == HB_ANCHOR_ZONE && m_struct.GetZoneById(s.anchorId, z))
         poke = AllowedPoke(z, true, t);
      else
         poke = AllowedPoke(z, false, t);

      //--- candidateExtreme: stories' invalidation prices + bar lows since touch
      double extreme = (s.direction > 0) ? 1e30 : -1e30;
      datetime extremeTime = now;   // 4.4: time of the bar that set the extreme
      double maxPriorLegs = 0;
      int sn = 0;
      SHB_Story tmp[32];
      s.supportingCount = 0;
      for(int tfi = 0; tfi < 2; tfi++)
        {
         ENUM_TIMEFRAMES tf = (tfi == 0) ? PERIOD_M15 : PERIOD_M5;
         int n = m_candles.GetStories(tf, m_ptf[t].confirmWindowBars, tmp, 32);
         for(int i = 0; i < n; i++)
           {
            if(tmp[i].direction != s.direction)
               continue;
            if(tmp[i].completionTime != 0 && tmp[i].completionTime > now)
               continue;
            double ext = tmp[i].invalidationPrice;
            bool inBand = (s.direction > 0)
                          ? (ext >= s.anchorLower - poke && ext <= s.anchorUpper + prox)
                          : (ext >= s.anchorLower - prox && ext <= s.anchorUpper + poke);
            if(!inBand)
               continue;
            if((s.direction > 0 && ext < extreme) || (s.direction < 0 && ext > extreme))
              {
               extreme = ext;
               extremeTime = (tmp[i].completionTime != 0)
                             ? tmp[i].completionTime : tmp[i].firstBarTime;
              }
            if(s.supportingCount < 8)
               s.supportingStoryIds[s.supportingCount++] = tmp[i].id;
            if(tmp[i].priorMoveLegs > maxPriorLegs)
               maxPriorLegs = tmp[i].priorMoveLegs;
            sn++;
            if(tmp[i].triggerPrice != 0)
              {
               if(s.candidateTrigger == 0)
                  s.candidateTrigger = tmp[i].triggerPrice;
               else if(s.direction > 0)
                  s.candidateTrigger = MathMax(s.candidateTrigger, tmp[i].triggerPrice);
               else
                  s.candidateTrigger = MathMin(s.candidateTrigger, tmp[i].triggerPrice);
              }
           }
        }
      //--- plus the bar lows/highs since price first touched the anchor
      for(int shift = barShift; shift < barShift + 96; shift++)
        {
         SHB_Candle c;
         if(!m_candles.GetCandle(PERIOD_M5, shift, c))
            break;
         if(c.time < s.createdTime)
            break;
         bool touched = (s.direction > 0)
                       ? (c.low  <= s.anchorUpper + poke)
                       : (c.high >= s.anchorLower - poke);
         if(!touched)
            continue;
         if(s.direction > 0 && c.low < extreme)  { extreme = c.low;  extremeTime = c.time; }
         else if(s.direction < 0 && c.high > extreme) { extreme = c.high; extremeTime = c.time; }
        }
      if(extreme > 1e29 || extreme < -1e29 || sn == 0)
         return(false);
      s.candidateExtreme     = extreme;
      s.candidateExtremeTime = extremeTime;
      s.priorMoveLegs        = maxPriorLegs;
      s.extremeExtended      = false;
      s.lastUpdateTime       = now;
      m_book.Put(idx, s);
      return(true);
     }

   //--- commit WATCHING -> CANDIDATE (called after condition 5 passes)
   bool CommitCandidate(const int idx, const datetime now)
     {
      SHB_Setup s;
      if(!m_book.Get(idx, s) || s.state != HB_SS_WATCHING)
         return(false);
      if(s.candidateExtremeTime == 0)
         return(false);   // data not recorded yet
      s.state         = HB_SS_CANDIDATE;
      s.candidateTime = now;
      s.lastUpdateTime = now;
      s.reasons      += " candidate";
      m_book.Put(idx, s);
      if(m_log != NULL)
         m_log.Info("SETUP " + IntegerToString(s.id) + " WATCHING->CANDIDATE extreme="
                    + DoubleToString(s.candidateExtreme, 5)
                    + " trigger=" + DoubleToString(s.candidateTrigger, 5)
                    + " stories=" + IntegerToString(s.supportingCount)
                    + " pa=" + DoubleToString(s.paScore, 1)
                    + " conf=" + DoubleToString(s.confidence, 1));
      return(true);
     }

   //--- while CANDIDATE: wick extends the extreme, a close beyond by
   //|  BreakBuffer(M5) invalidates (4.4 end + 4.9 first rule)
   void UpdateExtremes(const datetime now, const int barShift = 1)
     {
      SHB_Candle c;
      if(!m_candles.GetCandle(PERIOD_M5, barShift, c))
         return;
      double buf = BreakBuffer(PERIOD_M5);
      for(int i = 0; i < m_book.Count(); i++)
        {
         SHB_Setup s;
         if(!m_book.Get(i, s))
            continue;
         if(s.state != HB_SS_CANDIDATE && s.state != HB_SS_CONFIRMED
            && s.state != HB_SS_ACTIVE)
            continue;
         bool changed = false;
         if(s.direction > 0)
           {
            if(c.low < s.candidateExtreme)
              {
               if(c.close < s.candidateExtreme - buf)
                  m_book.SetState(i, HB_SS_INVALIDATED, now, "close-beyond-extreme");
               else
                 { s.candidateExtreme = c.low; s.extremeExtended = true;
                   s.lastUpdateTime = now; changed = true; }
              }
           }
         else
           {
            if(c.high > s.candidateExtreme)
              {
               if(c.close > s.candidateExtreme + buf)
                  m_book.SetState(i, HB_SS_INVALIDATED, now, "close-beyond-extreme");
               else
                 { s.candidateExtreme = c.high; s.extremeExtended = true;
                   s.lastUpdateTime = now; changed = true; }
              }
           }
         if(changed)
            m_book.Put(i, s);
        }
     }

   //+------------------------------------------------------------------+
   //| failure ledger (4.9): first failure = +10 threshold for           |
   //| FailureCooldownBars; a second one within RepeatFailureWindowBars  |
   //| pauses the anchor for RepeatFailureBlockBars (wait W4)            |
   //+------------------------------------------------------------------+
   void NoteInvalidation(const int dir, const ENUM_HB_ANCHOR_KIND kind,
                         const int anchorId, const datetime now)
     {
      int i = FindFail((int)kind, anchorId, dir);
      if(i < 0)
        {
         if(m_failN >= HB_FAIL_LEDGER)
            return;   // fixed ledger: drop (documented)
         i = m_failN++;
         m_fail[i].kind = (int)kind; m_fail[i].anchorId = anchorId; m_fail[i].dir = dir;
         m_fail[i].failCount = 0;
         m_fail[i].lastFail = 0; m_fail[i].pauseUntil = 0; m_fail[i].cooldownUntil = 0;
        }
      datetime prevLast = m_fail[i].lastFail;
      m_fail[i].failCount++;
      m_fail[i].lastFail = now;
      m_fail[i].cooldownUntil = now + m_ptf[0].failureCooldownBars * 60;
      //--- second invalidation within RepeatFailureWindowBars -> wait W4
      if(m_fail[i].failCount >= 2 && prevLast > 0
         && now - prevLast <= (datetime)(m_ptf[0].repeatFailureWindowBars * 60))
         m_fail[i].pauseUntil = now + m_ptf[0].repeatFailureBlockBars * 60;
      //--- counts older than the window start a fresh history
      if(m_fail[i].failCount >= 2 && prevLast > 0
         && now - prevLast > (datetime)(m_ptf[0].repeatFailureWindowBars * 60))
         m_fail[i].failCount = 1;
     }

   bool AnchorPaused(const ENUM_HB_ANCHOR_KIND kind, const int anchorId,
                     const int dir, const datetime now) const
     {
      int i = FindFail((int)kind, anchorId, dir);
      return(i >= 0 && now < m_fail[i].pauseUntil);
     }

   int AnchorThresholdAdd(const ENUM_HB_ANCHOR_KIND kind, const int anchorId,
                          const int dir, const datetime now) const
     {
      int i = FindFail((int)kind, anchorId, dir);
      if(i >= 0 && now < m_fail[i].cooldownUntil)
         return(10);
      return(0);
   }

   int AnchorFailCount(const ENUM_HB_ANCHOR_KIND kind, const int anchorId,
                       const int dir) const
     {
      int i = FindFail((int)kind, anchorId, dir);
      return(i >= 0 ? m_fail[i].failCount : 0);
     }

   //--- wait W4 is set on live setups of a paused anchor
   void ApplyPauses(const datetime now)
     {
      for(int i = 0; i < m_book.Count(); i++)
        {
         SHB_Setup s;
         if(!m_book.Get(i, s))
            continue;
         if(!m_book.IsLive(s.state))
            continue;
         if(AnchorPaused(s.anchorKind, s.anchorId, s.direction, now))
           {
            s.waitMask |= HB_WAIT_REPEAT_FAIL;
            s.waitUntilTime = now + m_ptf[0].repeatFailureBlockBars * 60;
            m_book.Put(i, s);
           }
         else if((s.waitMask & HB_WAIT_REPEAT_FAIL) != 0)
           {
            if(now >= s.waitUntilTime)
              { s.waitMask &= ~HB_WAIT_REPEAT_FAIL; m_book.Put(i, s); }
           }
        }
     }

   //+------------------------------------------------------------------+
   //| persistence (4.14): failure counters per anchor                  |
   //+------------------------------------------------------------------+
   bool SaveState(const int handle)
     {
      if(handle == INVALID_HANDLE)
         return(false);
      FileWriteString(handle, "fail.count=" + IntegerToString(m_failN) + "\n");
      for(int i = 0; i < m_failN; i++)
        {
         string p = "fail." + IntegerToString(i) + ".";
         FileWriteString(handle, p + "kind=" + IntegerToString(m_fail[i].kind) + "\n");
         FileWriteString(handle, p + "anchor=" + IntegerToString(m_fail[i].anchorId) + "\n");
         FileWriteString(handle, p + "dir=" + IntegerToString(m_fail[i].dir) + "\n");
         FileWriteString(handle, p + "n=" + IntegerToString(m_fail[i].failCount) + "\n");
         FileWriteString(handle, p + "last=" + IntegerToString((long)m_fail[i].lastFail) + "\n");
         FileWriteString(handle, p + "pause=" + IntegerToString((long)m_fail[i].pauseUntil) + "\n");
         FileWriteString(handle, p + "cool=" + IntegerToString((long)m_fail[i].cooldownUntil) + "\n");
        }
      return(true);
     }

   bool LoadState(const int handle, bool &foundFile)
     {
      foundFile = false;
      if(handle == INVALID_HANDLE)
         return(true);
      //--- the caller rewinds the file per module; only fail.* keys are ours
      while(!FileIsEnding(handle))
        {
         string line = FileReadString(handle);
         if(StringLen(line) == 0)
            continue;
         int eq = StringFind(line, "=");
         if(eq < 0)
            continue;
         string key = StringSubstr(line, 0, eq);
         string val = StringSubstr(line, eq + 1);
         if(key == "fail.count")
           {
            int n = (int)StringToInteger(val);
            if(n < 0) n = 0;
            if(n > HB_FAIL_LEDGER) n = HB_FAIL_LEDGER;
            m_failN = n;
            foundFile = true;
           }
         else if(StringFind(key, "fail.") == 0 && m_failN > 0)
           {
            string rest = StringSubstr(key, 5);
            int dot = StringFind(rest, ".");
            if(dot < 0)
               continue;
            int idx = (int)StringToInteger(StringSubstr(rest, 0, dot));
            string f = StringSubstr(rest, dot + 1);
            if(idx < 0 || idx >= m_failN)
               continue;
            if(f == "kind") m_fail[idx].kind = (int)StringToInteger(val);
            else if(f == "anchor") m_fail[idx].anchorId = (int)StringToInteger(val);
            else if(f == "dir") m_fail[idx].dir = (int)StringToInteger(val);
            else if(f == "n") m_fail[idx].failCount = (int)StringToInteger(val);
            else if(f == "last") m_fail[idx].lastFail = (datetime)StringToInteger(val);
            else if(f == "pause") m_fail[idx].pauseUntil = (datetime)StringToInteger(val);
            else if(f == "cool") m_fail[idx].cooldownUntil = (datetime)StringToInteger(val);
           }
        }
      return(true);
     }

   string QualityName(const ENUM_HB_LOC_QUALITY q) const
     {
      switch(q)
        {
         case HB_LQ_MAJOR: return("MAJOR");
         case HB_LQ_STRONG:return("STRONG");
         case HB_LQ_NORMAL:return("NORMAL");
         case HB_LQ_SOFT:  return("SOFT");
        }
      return("NONE");
     }

   string AnchorName(const ENUM_HB_ANCHOR_KIND k) const
     {
      if(k == HB_ANCHOR_ZONE) return("ZONE");
      if(k == HB_ANCHOR_SWING) return("SWING");
      return("BAND");
     }
  };

#endif // HUBOT_REVERSAL_SETUPSCANNER_MQH
