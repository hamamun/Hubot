//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Forecast/StopPlanner.mqh                       |
//| HuBot - Part 6 (6.3): stop loss at the invalidation point (D63).  |
//| Never an ATR multiple, never tightened; rounded outward; pushed   |
//| outward to the broker's stops level and re-checked.              |
//+------------------------------------------------------------------+
#ifndef HUBOT_FORECAST_STOPPLANNER_MQH
#define HUBOT_FORECAST_STOPPLANNER_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>

//+------------------------------------------------------------------+
//| CHB_StopPlanner                                                   |
//+------------------------------------------------------------------+
class CHB_StopPlanner
  {
private:
   CHB_DataManager        *m_data;
   CHB_InstrumentProfile  *m_prof;
   CHB_ParamLibrary       *m_lib;
   CHB_Calibrator         *m_cal;
   CHB_StructureEngine    *m_struct;
   CHB_Logger             *m_log;
   SHB_Params              m_p;

public:
   CHB_StopPlanner()
     {
      m_data = NULL; m_prof = NULL; m_lib = NULL; m_cal = NULL;
      m_struct = NULL; m_log = NULL;
     }
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_StructureEngine *structure, CHB_Logger *log)
     {
      m_data = data; m_prof = prof; m_lib = lib; m_cal = cal;
      m_struct = structure; m_log = log;
      if(m_prof == NULL || m_lib == NULL || m_cal == NULL)
         return(false);
      m_p = m_lib.Get(m_prof.Class(), PERIOD_M5);
      return(true);
     }

   //--- PenBuf (6.3): the anchor zone's typical poke, else the
   //|  calibrator fallback. Swing / pullback anchors always fallback.
   double PenBuffer(const SHB_Setup &setup) const
     {
      const double fallback = m_cal.PenFallback(0);      // penFallback(M5)
      if(setup.anchorKind != HB_ANCHOR_ZONE)
         return(fallback);
      SHB_Zone z;
      if(m_struct == NULL || !m_struct.GetZoneById(setup.anchorId, z))
         return(fallback);
      if(z.touchCount < 2)
         return(fallback);
      if(z.penetrationMedian <= 0.0)
         return(fallback);
      return(z.penetrationMedian);
     }

   //--- the stop from the invalidation point only (D63: entry-independent)
   //|  buy: sl = ext - (PenBuf + SpreadBuf), rounded OUTWARD to tick
   double SlFromExtreme(const SHB_Setup &setup, const double spread) const
     {
      const double penBuf   = PenBuffer(setup);
      const double spreadBuf = MathAbs(spread);          // 1.0 x spread (6.3)
      const double buffer   = penBuf + spreadBuf;
      const double tick     = m_prof.TickSize();
      const int    digits   = m_prof.Digits();
      double sl;
      if(setup.direction > 0)
         sl = setup.candidateExtreme - buffer;
      else
         sl = setup.candidateExtreme + buffer;
      //--- round outward (away from the entry side)
      if(tick > 0.0)
         sl = (setup.direction > 0) ? MathFloor(sl / tick) * tick
                                    : MathCeil(sl / tick) * tick;
      return(NormalizeDouble(sl, digits));
     }

   //--- push the stop outward to the broker's stops level (6.3), then
   //|  re-round outward; never moves the stop inward
   void PushToStopsLevel(const double entry, double &sl) const
     {
      const double tick   = m_prof.TickSize();
      const int    digits = m_prof.Digits();
      const double minDist = (double)m_prof.StopsLevel() * m_prof.Point();
      if(minDist <= 0.0)
         return;
      double dist = MathAbs(entry - sl);
      if(dist >= minDist)
         return;
      sl = (entry > sl) ? entry - minDist : entry + minDist;   // outward
      if(tick > 0.0)
         sl = (entry > sl) ? MathFloor(sl / tick) * tick
                           : MathCeil(sl / tick) * tick;
      sl = NormalizeDouble(sl, digits);
     }

   //--- MaxStop (6.3): 90th percentile of raw M15 leg amplitudes
   double MaxStop() const
     {
      return(m_cal.LegAmpPercentile(1, m_p.stopMaxPct));
     }
   //--- MinStop (6.3): spread is at most SpreadMaxFracOfStop of S,
   //|  and never inside the stops level
   double MinStop(const double spread) const
     {
      double s = MathAbs(spread) / m_p.spreadMaxFracOfStop;
      const double stopsDist = (double)m_prof.StopsLevel() * m_prof.Point();
      if(stopsDist > s)
         s = stopsDist;
      return(s);
     }
  };

#endif // HUBOT_FORECAST_STOPPLANNER_MQH
