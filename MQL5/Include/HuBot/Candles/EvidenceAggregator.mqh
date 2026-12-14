//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Candles/EvidenceAggregator.mqh                |
//| HuBot Part 3: evidence layer - families, noisy-OR, location      |
//| weight (section 3.5; decision D38).                               |
//|                                                                  |
//| The location weight is built from Part 2 only. The Part 2        |
//| alignment value is NEVER read here (D38) - Part 4 applies it, so |
//| nothing is counted twice (acceptance test 11).                   |
//+------------------------------------------------------------------+
#ifndef HUBOT_EVIDENCEAGGREGATOR_MQH
#define HUBOT_EVIDENCEAGGREGATOR_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\Candles\StoryTracker.mqh>

//+------------------------------------------------------------------+
//| CHB_EvidenceAggregator - one instance owns all timeframes.        |
//+------------------------------------------------------------------+
class CHB_EvidenceAggregator
  {
private:
   CHB_DataManager       *m_data;
   CHB_StructureEngine   *m_structure;
   CHB_Calibrator        *m_cal;
   CHB_ParamLibrary      *m_lib;
   CHB_InstrumentProfile *m_prof;
   CHB_Logger            *m_log;
   CHB_StoryTracker      *m_tracker;
   SHB_Params             m_ptf[HB_TF_COUNT];

   //--- pre-allocated story scratch for one GetEvidence call
   SHB_Story m_stories[64];

   double TypeWeight(const SHB_Params &p, const ENUM_HB_STORY_TYPE tp) const
     {
      switch(tp)
        {
         case HB_ST_REJECTION:      return(p.wtRejection);
         case HB_ST_SWEEP:          return(p.wtSweep);
         case HB_ST_FADING:         return(p.wtFading);
         case HB_ST_ABSORPTION:     return(p.wtAbsorption);
         case HB_ST_ENGULFING:      return(p.wtEngulfing);
         case HB_ST_STAR:           return(p.wtStar);
         case HB_ST_INSIDE_FAKEOUT: return(p.wtInsideFakeout);
         case HB_ST_THREE_BAR:      return(p.wtThreeBar);
         case HB_ST_TWEEZER:        return(p.wtTweezer);
         case HB_ST_CLIMAX:         return(p.wtClimax);
         case HB_ST_DISPLACEMENT:   return(p.wtDisplacement);
        }
      return(1.0);
     }

   string TFName(const int t) const
     {
      if(t == 2) return("M30");
      if(t == 1) return("M15");
      return("M5");
     }

   string LowerType(const ENUM_HB_STORY_TYPE tp) const
     {
      string s = HB_StoryTypeName(tp);
      StringToLower(s);
      return(s);
     }

public:
   bool Init(CHB_DataManager *data, CHB_StructureEngine *structure, CHB_Calibrator *cal,
             CHB_ParamLibrary *lib, CHB_InstrumentProfile *prof, CHB_Logger *log,
             CHB_StoryTracker *tracker)
     {
      m_data = data; m_structure = structure; m_cal = cal; m_lib = lib;
      m_prof = prof; m_log = log; m_tracker = tracker;
      if(m_data == NULL || m_structure == NULL || m_cal == NULL || m_lib == NULL
         || m_prof == NULL || m_tracker == NULL)
         return(false);
      for(int t = 0; t < HB_TF_COUNT; t++)
         m_ptf[t] = m_lib.Get(m_prof.Class(), m_data.Tf(t));
      return(true);
     }

   //+---------------------------------------------------------------+
   //| GetEvidence (3.5): raw -> family noisy-OR -> location weight   |
   //+---------------------------------------------------------------+
   SHB_Evidence Get(const int t, const int dir, const int lookbackBars)
     {
      SHB_Evidence ev;
      ev.direction          = dir;
      ev.tf                 = (t >= 0 && t < HB_TF_COUNT ? m_data.Tf(t) : PERIOD_M5);
      ev.rawStrength        = 0.0;
      ev.locationWeight     = 0.0;
      ev.contextualStrength = 0.0;
      ev.zoneTerm = ev.priorMoveTerm = ev.exhaustionTerm = ev.sweepLevelTerm = 0.0;
      ev.storyCount       = 0;
      ev.strongestStoryId = -1;
      ev.strongestType    = HB_ST_REJECTION;
      ev.familyMask       = 0;
      ev.followConfirmed  = false;
      ev.zoneId           = -1;
      ev.reasons          = "";
      if(t < 0 || t >= HB_TF_COUNT || (dir != 1 && dir != -1))
         return(ev);

      const SHB_Params &p = m_ptf[t];
      int lookback = (lookbackBars > 0 ? lookbackBars : p.evidenceLookbackBars);

      //--- gather this direction's stories inside the window, no FAILED (3.5)
      SHB_Story all[];
      int na = m_tracker.GetStories(t, lookback, all, 64);
      int n = 0;
      for(int i = 0; i < na; i++)
        {
         if(all[i].direction != dir || all[i].followStatus == HB_FOLLOW_FAILED)
            continue;
         m_stories[n++] = all[i];
        }
      ev.storyCount = n;
      if(n == 0)
         return(ev);

      //--- contributions: strength x typeWeight x ageFactor; family max
      double famMax[4];
      for(int f = 0; f < 4; f++)
         famMax[f] = 0.0;
      double best = -1.0;
      int    bestIdx = 0;
      for(int i = 0; i < n; i++)
        {
         int age = m_tracker.StoryAge(t, m_stories[i].id);
         if(age < 0)
            age = 0;
         double ageFactor = 1.0 - 0.5 * ((double)age / (double)lookback);
         double contrib = m_stories[i].strength * TypeWeight(p, m_stories[i].type) * ageFactor;
         int fam = (int)m_stories[i].family;
         if(fam >= 0 && fam < 4 && contrib > famMax[fam])
            famMax[fam] = contrib;
         if(contrib > best)
           {
            best = contrib;
            bestIdx = i;
           }
         if(m_stories[i].followStatus == HB_FOLLOW_CONFIRMED)
            ev.followConfirmed = true;
        }

      //--- raw strength: noisy-OR across families (3.5.1)
      double prod = 1.0;
      for(int f = 0; f < 4; f++)
        {
         if(famMax[f] > 0.0)
            ev.familyMask |= (1 << f);
         prod *= (1.0 - HB_Clamp01(famMax[f]));
        }
      ev.rawStrength = HB_Clamp01(1.0 - prod);

      const SHB_Story &strong = m_stories[bestIdx];
      ev.strongestStoryId = strong.id;
      ev.strongestType    = strong.type;

      //--- pattern extreme: invalidation = the low (bull) / high (bear)
      double extreme = strong.invalidationPrice;

      //--- zoneTerm: strongest-scoring compatible zone near the extreme (3.5.2)
      double prox = p.locProximityMult * m_cal.ZoneThickRef(t);
      SHB_Zone zn[];
      int nz = m_structure.GetZones(0.0, 1.0e12, 0.0, zn);
      double bestScore = -1.0;
      int    zoneId = -1;
      double zoneScore = 0.0;
      for(int i = 0; i < nz; i++)
        {
         bool roleOk = (dir > 0 ? (zn[i].role == HB_ROLE_SUPPORT || zn[i].role == HB_ROLE_BOTH)
                                : (zn[i].role == HB_ROLE_RESISTANCE || zn[i].role == HB_ROLE_BOTH));
         if(!roleOk)
            continue;
         double dist;
         if(extreme >= zn[i].lower && extreme <= zn[i].upper)
            dist = 0.0;
         else
            dist = MathMin(MathAbs(extreme - zn[i].lower), MathAbs(extreme - zn[i].upper));
         if(dist > prox)
            continue;
         if(zn[i].score > bestScore)
           {
            bestScore = zn[i].score;
            zoneId    = zn[i].id;
            zoneScore = zn[i].score;
           }
        }
      if(zoneId >= 0)
        {
         ev.zoneTerm = HB_Clamp01(zoneScore / 100.0);
         ev.zoneId   = zoneId;
        }

      //--- priorMoveTerm: there was something to reverse (3.5.2)
      ev.priorMoveTerm = HB_Clamp01(strong.priorMoveLegs / 1.5);

      //--- exhaustionTerm: this tf's phase, or 0.7 x M30, when its trend
      //|  is the prior-move direction (the direction the story reverses)
      int priorDir = -dir;
      SHB_PhaseInfo ph;
      double t1 = 0.0, t2 = 0.0;
      if(m_structure.GetPhase(m_data.Tf(t), HB_LAYER_MAIN, ph))
        {
         //--- prior move was down for a bull story -> look for DOWNTREND
         bool trendMatch = (priorDir < 0 ? (ph.phase == HB_PHASE_DOWNTREND)
                                         : (ph.phase == HB_PHASE_UPTREND));
         if(trendMatch)
            t1 = ph.exhaustion;
        }
      if(t != 2 && m_structure.GetPhase(PERIOD_M30, HB_LAYER_MAIN, ph))
        {
         bool trendMatch = (priorDir < 0 ? (ph.phase == HB_PHASE_DOWNTREND)
                                         : (ph.phase == HB_PHASE_UPTREND));
         if(trendMatch)
            t2 = 0.7 * ph.exhaustion;
        }
      ev.exhaustionTerm = MathMax(t1, t2);
      string exhSource = (t2 >= t1 && t2 > 0.0 ? "M30" : TFName(t));

      //--- sweepLevelTerm: what the strongest story swept (3.5.2)
      ev.sweepLevelTerm = 0.0;
      if(strong.levelKind == HB_LVL_PREV_DAY || strong.levelKind == HB_LVL_PREV_WEEK)
         ev.sweepLevelTerm = 1.0;
      else if(strong.levelKind == HB_LVL_ZONE_EDGE)
         ev.sweepLevelTerm = 0.5;
      else if(strong.levelKind == HB_LVL_SWING)
        {
         double medLeg = m_cal.MedLegAmp(t);
         double amp = -1.0;
         SHB_Swing sw[];
         int ns = m_structure.GetSwings(m_data.Tf(t), HB_LAYER_MAIN, sw, 60, true);
         for(int i = 0; i < ns && amp < 0.0; i++)
            if(sw[i].id == strong.levelRefId)
               amp = sw[i].amplitudeFromPrev;
         if(amp < 0.0 && t + 1 < HB_TF_COUNT)
           {
            ns = m_structure.GetSwings(m_data.Tf(t + 1), HB_LAYER_MAIN, sw, 60, true);
            for(int i = 0; i < ns && amp < 0.0; i++)
               if(sw[i].id == strong.levelRefId)
                  amp = sw[i].amplitudeFromPrev;
           }
         if(amp >= 0.0 && medLeg > 0.0 && amp >= medLeg)
            ev.sweepLevelTerm = 1.0;
         else
            ev.sweepLevelTerm = 0.5;
        }

      //--- location weight and contextual strength (3.5.2 / 3.5.3)
      ev.locationWeight = HB_Clamp01(p.locWtZone * ev.zoneTerm
                                     + p.locWtPriorMove * ev.priorMoveTerm
                                     + p.locWtExhaustion * ev.exhaustionTerm
                                     + p.locWtSweep * ev.sweepLevelTerm);
      ev.contextualStrength = ev.rawStrength
                              * (p.locFloor + (1.0 - p.locFloor) * ev.locationWeight);

      //--- human-readable reasons (3.5.4)
      string reasons = TFName(t) + " " + (dir > 0 ? "bullish" : "bearish") + " "
                       + LowerType(strong.type);
      if(ev.zoneId >= 0)
         reasons += " at zone #" + IntegerToString(ev.zoneId)
                    + " (score " + IntegerToString((int)MathRound(zoneScore)) + ")";
      if(strong.priorMoveLegs > 0.0)
         reasons += " after a " + DoubleToString(strong.priorMoveLegs, 1) + "-leg "
                    + (dir > 0 ? "decline" : "rally");
      if(ev.exhaustionTerm > 0.0)
         reasons += "; " + exhSource + " exhausted";
      ev.reasons = reasons;
      return(ev);
     }
  };

#endif // HUBOT_EVIDENCEAGGREGATOR_MQH
