//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Candles/StoryDetectors.mqh                    |
//| HuBot Part 3: the 11 candle-story detectors (section 3.4;         |
//| decisions D35, D36, D37).                                         |
//|                                                                   |
//| Stories are evidence, never signals (D34): each carries a raw     |
//| strength 0..1, a trigger and an invalidation price. Multi-bar     |
//| patterns obey the consecutive-bar rule (3.1); reversal stories    |
//| obey the prior-move rule D36 (no story inside chop).              |
//+------------------------------------------------------------------+
#ifndef HUBOT_STORYDETECTORS_MQH
#define HUBOT_STORYDETECTORS_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\Candles\CandleMetrics.mqh>
#include <HuBot\Candles\SingleCandleReader.mqh>

//+------------------------------------------------------------------+
//| CHB_StoryDetectors - stateless detectors; the tracker owns the    |
//| stories. One instance owns all three timeframes.                  |
//+------------------------------------------------------------------+
class CHB_StoryDetectors
  {
private:
   CHB_DataManager          *m_data;
   CHB_StructureEngine      *m_structure;
   CHB_Calibrator           *m_cal;
   CHB_ParamLibrary         *m_lib;
   CHB_InstrumentProfile    *m_prof;
   CHB_Logger               *m_log;
   CHB_CandleMetrics        *m_metrics;
   CHB_SingleCandleReader   *m_reads;
   SHB_Params                m_ptf[HB_TF_COUNT];

   //--- pre-allocated scratch (no per-bar allocation, 3.9)
   double m_lvlPrice[64];
   int    m_lvlKind[64];
   int    m_lvlId[64];
   int    m_lvlN;
   double m_slopeY[64];

   //+---------------------------------------------------------------+
   //| BreakBuffer (2.4.2 formula, reused like ZoneMemory does)        |
   //+---------------------------------------------------------------+
   double BreakBuffer(const int t) const
     {
      return(MathMax(m_ptf[t].breakMinSpreadMult * m_cal.MedSpread(t),
                     m_ptf[t].breakLegFrac * m_cal.MedLegAmp(t)));
     }

   bool GetC(const int t, const int shift, SHB_Candle &out) const
     { return(m_metrics.GetCandle(t, shift, out)); }

   //+---------------------------------------------------------------+
   //| consecutive-bar rule (3.1): no gap > maxBarGapPeriods inside   |
   //| a pattern occupying shifts 1..f                                |
   //+---------------------------------------------------------------+
   bool GapOk(const int t, const int f)
     {
      if(f <= 1)
         return(true);
      ENUM_TIMEFRAMES tf = m_data.Tf(t);
      long maxGap = (long)m_ptf[t].maxBarGapPeriods * (long)PeriodSeconds(tf);
      SHB_Candle a, b;
      for(int k = 1; k < f; k++)
        {
         if(!GetC(t, k, a) || !GetC(t, k + 1, b))
            return(false);
         if((long)(a.time - b.time) > maxGap)
            return(false);
        }
      return(true);
     }

   //+---------------------------------------------------------------+
   //| prior-move rule (D36): the move over priorMoveBars closed bars |
   //| before the pattern (shifts f+1..f+N) must oppose the story and |
   //| reach priorMoveMinLegs in median legs                          |
   //+---------------------------------------------------------------+
   bool PriorOk(const int t, const int f, const int storyDir, double &legs)
     {
      legs = 0.0;
      const SHB_Params p = m_ptf[t];
      double medLeg = m_cal.MedLegAmp(t);
      if(medLeg <= 0.0)
         return(false);
      int N = p.priorMoveBars;
      SHB_Candle a, b;
      //--- the N closed bars before the pattern = shifts f+1..f+N;
      //--- close_start = close BEFORE that window (f+N+1), same convention
      //--- as FADING ("reference close = shift nb+1") and PriorMove()
      if(!GetC(t, f + 1, a) || !GetC(t, f + N + 1, b))
         return(false);
      double net = a.close - b.close;
      legs = MathAbs(net) / medLeg;
      int netDir = (net > 0.0 ? 1 : (net < 0.0 ? -1 : 0));
      if(netDir == -storyDir && legs >= p.priorMoveMinLegs)
         return(true);
      legs = 0.0;
      return(false);
     }

   //+---------------------------------------------------------------+
   //| least-squares slope over y[0..n-1] (x = 0 oldest .. n-1 newest)|
   //+---------------------------------------------------------------+
   double Slope(const int n)
     {
      if(n < 2)
         return(0.0);
      double sx = 0.0, sy = 0.0, sxy = 0.0, sxx = 0.0;
      for(int i = 0; i < n; i++)
        {
         sx += i;
         sy += m_slopeY[i];
         sxy += i * m_slopeY[i];
         sxx += i * i;
        }
      double den = n * sxx - sx * sx;
      if(den == 0.0)
         return(0.0);
      return((n * sxy - sx * sy) / den);
     }

   //+---------------------------------------------------------------+
   //| pattern extremes over shifts 1..f (trigger/invalidation, 3.4.1)|
   //+---------------------------------------------------------------+
   void Extremes(const int t, const int f, const int dir, double &trig, double &inval)
     {
      SHB_Candle c;
      trig  = (dir > 0 ? -1.0e300 : 1.0e300);
      inval = (dir > 0 ? 1.0e300 : -1.0e300);
      for(int k = 1; k <= f; k++)
        {
         if(!GetC(t, k, c))
            continue;
         if(dir > 0)
           {
            if(c.high > trig) trig = c.high;
            if(c.low < inval) inval = c.low;
           }
         else
           {
            if(c.low < trig) trig = c.low;
            if(c.high > inval) inval = c.high;
           }
        }
     }

   //+---------------------------------------------------------------+
   //| append a story (id/follow fields are the tracker's job)        |
   //+---------------------------------------------------------------+
   void AddStory(SHB_Story &out[], int &n, const int t, const ENUM_HB_STORY_TYPE type,
                 const int dir, const datetime firstTime, const datetime completionTime,
                 const int barsSpan, const double strength, const double trig,
                 const double inval, const double levelPrice = 0.0,
                 const ENUM_HB_LEVEL_KIND levelKind = HB_LVL_NONE,
                 const int levelRefId = -1, const double priorLegs = 0.0)
     {
      if(strength < m_ptf[t].minStoryStrength || n >= 16)
         return;
      SHB_Candle c1;
      c1.isClimax = false;
      c1.isSpike  = false;
      GetC(t, 1, c1);   // flags only; keep the false defaults if the read fails
      SHB_Story s;
      s.id              = 0;   // assigned by the tracker
      s.tf              = m_data.Tf(t);
      s.type            = type;
      s.family          = HB_StoryFamily(type);
      s.direction       = dir;
      s.firstBarTime    = firstTime;
      s.completionTime  = completionTime;
      s.barsSpan        = barsSpan;
      s.strength        = strength;
      s.triggerPrice    = trig;
      s.invalidationPrice = inval;
      s.levelPrice      = levelPrice;
      s.levelKind       = levelKind;
      s.levelRefId      = levelRefId;
      s.priorMoveLegs   = priorLegs;
      s.isClimax        = c1.isClimax;
      s.isSpike         = c1.isSpike;
      s.followStatus    = HB_FOLLOW_PENDING;
      s.followTime      = 0;
      s.followStrength  = 0.0;
      out[n] = s;
      n++;
     }

   //+---------------------------------------------------------------+
   //| SWEEP reference levels (3.4.2): swings, zone edges, prev day/  |
   //| week - collected into the pre-allocated scratch                |
   //+---------------------------------------------------------------+
   void CollectLevels(const int t, const int dir)
     {
      m_lvlN = 0;
      ENUM_TIMEFRAMES tf = m_data.Tf(t);
      ENUM_HB_SWING_TYPE want = (dir > 0 ? HB_SWING_LOW : HB_SWING_HIGH);
      SHB_Swing sw[];
      //--- same timeframe, last 20
      int ns = m_structure.GetSwings(tf, HB_LAYER_MAIN, sw, 20);
      for(int i = 0; i < ns && m_lvlN < 64; i++)
         if(sw[i].type == want)
           {
            m_lvlPrice[m_lvlN] = sw[i].price;
            m_lvlKind[m_lvlN]  = (int)HB_LVL_SWING;
            m_lvlId[m_lvlN]    = sw[i].id;
            m_lvlN++;
           }
      //--- next higher timeframe, last 10
      if(t + 1 < HB_TF_COUNT)
        {
         ns = m_structure.GetSwings(m_data.Tf(t + 1), HB_LAYER_MAIN, sw, 10);
         for(int i = 0; i < ns && m_lvlN < 64; i++)
            if(sw[i].type == want)
              {
               m_lvlPrice[m_lvlN] = sw[i].price;
               m_lvlKind[m_lvlN]  = (int)HB_LVL_SWING;
               m_lvlId[m_lvlN]    = sw[i].id;
               m_lvlN++;
              }
        }
      //--- zone edges (NORMAL or better) and previous day/week levels
      SHB_Zone zn[];
      int nz = m_structure.GetZones(0.0, 1.0e12, 0.0, zn);
      for(int i = 0; i < nz && m_lvlN < 64; i++)
        {
         bool downgraded = false;
         ENUM_HB_ZONE_CLASS ec = m_structure.GetEffectiveClass(zn[i], downgraded);
         if(dir > 0)
           {
            if((zn[i].role == HB_ROLE_SUPPORT || zn[i].role == HB_ROLE_BOTH)
               && ec >= HB_ZCLASS_NORMAL)
              {
               m_lvlPrice[m_lvlN] = zn[i].lower;
               m_lvlKind[m_lvlN]  = (int)HB_LVL_ZONE_EDGE;
               m_lvlId[m_lvlN]    = zn[i].id;
               m_lvlN++;
              }
            if((zn[i].sourceMask & HB_SRC_PREV_DAY) != 0 && m_lvlN < 64)
              {
               m_lvlPrice[m_lvlN] = zn[i].lower;
               m_lvlKind[m_lvlN]  = (int)HB_LVL_PREV_DAY;
               m_lvlId[m_lvlN]    = zn[i].id;
               m_lvlN++;
              }
            if((zn[i].sourceMask & HB_SRC_PREV_WEEK) != 0 && m_lvlN < 64)
              {
               m_lvlPrice[m_lvlN] = zn[i].lower;
               m_lvlKind[m_lvlN]  = (int)HB_LVL_PREV_WEEK;
               m_lvlId[m_lvlN]    = zn[i].id;
               m_lvlN++;
              }
           }
         else
           {
            if((zn[i].role == HB_ROLE_RESISTANCE || zn[i].role == HB_ROLE_BOTH)
               && ec >= HB_ZCLASS_NORMAL)
              {
               m_lvlPrice[m_lvlN] = zn[i].upper;
               m_lvlKind[m_lvlN]  = (int)HB_LVL_ZONE_EDGE;
               m_lvlId[m_lvlN]    = zn[i].id;
               m_lvlN++;
              }
            if((zn[i].sourceMask & HB_SRC_PREV_DAY) != 0 && m_lvlN < 64)
              {
               m_lvlPrice[m_lvlN] = zn[i].upper;
               m_lvlKind[m_lvlN]  = (int)HB_LVL_PREV_DAY;
               m_lvlId[m_lvlN]    = zn[i].id;
               m_lvlN++;
              }
            if((zn[i].sourceMask & HB_SRC_PREV_WEEK) != 0 && m_lvlN < 64)
              {
               m_lvlPrice[m_lvlN] = zn[i].upper;
               m_lvlKind[m_lvlN]  = (int)HB_LVL_PREV_WEEK;
               m_lvlId[m_lvlN]    = zn[i].id;
               m_lvlN++;
              }
           }
        }
     }

   //+---------------------------------------------------------------+
   //| CLIMAX context: latest MAIN leg is opposite, efficient, and the|
   //| current bar sits in its last 2 bars (3.4.2)                    |
   //+---------------------------------------------------------------+
   bool ClimaxContext(const int t, const int dir)
     {
      ENUM_TIMEFRAMES tf = m_data.Tf(t);
      SHB_Leg legs[];
      int nl = m_structure.GetLegs(tf, HB_LAYER_MAIN, legs, 12);
      if(nl <= 0)
         return(false);
      const SHB_Leg lg = legs[nl - 1];   // newest (arrays are oldest->newest)
      if(lg.direction != -dir || lg.efficiency < m_ptf[t].climaxEffMin)
         return(false);
      //--- locate the leg's end swing time
      SHB_Swing sw[];
      int ns = m_structure.GetSwings(tf, HB_LAYER_MAIN, sw, 60, true);
      datetime endTime = 0;
      for(int i = 0; i < ns; i++)
         if(sw[i].id == lg.endSwingId)
           {
            endTime = sw[i].time;
            break;
           }
      if(endTime == 0)
         return(false);
      SHB_Candle c1;
      if(!GetC(t, 1, c1))
         return(false);
      long per = (long)PeriodSeconds(tf);
      //--- within the last 2 bars of the leg: the end bar or the one before
      return(c1.time <= endTime && c1.time >= endTime - per);
     }

public:
   bool Init(CHB_DataManager *data, CHB_StructureEngine *structure, CHB_Calibrator *cal,
             CHB_ParamLibrary *lib, CHB_InstrumentProfile *prof, CHB_Logger *log,
             CHB_CandleMetrics *metrics, CHB_SingleCandleReader *reads)
     {
      m_data = data; m_structure = structure; m_cal = cal; m_lib = lib;
      m_prof = prof; m_log = log; m_metrics = metrics; m_reads = reads;
      if(m_data == NULL || m_structure == NULL || m_cal == NULL || m_lib == NULL
         || m_prof == NULL || m_metrics == NULL || m_reads == NULL)
         return(false);
      for(int t = 0; t < HB_TF_COUNT; t++)
         m_ptf[t] = m_lib.Get(m_prof.Class(), m_data.Tf(t));
      m_lvlN = 0;
      return(true);
     }

   //+---------------------------------------------------------------+
   //| Detect: run all 11 detectors on the bar that just closed       |
   //+---------------------------------------------------------------+
   void Detect(const int t, SHB_Story &out[], int &n)
     {
      n = 0;
      if(t < 0 || t >= HB_TF_COUNT)
         return;
      const SHB_Params p = m_ptf[t];
      SHB_Candle c1;
      if(!GetC(t, 1, c1))
         return;
      int dir;

      //--- 1) REJECTION (the only trait promoted directly, 3.3) ------
      SHB_CandleRead rd;
      if(m_reads.GetRead(t, 1, rd))
        {
         if(rd.rejectUp > 0.0)
           {
            double legs = 0;
            if(PriorOk(t, 1, +1, legs))
              {
               double trig, inval;
               Extremes(t, 1, +1, trig, inval);
               AddStory(out, n, t, HB_ST_REJECTION, +1, c1.time, c1.time, 1,
                        rd.rejectUp, trig, inval, 0.0, HB_LVL_NONE, -1, legs);
              }
           }
         if(rd.rejectDown > 0.0)
           {
            double legs = 0;
            if(PriorOk(t, 1, -1, legs))
              {
               double trig, inval;
               Extremes(t, 1, -1, trig, inval);
               AddStory(out, n, t, HB_ST_REJECTION, -1, c1.time, c1.time, 1,
                        rd.rejectDown, trig, inval, 0.0, HB_LVL_NONE, -1, legs);
              }
           }
        }

      //--- 2) SWEEP (both directions) -------------------------------
      for(dir = +1; dir >= -1; dir -= 2)
         DetSweep(t, dir, out, n);

      //--- 3) FADING (both directions) -----------------------------
      for(dir = +1; dir >= -1; dir -= 2)
         DetFading(t, dir, out, n);

      //--- 4) ABSORPTION (both directions) -------------------------
      for(dir = +1; dir >= -1; dir -= 2)
         DetAbsorption(t, dir, out, n);

      //--- 5) ENGULFING (both directions) --------------------------
      for(dir = +1; dir >= -1; dir -= 2)
         DetEngulfing(t, dir, out, n);

      //--- 6) STAR (both directions) -------------------------------
      for(dir = +1; dir >= -1; dir -= 2)
         DetStar(t, dir, out, n);

      //--- 7) INSIDE_FAKEOUT (both directions) ---------------------
      for(dir = +1; dir >= -1; dir -= 2)
         DetInsideFakeout(t, dir, out, n);

      //--- 8) THREE_BAR (both directions) --------------------------
      for(dir = +1; dir >= -1; dir -= 2)
         DetThreeBar(t, dir, out, n);

      //--- 9) TWEEZER (both directions) ----------------------------
      for(dir = +1; dir >= -1; dir -= 2)
         DetTweezer(t, dir, out, n);

      //--- 10) CLIMAX (both directions) ----------------------------
      for(dir = +1; dir >= -1; dir -= 2)
         DetClimax(t, dir, out, n);

      //--- 11) DISPLACEMENT (both directions) ----------------------
      for(dir = +1; dir >= -1; dir -= 2)
         DetDisplacement(t, dir, out, n);
     }

   //+---------------------------------------------------------------+
   //| 2) SWEEP: wick beyond a level, back inside within 2 bars (3.6  |
   //| test: a close that stays beyond gives none)                    |
   //+---------------------------------------------------------------+
   void DetSweep(const int t, const int dir, SHB_Story &out[], int &n)
     {
      const SHB_Params p = m_ptf[t];
      double medSpread = m_cal.MedSpread(t);
      double medLeg    = m_cal.MedLegAmp(t);
      double zt        = m_cal.ZoneThickRef(t);
      if(medLeg <= 0.0 || medSpread <= 0.0 || zt <= 0.0)
         return;
      double minPen = p.minSweepPenMult * medSpread;
      double buf    = BreakBuffer(t);
      CollectLevels(t, dir);
      if(m_lvlN == 0)
         return;
      int    maxSw   = 1 + p.sweepReturnBars;   // sweep bar at shift 1..maxSw, return at 1
      bool   found   = false;
      double bestStr = 0.0;
      int    bSpan   = 0, bKind = (int)HB_LVL_NONE, bId = -1;
      double bPrice  = 0.0;
      datetime bFirst = 0;
      SHB_Candle c1;
      if(!GetC(t, 1, c1))
         return;
      for(int li = 0; li < m_lvlN; li++)
        {
         double L = m_lvlPrice[li];
         for(int sw = 1; sw <= maxSw; sw++)
           {
            SHB_Candle cs;
            if(!GetC(t, sw, cs))
               break;
            if(!GapOk(t, sw))
               continue;
            //--- dip beyond the level and not too deep
            double pen, lwr;
            if(dir > 0)
              {
               if(!(cs.low < L - minPen))
                  continue;
               pen = L - cs.low;
               lwr = cs.lowerWickRatio;
              }
            else
              {
               if(!(cs.high > L + minPen))
                  continue;
               pen = cs.high - L;
               lwr = cs.upperWickRatio;
              }
            if(pen <= 0.0 || pen > p.maxSweepPenLegs * medLeg)
               continue;
            //--- return: close back beyond the level...
            bool closedBack = (dir > 0 ? (c1.close > L) : (c1.close < L));
            if(!closedBack)
               continue;
            double retFactor;
            if(sw == 1)
               retFactor = 1.0;
            else
              {
               //--- ...with no intermediate close past L +/- BreakBuffer
               bool ok = true;
               for(int k = 2; k < sw; k++)
                 {
                  SHB_Candle ci;
                  if(!GetC(t, k, ci))
                    {
                     ok = false;
                     break;
                    }
                  if(dir > 0 ? (ci.close < L - buf) : (ci.close > L + buf))
                    {
                     ok = false;
                     break;
                    }
                 }
               if(!ok)
                  continue;
               retFactor = (sw == 2 ? 0.6 : 0.4);
              }
            double backDepth = (dir > 0 ? (c1.close - L) : (L - c1.close)) / pen;
            double str = 0.35 * HB_Norm(lwr, p.sweepWickLo, p.sweepWickHi)
                         + 0.30 * HB_Clamp01(backDepth)
                         + 0.20 * retFactor
                         + 0.15 * HB_Norm(pen, minPen, p.sweepPenHiMult * zt);
            if(!found || str > bestStr)
              {
               found = true; bestStr = str;
               bSpan = sw; bPrice = L;
               bKind = m_lvlKind[li]; bId = m_lvlId[li];
               bFirst = cs.time;
              }
           }
        }
      if(!found || bestStr < p.minStoryStrength)
         return;
      double trig, inval;
      Extremes(t, bSpan, dir, trig, inval);
      AddStory(out, n, t, HB_ST_SWEEP, dir, bFirst, c1.time, bSpan,
               bestStr, trig, inval, bPrice, (ENUM_HB_LEVEL_KIND)bKind, bId, 0.0);
     }

   //+---------------------------------------------------------------+
   //| 3) FADING: net approach of >= priorMoveMinLegs over the window |
   //| with least-squares slopes turning (3.4.2)                      |
   //+---------------------------------------------------------------+
   void DetFading(const int t, const int dir, SHB_Story &out[], int &n)
     {
      const SHB_Params p = m_ptf[t];
      int    nb = p.fadingLookbackBars;
      double medLeg  = m_cal.MedLegAmp(t);
      double medRange = m_cal.MedRange(t);
      if(medLeg <= 0.0 || medRange <= 0.0 || nb < 2 || nb + 1 > m_metrics.Filled(t))
         return;
      if(!GapOk(t, nb))
         return;
      //--- net move over the window (reference close = shift nb+1)
      SHB_Candle cOld, cNew, cOldest;
      if(!GetC(t, nb + 1, cOld) || !GetC(t, 1, cNew) || !GetC(t, nb, cOldest))
         return;
      double net = cNew.close - cOld.close;
      if(dir > 0 ? (net > -p.priorMoveMinLegs * medLeg) : (net < p.priorMoveMinLegs * medLeg))
         return;
      int approach = -dir;   // bullish story = down approach
      //--- slopes over bars shift nb (oldest) .. shift 1 (newest)
      double sBody = 0, sWick = 0, sProg = 0;
      SHB_Candle c, cPrev;
      for(int i = 0; i < nb; i++)
        {
         int sh = nb - i;    // i=0 -> oldest
         if(!GetC(t, sh, c))
            return;
         m_slopeY[i] = (c.direction == approach ? 1.0 : -1.0) * c.bodyRel;
        }
      sBody = Slope(nb);
      for(int i = 0; i < nb; i++)
        {
         int sh = nb - i;
         if(!GetC(t, sh, c))
            return;
         m_slopeY[i] = (dir > 0 ? c.lowerWickRatio : c.upperWickRatio);
        }
      sWick = Slope(nb);
      for(int i = 0; i < nb; i++)
        {
         int sh = nb - i;
         if(!GetC(t, sh, c) || !GetC(t, sh + 1, cPrev))
            return;
         m_slopeY[i] = (approach < 0 ? (cPrev.close - c.close) : (c.close - cPrev.close)) / medRange;
        }
      sProg = Slope(nb);
      double str = 0.40 * HB_Norm(-sBody, p.fadeSBodyLo, p.fadeSBodyHi)
                   + 0.30 * HB_Norm(sWick, p.fadeSWickLo, p.fadeSWickHi)
                   + 0.30 * HB_Norm(-sProg, p.fadeSProgLo, p.fadeSProgHi);
      if(str < p.minStoryStrength)
         return;
      double trig, inval;
      Extremes(t, nb, dir, trig, inval);
      AddStory(out, n, t, HB_ST_FADING, dir, cOldest.time, cNew.time, nb,
               str, trig, inval, 0.0, HB_LVL_NONE, -1, 0.0);
     }

   //+---------------------------------------------------------------+
   //| 4) ABSORPTION: repeated tests of a band without progress (3.4.2)|
   //+---------------------------------------------------------------+
   void DetAbsorption(const int t, const int dir, SHB_Story &out[], int &n)
     {
      const SHB_Params p = m_ptf[t];
      int    nb = p.absorptionLookback;
      double zt     = m_cal.ZoneThickRef(t);
      double medLeg = m_cal.MedLegAmp(t);
      if(medLeg <= 0.0 || zt <= 0.0 || nb < 3 || nb > m_metrics.Filled(t))
         return;
      if(!GapOk(t, nb))
         return;
      //--- band: [L*, L*+ZT] for a hold of support; mirror for resistance
      SHB_Candle c, cOldest;
      double band, edge;
      int i;
      if(dir > 0)
        {
         band = 1.0e300;
         for(i = 1; i <= nb; i++)
           {
            if(!GetC(t, i, c))
               return;
            if(c.low < band)
               band = c.low;
           }
         edge = band + zt;
        }
      else
        {
         band = -1.0e300;
         for(i = 1; i <= nb; i++)
           {
            if(!GetC(t, i, c))
               return;
            if(c.high > band)
               band = c.high;
           }
         edge = band - zt;
        }
      //--- tests, wick tests, first (oldest) test
      int tests = 0, wickTests = 0, firstShift = 0;
      for(i = 1; i <= nb; i++)
        {
         if(!GetC(t, i, c))
            return;
         bool inBand = (dir > 0 ? (c.low >= band && c.low <= edge)
                                : (c.high <= band && c.high >= edge));
         if(!inBand)
            continue;
         tests++;
         if(dir > 0 ? (c.lowerWickRatio >= p.absWickGate)
                    : (c.upperWickRatio >= p.absWickGate))
            wickTests++;
         firstShift = i;   // largest shift = oldest test
        }
      if(tests < (int)p.absTestsLo || wickTests < (int)p.absWickTestsLo || firstShift == 0)
         return;
      //--- progress after the first test
      double progress = 0.0;
      if(firstShift > 1)
        {
         double extreme;
         if(dir > 0)
           {
            extreme = 1.0e300;
            for(i = 1; i < firstShift; i++)
              {
               if(!GetC(t, i, c))
                  return;
               if(c.close < extreme)
                  extreme = c.close;
              }
            double firstClose;
            GetC(t, firstShift, c);
            firstClose = c.close;
            progress = MathMax(0.0, firstClose - extreme) / medLeg;
           }
         else
           {
            extreme = -1.0e300;
            for(i = 1; i < firstShift; i++)
              {
               if(!GetC(t, i, c))
                  return;
               if(c.close > extreme)
                  extreme = c.close;
              }
            double firstClose;
            GetC(t, firstShift, c);
            firstClose = c.close;
            progress = MathMax(0.0, extreme - firstClose) / medLeg;
           }
        }
      if(progress > p.absProgressHi)
         return;
      //--- latest close back above the band (bull) / below it (bear)
      SHB_Candle cLast;
      if(!GetC(t, 1, cLast))
         return;
      if(dir > 0 ? !(cLast.close > edge) : !(cLast.close < edge))
         return;
      double str = 0.40 * HB_Norm(tests, p.absTestsLo, p.absTestsHi)
                   + 0.35 * HB_Norm(wickTests, p.absWickTestsLo, p.absWickTestsHi)
                   + 0.25 * (1.0 - HB_Norm(progress, 0.0, p.absProgressHi));
      if(str < p.minStoryStrength)
         return;
      if(!GetC(t, nb, cOldest))
         return;
      double trig, inval;
      Extremes(t, nb, dir, trig, inval);
      AddStory(out, n, t, HB_ST_ABSORPTION, dir, cOldest.time, cLast.time, nb,
               str, trig, inval, 0.0, HB_LVL_NONE, -1, 0.0);
     }

   //+---------------------------------------------------------------+
   //| 5) ENGULFING (bullish version; bearish = mirror)               |
   //+---------------------------------------------------------------+
   void DetEngulfing(const int t, const int dir, SHB_Story &out[], int &n)
     {
      const SHB_Params p = m_ptf[t];
      SHB_Candle c0, c1;
      if(!GetC(t, 1, c0) || !GetC(t, 2, c1) || !GapOk(t, 2))
         return;
      //--- previous bearish (dir>0) / bullish (dir<0), latest opposite
      bool prevOk = (dir > 0 ? (c1.close < c1.open) : (c1.close > c1.open));
      bool curOk  = (dir > 0 ? (c0.close > c0.open) : (c0.close < c0.open));
      if(!prevOk || !curOk)
         return;
      if(c1.bodyRatio < p.engPrevBodyMin || c0.bodyRatio < p.engBodyGate)
         return;
      bool engulfs = (dir > 0 ? (c0.open <= c1.close && c0.close >= c1.open)
                              : (c0.open >= c1.close && c0.close <= c1.open));
      if(!engulfs)
         return;
      double ratio = c0.body / c1.body;   // prevBody >= 0.30 > 0
      if(ratio < p.engRatioGate)
         return;
      double mcp = 1.0 - c0.closePos;
      double str = 0.35 * HB_Norm(c0.bodyRatio, p.engBodyGate, p.engBodyHi)
                   + 0.30 * HB_Norm(ratio, p.engRatioGate, p.engRatioHi)
                   + 0.20 * HB_Norm(dir > 0 ? c0.closePos : mcp, p.engCloseLo, p.engCloseHi)
                   + 0.15 * HB_Norm(c0.rangeRel, p.engRangeLo, p.engRangeHi);
      double legs = 0;
      if(!PriorOk(t, 2, dir, legs))
         return;
      double trig, inval;
      Extremes(t, 2, dir, trig, inval);
      AddStory(out, n, t, HB_ST_ENGULFING, dir, c1.time, c0.time, 2,
               str, trig, inval, 0.0, HB_LVL_NONE, -1, legs);
     }

   //+---------------------------------------------------------------+
   //| 6) STAR: C2 big opposite, C1 small, C0 reversal (morning star) |
   //+---------------------------------------------------------------+
   void DetStar(const int t, const int dir, SHB_Story &out[], int &n)
     {
      const SHB_Params p = m_ptf[t];
      SHB_Candle c0, c1, c2;
      if(!GetC(t, 1, c0) || !GetC(t, 2, c1) || !GetC(t, 3, c2) || !GapOk(t, 3))
         return;
      //--- C2 opposite of story, C0 with the story
      bool c2Ok = (dir > 0 ? (c2.close < c2.open) : (c2.close > c2.open));
      bool c0Ok = (dir > 0 ? (c0.close > c0.open) : (c0.close < c0.open));
      if(!c2Ok || !c0Ok)
         return;
      if(c2.bodyRatio < p.starC2BodyMin || c1.bodyRatio > p.starC1BodyMax
         || c0.bodyRatio < p.starC0BodyMin)
         return;
      //--- C1 small on the far side of C2's body: low <= C2.low (bull)
      //--- or its body below C2's close; mirror for bear
      bool c1Pos = (dir > 0 ? (c1.low <= c2.low || MathMax(c1.open, c1.close) < c2.close)
                            : (c1.high >= c2.high || MathMin(c1.open, c1.close) > c2.close));
      if(!c1Pos)
         return;
      //--- C0 closes past the midpoint of C2's body
      double mid2 = 0.5 * (c2.open + c2.close);
      double span = (dir > 0 ? (c2.open - mid2) : (mid2 - c2.open));
      if(span <= 0.0)
         return;
      double reach = (dir > 0 ? (c0.close - mid2) : (mid2 - c0.close));
      if(reach < 0.0)
         return;
      double mcp = 1.0 - c0.closePos;
      double str = 0.30 * HB_Norm(c2.bodyRatio, p.starC2BodyMin, p.starC2Hi)
                   + 0.20 * (1.0 - HB_Norm(c1.bodyRatio, p.starC1Lo, p.starC1BodyMax))
                   + 0.30 * HB_Clamp01(reach / span)
                   + 0.20 * HB_Norm(dir > 0 ? c0.closePos : mcp, p.starCloseLo, p.starCloseHi);
      double legs = 0;
      if(!PriorOk(t, 3, dir, legs))
         return;
      double trig, inval;
      Extremes(t, 3, dir, trig, inval);
      AddStory(out, n, t, HB_ST_STAR, dir, c2.time, c0.time, 3,
               str, trig, inval, 0.0, HB_LVL_NONE, -1, legs);
     }

   //+---------------------------------------------------------------+
   //| 7) INSIDE_FAKEOUT: mother, insides, break back inside (3.4.2)  |
   //+---------------------------------------------------------------+
   void DetInsideFakeout(const int t, const int dir, SHB_Story &out[], int &n)
     {
      const SHB_Params p = m_ptf[t];
      double zt = m_cal.ZoneThickRef(t);
      if(zt <= 0.0)
         return;
      SHB_Candle cf;
      if(!GetC(t, 1, cf))
         return;
      //--- mother at shift m (>= 3: at least one inside bar), scan nearest first
      const int kMaxMother = 9;
      for(int m = 3; m <= kMaxMother; m++)
        {
         SHB_Candle cm;
         if(!GetC(t, m, cm))
            break;
         if(!GapOk(t, m))
            continue;
         //--- inside bars: shifts m-1 .. 2 (all newer than mother, older than fake)
         bool insides = true, anyInside = false;
         for(int k = 2; k <= m - 1; k++)
           {
            SHB_Candle ci;
            if(!GetC(t, k, ci))
              {
               insides = false;
               break;
              }
            if(ci.high <= cm.high && ci.low >= cm.low)
               anyInside = true;
            else
              {
               insides = false;
               break;
              }
           }
         if(!insides || !anyInside)
            continue;
         //--- fake bar: breaks the mother's near side and closes back inside
         double pen;
         if(dir > 0)
           {
            if(!(cf.low < cm.low))
               continue;
            if(!(cf.close > cm.low && cf.close <= cm.high))
               continue;
            pen = cm.low - cf.low;
           }
         else
           {
            if(!(cf.high > cm.high))
               continue;
            if(!(cf.close < cm.high && cf.close >= cm.low))
               continue;
            pen = cf.high - cm.high;
           }
         if(pen <= 0.0)
            continue;
         double str = 0.40 * HB_Norm(dir > 0 ? cf.lowerWickRatio : cf.upperWickRatio,
                                     p.fakeWickLo, p.fakeWickHi)
                      + 0.30 * HB_Norm(dir > 0 ? cf.closePos : 1.0 - cf.closePos,
                                       p.fakeCloseLo, p.fakeCloseHi)
                      + 0.30 * HB_Norm(pen, p.fakePenLoMult * zt, p.fakePenHiMult * zt);
         double legs = 0;
         if(!PriorOk(t, m, dir, legs))
            continue;   // another (older) mother may still qualify
         double trig, inval;
         Extremes(t, m, dir, trig, inval);
         AddStory(out, n, t, HB_ST_INSIDE_FAKEOUT, dir, cm.time, cf.time, m,
                  str, trig, inval, 0.0, HB_LVL_NONE, -1, legs);
         return;   // one fakeout story per bar
        }
     }

   //+---------------------------------------------------------------+
   //| 8) THREE_BAR: C2 opposite, C1 lowest, C0 closes past C1.high   |
   //+---------------------------------------------------------------+
   void DetThreeBar(const int t, const int dir, SHB_Story &out[], int &n)
     {
      const SHB_Params p = m_ptf[t];
      SHB_Candle c0, c1, c2;
      if(!GetC(t, 1, c0) || !GetC(t, 2, c1) || !GetC(t, 3, c2) || !GapOk(t, 3))
         return;
      bool c2Ok = (dir > 0 ? (c2.close < c2.open) : (c2.close > c2.open));
      bool c0Ok = (dir > 0 ? (c0.close > c0.open) : (c0.close < c0.open));
      if(!c2Ok || !c0Ok)
         return;
      //--- C1 holds the extreme of the three
      bool extOk = (dir > 0 ? (c1.low <= c0.low && c1.low <= c2.low)
                            : (c1.high >= c0.high && c1.high >= c2.high));
      if(!extOk)
         return;
      //--- C0 closes beyond C1's far side
      bool closeOk = (dir > 0 ? (c0.close > c1.high) : (c0.close < c1.low));
      if(!closeOk)
         return;
      double mcp = 1.0 - c0.closePos;
      double gain;
      if(dir > 0)
         gain = (c0.close > c2.high) ? p.tbFullGain : p.tbHalfGain;
      else
         gain = (c0.close < c2.low) ? p.tbFullGain : p.tbHalfGain;
      double str = 0.40 * gain
                   + 0.30 * HB_Norm(c0.bodyRatio, p.tbBodyLo, p.tbBodyHi)
                   + 0.30 * HB_Norm(dir > 0 ? c0.closePos : mcp, p.tbCloseLo, p.tbCloseHi);
      double legs = 0;
      if(!PriorOk(t, 3, dir, legs))
         return;
      double trig, inval;
      Extremes(t, 3, dir, trig, inval);
      AddStory(out, n, t, HB_ST_THREE_BAR, dir, c2.time, c0.time, 3,
               str, trig, inval, 0.0, HB_LVL_NONE, -1, legs);
     }

   //+---------------------------------------------------------------+
   //| 9) TWEEZER bottom/top: matching extremes two bars apart (3.4.2)|
   //+---------------------------------------------------------------+
   void DetTweezer(const int t, const int dir, SHB_Story &out[], int &n)
     {
      const SHB_Params p = m_ptf[t];
      double zt = m_cal.ZoneThickRef(t);
      double ms = m_cal.MedSpread(t);
      if(zt <= 0.0 || ms <= 0.0)
         return;
      SHB_Candle c0, c1;
      if(!GetC(t, 1, c0) || !GetC(t, 2, c1) || !GapOk(t, 2))
         return;
      bool prevOk = (dir > 0 ? (c1.close < c1.open) : (c1.close > c1.open));
      bool curOk  = (dir > 0 ? (c0.close > c0.open) : (c0.close < c0.open));
      if(!prevOk || !curOk)
         return;
      double tol = MathMax(p.twTolThickMult * zt, p.twTolSpreadMult * ms);
      double diff = MathAbs(c0.low - c1.low);   // lows (bull) / highs mirrored below
      if(dir < 0)
         diff = MathAbs(c0.high - c1.high);
      if(tol <= 0.0 ? (diff != 0.0) : (diff > tol))
         return;
      double match = (tol <= 0.0 ? 1.0 : 1.0 - diff / tol);
      double mcp = 1.0 - c0.closePos;
      double str = 0.50 * HB_Clamp01(match)
                   + 0.25 * HB_Norm(c0.bodyRatio, p.twBodyLo, p.twBodyHi)
                   + 0.25 * HB_Norm(dir > 0 ? c0.closePos : mcp, p.twCloseLo, p.twCloseHi);
      double legs = 0;
      if(!PriorOk(t, 2, dir, legs))
         return;
      double trig, inval;
      Extremes(t, 2, dir, trig, inval);
      AddStory(out, n, t, HB_ST_TWEEZER, dir, c1.time, c0.time, 2,
               str, trig, inval, 0.0, HB_LVL_NONE, -1, legs);
     }

   //+---------------------------------------------------------------+
   //| 10) CLIMAX: efficient opposite leg's last 2 bars + rejection   |
   //+---------------------------------------------------------------+
   void DetClimax(const int t, const int dir, SHB_Story &out[], int &n)
     {
      const SHB_Params p = m_ptf[t];
      SHB_Candle c1;
      if(!GetC(t, 1, c1))
         return;
      if(!c1.isClimax)
         return;
      bool rejects = (dir > 0 ? (c1.lowerWickRatio >= p.climaxWickGate
                                 || c1.closePos >= p.climaxCloseGate)
                              : (c1.upperWickRatio >= p.climaxWickGate
                                 || c1.closePos <= 1.0 - p.climaxCloseGate));
      if(!rejects)
         return;
      if(!ClimaxContext(t, dir))
         return;
      double legs = 0;
      if(!PriorOk(t, 1, dir, legs))
         return;
      double mcp = 1.0 - c1.closePos;
      double str = 0.35 * HB_Norm(c1.rangeRel, p.climaxRangeLo, p.climaxRangeHi)
                   + 0.35 * HB_Norm(dir > 0 ? c1.lowerWickRatio : c1.upperWickRatio,
                                    p.climaxWickLo, p.climaxWickHi)
                   + 0.30 * HB_Norm(dir > 0 ? c1.closePos : mcp,
                                    p.climaxCloseLo, p.climaxCloseHi);
      double trig, inval;
      Extremes(t, 1, dir, trig, inval);
      AddStory(out, n, t, HB_ST_CLIMAX, dir, c1.time, c1.time, 1,
               str, trig, inval, 0.0, HB_LVL_NONE, -1, legs);
     }

   //+---------------------------------------------------------------+
   //| 11) DISPLACEMENT: fast away-move closing past the prior 3 bars |
   //+---------------------------------------------------------------+
   void DetDisplacement(const int t, const int dir, SHB_Story &out[], int &n)
     {
      const SHB_Params p = m_ptf[t];
      int    d = p.displaceBars;
      double medLeg = m_cal.MedLegAmp(t);
      if(medLeg <= 0.0 || d < 1 || d + p.dispPriorBars > m_metrics.Filled(t))
         return;
      SHB_Candle cFirst, cLast;
      if(!GetC(t, d, cFirst) || !GetC(t, 1, cLast) || !GapOk(t, d))
         return;
      double net = cLast.close - cFirst.open;
      if(dir > 0 ? (net < p.displacementLegFrac * medLeg)
                 : (net > -p.displacementLegFrac * medLeg))
         return;
      //--- last close beyond the extreme of the preceding dispPriorBars
      SHB_Candle c;
      double priorExtreme = (dir > 0 ? -1.0e300 : 1.0e300);
      for(int k = d + 1; k <= d + p.dispPriorBars; k++)
        {
         if(!GetC(t, k, c))
            return;
         if(dir > 0 ? (c.high > priorExtreme) : (c.low < priorExtreme))
            priorExtreme = (dir > 0 ? c.high : c.low);
        }
      if(dir > 0 ? !(cLast.close > priorExtreme) : !(cLast.close < priorExtreme))
         return;
      double str = 0.40 * HB_Norm(net / medLeg, p.displacementLegFrac, p.dispNetHi)
                   + 0.30 * HB_Norm(cLast.rangeRel, p.dispRangeLo, p.dispRangeHi)
                   + 0.30 * HB_Norm(cLast.bodyRatio, p.dispBodyLo, p.dispBodyHi);
      if(str < p.minStoryStrength)
         return;
      double trig, inval;
      Extremes(t, d, dir, trig, inval);
      AddStory(out, n, t, HB_ST_DISPLACEMENT, dir, cFirst.time, cLast.time, d,
               str, trig, inval, 0.0, HB_LVL_NONE, -1, 0.0);
     }
  };

#endif // HUBOT_STORYDETECTORS_MQH
