//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/CandleReader.mqh                              |
//| HuBot Part 3: CHB_CandleReader facade (section 3.7).              |
//|                                                                  |
//| Order inside OnNewBar(tf): metrics, single-candle traits, story   |
//| detectors, follow-through update, log (3.7). Runs after          |
//| StructureEngine.OnNewBar(tf), order M30, M15, M5 (3.1).          |
//| Persistence: none - WarmUp() rebuilds everything (D30).          |
//+------------------------------------------------------------------+
#ifndef HUBOT_CANDLEREADER_MQH
#define HUBOT_CANDLEREADER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\Candles\CandleMetrics.mqh>
#include <HuBot\Candles\SingleCandleReader.mqh>
#include <HuBot\Candles\StoryDetectors.mqh>
#include <HuBot\Candles\StoryTracker.mqh>
#include <HuBot\Candles\EvidenceAggregator.mqh>

#define HB_CANDLE_EVQ 1024     // facade queue for EVIDENCE rows

//+------------------------------------------------------------------+
//| CHB_CandleReader - public interface exactly as spec 3.7           |
//+------------------------------------------------------------------+
class CHB_CandleReader
  {
private:
   CHB_DataManager          *m_data;
   CHB_InstrumentProfile    *m_prof;
   CHB_ParamLibrary         *m_lib;
   CHB_Calibrator           *m_cal;
   CHB_StructureEngine      *m_structure;
   CHB_Logger               *m_log;
   SHB_Params                m_ptf[HB_TF_COUNT];

   CHB_CandleMetrics        m_metrics;
   CHB_SingleCandleReader   m_reads;
   CHB_StoryDetectors       m_det;
   CHB_StoryTracker         m_tracker;
   CHB_EvidenceAggregator   m_evid;

   //--- facade-owned queue of EVIDENCE rows (3.11)
   SHB_CandleCsvEvent m_evq[HB_CANDLE_EVQ];
   long m_evqHead;
   int  m_evqCount;

   int Tfi(const ENUM_TIMEFRAMES tf) const
     {
      if(tf == PERIOD_M5)  return(0);
      if(tf == PERIOD_M15) return(1);
      if(tf == PERIOD_M30) return(2);
      return(-1);
     }

   string TFName(const int t) const
     {
      if(t == 2) return("M30");
      if(t == 1) return("M15");
      return("M5");
     }

   void PushEvidence(const SHB_Evidence &ev, const datetime when, const int t)
     {
      int slot = (int)(m_evqHead % HB_CANDLE_EVQ);
      SHB_CandleCsvEvent e;
      e.kind            = HB_CANDLE_EV_KIND_EVIDENCE;
      e.time            = when;
      e.tfIdx           = t;
      e.type            = (int)ev.strongestType;
      e.direction       = ev.direction;
      e.strength        = ev.contextualStrength;
      e.trigger = e.invalidation = 0.0;
      e.levelKind       = (int)HB_LVL_NONE;
      e.levelPrice      = 0.0;
      e.priorMoveLegs   = 0.0;
      e.followStatus    = (int)HB_FOLLOW_PENDING;
      e.followStrength  = 0.0;
      e.evRaw           = ev.rawStrength;
      e.evLoc           = ev.locationWeight;
      e.evCtx           = ev.contextualStrength;
      e.evZoneTerm      = ev.zoneTerm;
      e.evPriorTerm     = ev.priorMoveTerm;
      e.evExhTerm       = ev.exhaustionTerm;
      e.evSweepTerm     = ev.sweepLevelTerm;
      e.reasons         = ev.reasons;
      m_evq[slot] = e;
      m_evqHead++;
      if(m_evqCount < HB_CANDLE_EVQ)
         m_evqCount++;
     }

   //+---------------------------------------------------------------+
   //| one closed bar through the whole pipeline (shared by live and  |
   //| warm-up so both paths are identical - D30 / test 4)            |
   //+---------------------------------------------------------------+
   void ProcessBar(const int t)
     {
      SHB_Candle c;
      if(!m_metrics.GetCandle(t, 1, c))
         return;
      m_reads.OnClosedBar(t, c, m_ptf[t]);
      SHB_Story tmp[16];
      int cnt = 0;
      m_det.Detect(t, tmp, cnt);
      m_tracker.OnNewBar(t, tmp, cnt);
      //--- evidence rows only at M5 close (3.11)
      if(t == 0)
        {
         for(int dir = 1; dir >= -1; dir -= 2)
           {
            SHB_Evidence ev = m_evid.Get(t, dir, 0);
            if(ev.contextualStrength >= 0.40)
               PushEvidence(ev, c.time, t);
           }
        }
     }

   void WriteRow(int h, const SHB_CandleCsvEvent &e)
     {
      string tfName = TFName(e.tfIdx);
      if(e.kind == HB_CANDLE_EV_KIND_EVIDENCE)
        {
         string rs = e.reasons;
         StringReplace(rs, ",", ";");
         FileWriteString(h, TimeToString(e.time, TIME_DATE | TIME_SECONDS) + "," + tfName
                            + ",EVIDENCE," + HB_StoryTypeName((ENUM_HB_STORY_TYPE)e.type)
                            + "," + IntegerToString(e.direction)
                            + "," + DoubleToString(e.evRaw, 4)
                            + "," + DoubleToString(e.evLoc, 4)
                            + "," + DoubleToString(e.evCtx, 4)
                            + "," + DoubleToString(e.evZoneTerm, 3)
                            + "," + DoubleToString(e.evPriorTerm, 3)
                            + "," + DoubleToString(e.evExhTerm, 3)
                            + "," + DoubleToString(e.evSweepTerm, 3)
                            + "," + rs + "\n");
        }
      else
        {
         FileWriteString(h, TimeToString(e.time, TIME_DATE | TIME_SECONDS) + "," + tfName
                            + "," + (e.kind == HB_CANDLE_EV_KIND_CREATED ? "STORY_CREATED"
                                                                        : "STORY_RESOLVED")
                            + "," + HB_StoryTypeName((ENUM_HB_STORY_TYPE)e.type)
                            + "," + IntegerToString(e.direction)
                            + "," + DoubleToString(e.strength, 4)
                            + "," + DoubleToString(e.trigger, m_prof.Digits())
                            + "," + DoubleToString(e.invalidation, m_prof.Digits())
                            + "," + IntegerToString(e.levelKind)
                            + "," + DoubleToString(e.levelPrice, m_prof.Digits())
                            + "," + DoubleToString(e.priorMoveLegs, 3)
                            + "," + IntegerToString(e.followStatus)
                            + "," + DoubleToString(e.followStrength, 4) + "\n");
        }
     }

public:
   //+---------------------------------------------------------------+
   //| Init: sub-modules in dependency order (3.12 build order)       |
   //+---------------------------------------------------------------+
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *profile, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_StructureEngine *structure, CHB_Logger *log)
     {
      m_data = data; m_prof = profile; m_lib = lib; m_cal = cal;
      m_structure = structure; m_log = log;
      if(m_data == NULL || m_prof == NULL || m_lib == NULL || m_cal == NULL
         || m_structure == NULL || m_log == NULL)
         return(false);
      for(int t = 0; t < HB_TF_COUNT; t++)
         m_ptf[t] = m_lib.Get(m_prof.Class(), m_data.Tf(t));
      m_evqHead = 0;
      m_evqCount = 0;
      if(!m_metrics.Init(m_data, m_prof, m_lib, m_cal, m_log))
         return(false);
      m_reads.Init(m_metrics.Capacity(0), m_metrics.Capacity(1), m_metrics.Capacity(2));
      if(!m_det.Init(m_data, m_structure, m_cal, m_lib, m_prof, m_log, &m_metrics, &m_reads))
         return(false);
      if(!m_tracker.Init(m_data, m_structure, m_cal, m_lib, m_prof, m_log, &m_metrics))
         return(false);
      if(!m_evid.Init(m_data, m_structure, m_cal, m_lib, m_prof, m_log, &m_tracker))
         return(false);
      return(true);
     }

   //+---------------------------------------------------------------+
   //| WarmUp: replay the last CandleBufferBars closed bars per TF    |
   //| through the exact live pipeline (D30, test 4)                  |
   //+---------------------------------------------------------------+
   bool WarmUp()
     {
      uint t0 = GetTickCount();
      long total = 0;
      bool ok = true;
      for(int t = 0; t < HB_TF_COUNT; t++)
        {
         ENUM_TIMEFRAMES tf = m_data.Tf(t);
         int n = m_metrics.Capacity(t);
         MqlRates r[];
         m_metrics.Reset(t);
         m_reads.Reset(t);
         m_tracker.Reset(t);
         bool full = m_data.GetRates(tf, 1, n + 2, r);
         int got = ArraySize(r);   // CopyRates fills what exists when short
         if(got < 50)              // fewer than 50 closed candles (3.10)
           {
            m_log.Warn("CANDLE warm-up: fewer than 50 closed candles on " + TFName(t)
                       + " - empty results");
            ok = false;
            continue;
           }
         if(!full)                 // 50..CandleBufferBars-1 bars: replay what exists
            m_log.Warn("CANDLE warm-up: partial history on " + TFName(t)
                       + " bars=" + IntegerToString(got) + " of " + IntegerToString(n + 2));
         int use = (int)MathMin(n, got - 2);
         for(int i = use; i >= 0; i--)
           {
            m_metrics.FeedBar(t, r[i], r[i + 1]);
            ProcessBar(t);
            total++;
            //--- drain mid-replay: the 1024-row event queue overflowed in
            //|  long warm-ups (oldest rows were silently overwritten)
            if(m_tracker.PendingEvents() > 512)
               WriteCandlesCsv();
           }
        }
      //--- flush every queued warm-up row (created + resolved + evidence)
      int guard = 0;
      while((m_tracker.PendingEvents() > 0 || m_evqCount > 0) && guard++ < 64)
         WriteCandlesCsv();
      m_log.Info("CANDLE warm-up done bars=" + IntegerToString(total)
                 + " ms=" + IntegerToString((int)(GetTickCount() - t0)));
      return(ok);
     }

   //+---------------------------------------------------------------+
   //| OnNewBar: called after StructureEngine.OnNewBar(tf) (3.1)      |
   //+---------------------------------------------------------------+
   void OnNewBar(const ENUM_TIMEFRAMES tf)
     {
      int t = Tfi(tf);
      if(t < 0)
         return;
      uint t0 = GetTickCount();
      m_metrics.OnClosedBar(t);
      ProcessBar(t);
      //--- DEBUG line per candle read + per-bar timing (3.11, test 14)
      SHB_Candle c;
      if(m_metrics.GetCandle(t, 1, c))
         m_log.Debug("CANDLE " + TimeToString(c.time, TIME_DATE | TIME_SECONDS)
                     + " " + TFName(t)
                     + " o=" + DoubleToString(c.open, m_prof.Digits())
                     + " h=" + DoubleToString(c.high, m_prof.Digits())
                     + " l=" + DoubleToString(c.low, m_prof.Digits())
                     + " c=" + DoubleToString(c.close, m_prof.Digits())
                     + " range=" + DoubleToString(c.range, m_prof.Digits())
                     + " bodyR=" + DoubleToString(c.bodyRatio, 3)
                     + " closePos=" + DoubleToString(c.closePos, 3)
                     + " rangeRank=" + DoubleToString(c.rangeRank, 3)
                     + " volRel=" + DoubleToString(c.volRel, 2)
                     + " ms=" + IntegerToString((int)(GetTickCount() - t0)));
      WriteCandlesCsv();
     }

   //+---------------------------------------------------------------+
   //| Spec 3.7 queries                                               |
   //+---------------------------------------------------------------+
   bool GetCandle(const ENUM_TIMEFRAMES tf, const int shift, SHB_Candle &out)
     {
      int t = Tfi(tf);
      return(t >= 0 ? m_metrics.GetCandle(t, shift, out) : false);
     }

   bool GetRead(const ENUM_TIMEFRAMES tf, const int shift, SHB_CandleRead &out)
     {
      int t = Tfi(tf);
      return(t >= 0 ? m_reads.GetRead(t, shift, out) : false);
     }

   int GetStories(const ENUM_TIMEFRAMES tf, const int lookbackBars, SHB_Story &out[],
                  const int maxCount)
     {
      int t = Tfi(tf);
      return(t >= 0 ? m_tracker.GetStories(t, lookbackBars, out, maxCount) : 0);
     }

   bool GetStoryById(const int id, SHB_Story &out)
     { return(m_tracker.GetStoryById(id, out)); }

   SHB_Evidence GetEvidence(const ENUM_TIMEFRAMES tf, const int direction,
                            const int lookbackBars = 0)
     {
      SHB_Evidence ev;
      ev.direction = direction;
      ev.tf = tf;
      ev.rawStrength = 0.0; ev.locationWeight = 0.0; ev.contextualStrength = 0.0;
      ev.zoneTerm = ev.priorMoveTerm = ev.exhaustionTerm = ev.sweepLevelTerm = 0.0;
      ev.storyCount = 0; ev.strongestStoryId = -1; ev.strongestType = HB_ST_REJECTION;
      ev.familyMask = 0; ev.followConfirmed = false; ev.zoneId = -1; ev.reasons = "";
      int t = Tfi(tf);
      if(t < 0)
         return(ev);
      return(m_evid.Get(t, direction, lookbackBars));
     }

   double PriorMove(const ENUM_TIMEFRAMES tf, const int bars, int &direction)
     {
      direction = 0;
      int t = Tfi(tf);
      if(t < 0 || bars < 1)
         return(0.0);
      SHB_Candle c1, c2;
      if(!m_metrics.GetCandle(t, 1, c1) || !m_metrics.GetCandle(t, bars + 1, c2))
         return(0.0);
      double medLeg = m_cal.MedLegAmp(t);
      if(medLeg <= 0.0)
         return(0.0);
      double net = c1.close - c2.close;
      direction = (net > 0.0 ? 1 : (net < 0.0 ? -1 : 0));
      return(net / medLeg);
     }

   //+---------------------------------------------------------------+
   //| verification output (3.11): append queued rows to              |
   //| candles_<symbol>.csv                                          |
   //+---------------------------------------------------------------+
   void WriteCandlesCsv()
     {
      if(m_tracker.PendingEvents() == 0 && m_evqCount == 0)
         return;
      string path = HB_FILES_DIR + "candles_" + HB_SanitizeName(m_prof.Symbol()) + ".csv";
      int h = FileOpen(path, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
      bool existed = (h != INVALID_HANDLE);
      if(!existed)
         h = FileOpen(path, FILE_WRITE | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
      if(h == INVALID_HANDLE)
        {
         m_log.Warn("candles CSV cannot be written: " + path);
         return;   // events stay queued and are retried next bar
        }
      if(!existed || FileSize(h) == 0)
         FileWriteString(h, "time,tf,event,type,direction,strength,trigger,invalidation,"
                            "levelKind,levelPrice,priorMoveLegs,followStatus,followStrength\n");
      else
         FileSeek(h, 0, SEEK_END);
      //--- tracker rows (CREATED + RESOLVED), drained in batches
      SHB_CandleCsvEvent batch[256];
      int guard = 0;
      while(m_tracker.PendingEvents() > 0 && guard++ < 32)
        {
         int n = m_tracker.DrainEvents(batch, 256);
         if(n <= 0)
            break;
         for(int i = 0; i < n; i++)
            WriteRow(h, batch[i]);
        }
      //--- facade evidence rows
      long start = m_evqHead - m_evqCount;
      for(long i = start; i < m_evqHead; i++)
        {
         int slot = (int)(((i % HB_CANDLE_EVQ) + HB_CANDLE_EVQ) % HB_CANDLE_EVQ);
         WriteRow(h, m_evq[slot]);
        }
      m_evqCount = 0;
      FileClose(h);
     }

   //+---------------------------------------------------------------+
   //| OnTester distribution report (3.11)                            |
   //+---------------------------------------------------------------+
   void PrintDistribution() { m_tracker.PrintDistribution(); }
  };

#endif // HUBOT_CANDLEREADER_MQH
