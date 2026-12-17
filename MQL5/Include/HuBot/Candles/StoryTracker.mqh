//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Candles/StoryTracker.mqh                      |
//| HuBot Part 3: story store + follow-through tracking (3.4.4, D37).|
//|                                                                  |
//| Stories start PENDING and resolve to CONFIRMED, FAILED or EXPIRED|
//| within FollowWindowBars closed bars, using only closed bars - a  |
//| resolved story never changes status again. Persistence: none;    |
//| everything is rebuilt by WarmUp. The distribution counters feed  |
//| the OnTester report (3.11).                                      |
//+------------------------------------------------------------------+
#ifndef HUBOT_STORYTRACKER_MQH
#define HUBOT_STORYTRACKER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\Candles\CandleMetrics.mqh>

#define HB_STORY_RING      256      // stories kept per timeframe
#define HB_STORY_MONTHS    72       // month buckets for the distribution report
#define HB_STORY_EVQ      1024      // queued candles CSV rows (CREATED + RESOLVED)

//--- internal record: the spec story + its bar sequence for aging ----
struct SHB_StoryRec
  {
   SHB_Story s;
   long      seq;            // m_seq value at completion
  };

//+------------------------------------------------------------------+
//| CHB_StoryTracker - one instance owns all three timeframes.        |
//+------------------------------------------------------------------+
class CHB_StoryTracker
  {
private:
   CHB_DataManager      *m_data;
   CHB_StructureEngine  *m_structure;
   CHB_Calibrator       *m_cal;
   CHB_ParamLibrary     *m_lib;
   CHB_InstrumentProfile *m_prof;
   CHB_Logger           *m_log;
   CHB_CandleMetrics    *m_metrics;
   SHB_Params            m_ptf[HB_TF_COUNT];

   SHB_StoryRec m_ring[HB_TF_COUNT * HB_STORY_RING];
   long m_head[HB_TF_COUNT];        // monotonic write counter
   int  m_filled[HB_TF_COUNT];
   long m_seq[HB_TF_COUNT];         // closed bars processed (bar sequence)
   int  m_nextId;

   //--- distribution counters (3.11): follow status per TF, and
   //|  story counts per (month, TF, type)
   int  m_follow[HB_TF_COUNT][4];
   int  m_monthKey[HB_STORY_MONTHS];
   long m_monthCnt[HB_STORY_MONTHS][HB_TF_COUNT][11];
   int  m_monthN;

   //--- queued candles CSV rows
   SHB_CandleCsvEvent m_evq[HB_STORY_EVQ];
   long m_evqHead;
   int  m_evqCount;

   //+---------------------------------------------------------------+
   //| BreakBuffer (2.4.2 formula, reused)                            |
   //+---------------------------------------------------------------+
   double BreakBuffer(const int t) const
     {
      return(MathMax(m_ptf[t].breakMinSpreadMult * m_cal.MedSpread(t),
                     m_ptf[t].breakLegFrac * m_cal.MedLegAmp(t)));
     }

   int MonthSlot(const datetime t)
     {
      MqlDateTime dt;
      TimeToStruct(t, dt);
      int key = dt.year * 12 + (dt.mon - 1);
      for(int i = 0; i < m_monthN; i++)
         if(m_monthKey[i] == key)
            return(i);
      if(m_monthN >= HB_STORY_MONTHS)
         return(-1);
      m_monthKey[m_monthN] = key;
      for(int tf = 0; tf < HB_TF_COUNT; tf++)
         for(int ty = 0; ty < 11; ty++)
            m_monthCnt[m_monthN][tf][ty] = 0;
      return(m_monthN++);
     }

   void PushEvent(const SHB_CandleCsvEvent &e)
     {
      int slot = (int)(m_evqHead % HB_STORY_EVQ);
      m_evq[slot] = e;
      m_evqHead++;
      if(m_evqCount < HB_STORY_EVQ)
         m_evqCount++;
     }

   void FillStoryEvent(SHB_CandleCsvEvent &e, const int kind, const int t, const SHB_Story &s)
     {
      e.kind            = kind;
      e.time            = (kind == HB_CANDLE_EV_KIND_RESOLVED ? s.followTime : s.completionTime);
      e.tfIdx           = t;
      e.type            = (int)s.type;
      e.direction       = s.direction;
      e.strength        = s.strength;
      e.trigger         = s.triggerPrice;
      e.invalidation    = s.invalidationPrice;
      e.levelKind       = (int)s.levelKind;
      e.levelPrice      = s.levelPrice;
      e.priorMoveLegs   = s.priorMoveLegs;
      e.followStatus    = (int)s.followStatus;
      e.followStrength  = s.followStrength;
      e.evRaw = e.evLoc = e.evCtx = 0.0;
      e.evZoneTerm = e.evPriorTerm = e.evExhTerm = e.evSweepTerm = 0.0;
      e.reasons         = "";
     }

   //+---------------------------------------------------------------+
   //| resolve one story (only ever called while PENDING)             |
   //+---------------------------------------------------------------+
   void Resolve(SHB_StoryRec &r, const ENUM_HB_FOLLOW_STATUS st,
                const datetime when, const double strength, const int t)
     {
      r.s.followStatus   = st;
      r.s.followTime     = when;
      r.s.followStrength = strength;
      m_follow[t][(int)st]++;
      if(m_follow[t][0] > 0)
         m_follow[t][0]--;   // left PENDING
      SHB_CandleCsvEvent e;
      FillStoryEvent(e, HB_CANDLE_EV_KIND_RESOLVED, t, r.s);
      PushEvent(e);
      m_log.Info("STORY RESOLVED " + HB_StoryTypeName(r.s.type)
                 + " " + (r.s.direction > 0 ? "bull" : "bear")
                 + " " + TimeToString(when, TIME_DATE | TIME_SECONDS)
                 + " -> " + (st == HB_FOLLOW_CONFIRMED ? "CONFIRMED" :
                             (st == HB_FOLLOW_FAILED ? "FAILED" : "EXPIRED"))
                 + " strength=" + DoubleToString(r.s.followStrength, 3));
     }

public:
   bool Init(CHB_DataManager *data, CHB_StructureEngine *structure, CHB_Calibrator *cal,
             CHB_ParamLibrary *lib, CHB_InstrumentProfile *prof, CHB_Logger *log,
             CHB_CandleMetrics *metrics)
     {
      m_data = data; m_structure = structure; m_cal = cal; m_lib = lib;
      m_prof = prof; m_log = log; m_metrics = metrics;
      if(m_data == NULL || m_structure == NULL || m_cal == NULL || m_lib == NULL
         || m_prof == NULL || m_metrics == NULL)
         return(false);
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         m_ptf[t]    = m_lib.Get(m_prof.Class(), m_data.Tf(t));
         m_head[t]   = 0;
         m_filled[t] = 0;
         m_seq[t]    = 0;
         for(int st = 0; st < 4; st++)
            m_follow[t][st] = 0;
        }
      m_nextId   = 1;
      m_monthN   = 0;
      m_evqHead  = 0;
      m_evqCount = 0;
      return(true);
     }

   void Reset(const int t)
     {
      if(t >= 0 && t < HB_TF_COUNT)
        {
         m_head[t]   = 0;
         m_filled[t] = 0;
         m_seq[t]    = 0;
         for(int st = 0; st < 4; st++)
            m_follow[t][st] = 0;
        }
     }

   //+---------------------------------------------------------------+
   //| one closed bar: count it, store new stories, run follow-through|
   //| (spec order: detectors, then follow-through update)            |
   //+---------------------------------------------------------------+
   void OnNewBar(const int t, SHB_Story &stories[], const int count)
     {
      if(t < 0 || t >= HB_TF_COUNT)
         return;
      m_seq[t]++;

      //--- 1) store new stories: ids, counters, CREATED rows, INFO log
      for(int i = 0; i < count; i++)
        {
         //--- ring full: this write overwrites the oldest story, which
         //|  drops out of the query window (same contract as CandleMetrics:
         //|  m_head stays monotonic, m_filled is capped at HB_STORY_RING)
         int slot = (int)(m_head[t] % HB_STORY_RING);
         SHB_StoryRec r;
         r.s    = stories[i];
         r.s.id = m_nextId++;
         r.seq  = m_seq[t];
         m_ring[t * HB_STORY_RING + slot] = r;
         m_head[t]++;
         if(m_filled[t] < HB_STORY_RING)
            m_filled[t]++;
         //--- counters
         m_follow[t][0]++;   // PENDING
         int ms = MonthSlot(r.s.completionTime);
         if(ms >= 0)
            m_monthCnt[ms][t][(int)r.s.type]++;

         SHB_CandleCsvEvent e;
         FillStoryEvent(e, HB_CANDLE_EV_KIND_CREATED, t, r.s);
         PushEvent(e);

         if(r.s.strength >= 0.5)
            m_log.Info("STORY " + TimeToString(r.s.completionTime, TIME_DATE | TIME_SECONDS)
                       + " tf=" + TFName(t)
                       + " type=" + HB_StoryTypeName(r.s.type)
                       + " dir=" + (r.s.direction > 0 ? "+1" : "-1")
                       + " strength=" + DoubleToString(r.s.strength, 3)
                       + " trigger=" + DoubleToString(r.s.triggerPrice, m_prof.Digits())
                       + " invalidation=" + DoubleToString(r.s.invalidationPrice, m_prof.Digits())
                       + " level=" + (r.s.levelKind == HB_LVL_NONE ? string("-") :
                                      DoubleToString(r.s.levelPrice, m_prof.Digits()))
                       + " priorLegs=" + DoubleToString(r.s.priorMoveLegs, 2));

         //--- a same-direction DISPLACEMENT confirms pending stories (3.4.4)
         if(r.s.type == HB_ST_DISPLACEMENT)
           {
            for(int k = 0; k < m_filled[t]; k++)
              {
               int sk = (int)(((m_head[t] - 1 - k) % HB_STORY_RING + HB_STORY_RING) % HB_STORY_RING);
               int oi = t * HB_STORY_RING + sk;
               //--- same direction, still pending, and not the displacement itself
               if(m_ring[oi].s.id != r.s.id && m_ring[oi].s.followStatus == HB_FOLLOW_PENDING
                  && m_ring[oi].s.direction == r.s.direction)
                  Resolve(m_ring[oi], HB_FOLLOW_CONFIRMED, r.s.completionTime,
                          MathMin(1.0, r.s.strength), t);
              }
           }
        }

      //--- 2) follow-through of everything still PENDING (closed bars only)
      SHB_Candle c1;
      bool haveC = m_metrics.GetCandle(t, 1, c1);
      double buf    = BreakBuffer(t);
      double medLeg = m_cal.MedLegAmp(t);
      const SHB_Params p = m_ptf[t];
      for(int k = 0; k < m_filled[t]; k++)
        {
         int sk = (int)(((m_head[t] - 1 - k) % HB_STORY_RING + HB_STORY_RING) % HB_STORY_RING);
         int ri = t * HB_STORY_RING + sk;
         if(m_ring[ri].s.followStatus != HB_FOLLOW_PENDING)
            continue;
         long age = m_seq[t] - m_ring[ri].seq;
         if(age <= 0)
            continue;   // completed on this very bar: its close cannot beat its own trigger
         if(!haveC)
            continue;
         //--- outside the follow window: only EXPIRED (3.4.4: resolved
         //|  within FollowWindowBars closed bars - never later)
         if(age > p.followWindowBars)
           {
            Resolve(m_ring[ri], HB_FOLLOW_EXPIRED, c1.time, 0.0, t);
            continue;
           }
         bool confirmed, failed;
         if(m_ring[ri].s.direction > 0)
           {
            confirmed = (c1.close >= m_ring[ri].s.triggerPrice + buf);
            failed    = (c1.close <= m_ring[ri].s.invalidationPrice - buf);
           }
         else
           {
            confirmed = (c1.close <= m_ring[ri].s.triggerPrice - buf);
            failed    = (c1.close >= m_ring[ri].s.invalidationPrice + buf);
           }
         if(confirmed)
           {
            double away = (medLeg > 0.0 ? MathAbs(c1.close - m_ring[ri].s.triggerPrice) / medLeg : 1.0);
            Resolve(m_ring[ri], HB_FOLLOW_CONFIRMED, c1.time, MathMin(1.0, away), t);
           }
         else if(failed)
            Resolve(m_ring[ri], HB_FOLLOW_FAILED, c1.time, 0.0, t);
        }
     }

   string TFName(const int t) const
     {
      if(t == 2) return("M30");
      if(t == 1) return("M15");
      return("M5");
     }

   //+---------------------------------------------------------------+
   //| stories completed within the last lookbackBars closed bars     |
   //+---------------------------------------------------------------+
   int GetStories(const int t, const int lookbackBars, SHB_Story &out[], const int maxCount)
     {
      int n = 0;
      if(t < 0 || t >= HB_TF_COUNT)
         return(0);
      //--- never write past the caller's array (spec 3.7: caller sizes out[])
      int lim = (int)ArraySize(out);
      if(maxCount < lim)
         lim = maxCount;
      for(int k = 0; k < m_filled[t] && n < lim; k++)
        {
         int sk = (int)(((m_head[t] - 1 - k) % HB_STORY_RING + HB_STORY_RING) % HB_STORY_RING);
         const SHB_StoryRec r = m_ring[t * HB_STORY_RING + sk];
         long age = m_seq[t] - r.seq;
         if(age < 0)
            age = 0;
         if(age > lookbackBars)
            continue;
         out[n++] = r.s;
        }
      return(n);
     }

   int StoryAge(const int t, const int id)
     {
      if(t < 0 || t >= HB_TF_COUNT)
         return(-1);
      for(int k = 0; k < m_filled[t]; k++)
        {
         int sk = (int)(((m_head[t] - 1 - k) % HB_STORY_RING + HB_STORY_RING) % HB_STORY_RING);
         SHB_StoryRec r = m_ring[t * HB_STORY_RING + sk];
         if(r.s.id == id)
           {
            long age = m_seq[t] - r.seq;
            return(age < 0 ? 0 : (int)age);
           }
        }
      return(-1);
     }

   bool GetStoryById(const int id, SHB_Story &out)
     {
      for(int t = 0; t < HB_TF_COUNT; t++)
         for(int k = 0; k < m_filled[t]; k++)
           {
            int sk = (int)(((m_head[t] - 1 - k) % HB_STORY_RING + HB_STORY_RING) % HB_STORY_RING);
            SHB_StoryRec r = m_ring[t * HB_STORY_RING + sk];
            if(r.s.id == id)
              {
               out = r.s;
               return(true);
              }
           }
      return(false);
     }

   //+---------------------------------------------------------------+
   //| drain queued candles CSV rows (CREATED + RESOLVED)             |
   //+---------------------------------------------------------------+
   int DrainEvents(SHB_CandleCsvEvent &out[], const int maxCount)
     {
      int n = 0;
      long start = m_evqHead - m_evqCount;
      for(long i = start; i < m_evqHead && n < maxCount; i++)
        {
         int slot = (int)(((i % HB_STORY_EVQ) + HB_STORY_EVQ) % HB_STORY_EVQ);
         out[n++] = m_evq[slot];
        }
      //--- drop what was taken
      m_evqCount -= n;
      if(m_evqCount < 0)
         m_evqCount = 0;
      return(n);
     }

   int PendingEvents() const { return(m_evqCount); }

   //+---------------------------------------------------------------+
   //| OnTester distribution report (3.11): types per month per TF,   |
//| and follow-through status totals                                |
   //+---------------------------------------------------------------+
   void PrintDistribution()
     {
      if(m_log == NULL)
         return;
      for(int m = 0; m < m_monthN; m++)
        {
         int year = m_monthKey[m] / 12;
         int mon  = m_monthKey[m] % 12 + 1;
         for(int t = 0; t < HB_TF_COUNT; t++)
           {
            string line = "";
            for(int ty = 0; ty < 11; ty++)
               if(m_monthCnt[m][t][ty] > 0)
                  line += " " + HB_StoryTypeName((ENUM_HB_STORY_TYPE)ty) + "="
                          + IntegerToString((long)m_monthCnt[m][t][ty]);
            if(StringLen(line) > 0)
               m_log.Info("CANDLES " + TFName(t) + " " + IntegerToString(year) + "-"
                          + (mon < 10 ? "0" : "") + IntegerToString(mon) + line);
           }
        }
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         if(m_follow[t][0] + m_follow[t][1] + m_follow[t][2] + m_follow[t][3] == 0)
            continue;
         m_log.Info("FOLLOW " + TFName(t)
                    + " PENDING=" + IntegerToString(m_follow[t][0])
                    + " CONFIRMED=" + IntegerToString(m_follow[t][1])
                    + " FAILED=" + IntegerToString(m_follow[t][2])
                    + " EXPIRED=" + IntegerToString(m_follow[t][3]));
        }
     }
  };

#endif // HUBOT_STORYTRACKER_MQH
