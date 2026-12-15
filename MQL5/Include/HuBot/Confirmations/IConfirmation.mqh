//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Confirmations/IConfirmation.mqh                          |
//| HuBot - confirmation interface (Part 1 lifecycle version) and the |
//| ring buffer used by all confirmation calculations.                |
//| Sources: O.7 (Part 1 builds classes + calculations), F.4 (no      |
//| Score/Veto interface), 5.15 item 4 (Part 5 delivers Evaluate).   |
//+------------------------------------------------------------------+
#ifndef HUBOT_ICONFIRMATION_MQH
#define HUBOT_ICONFIRMATION_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>

class CHB_StructureEngine;
class CHB_CandleReader;

//--- reset an output to the NA state (5.2: NA = weight 0, not score 0)
void HB_ConfReset(SHB_ConfOutput &out)
  {
   out.applicable   = false;
   out.score        = 0.0;
   out.waitMask     = 0;
   out.thresholdAdd = 0;
   out.riskMult     = 1.0;
   out.note         = "";
  }

//--- index (0 = newest closed) in `rates` of the bar containing `t`;
//| -1 = not found, which also covers "extreme bar not closed yet" (5.15 test 8)
int HB_BarIndexAt(const MqlRates &rates[], const datetime t, const ENUM_TIMEFRAMES tf)
  {
   const int n = ArraySize(rates);
   const int p = (int)PeriodSeconds(tf);
   for(int i = 0; i < n; i++)
      if(t >= rates[i].time && t < rates[i].time + p)
         return(i);
   return(-1);
  }

//--- clamp into [lo, hi] (score helper, 5.2)
double HB_Clamp(const double x, const double lo, const double hi)
  {
   if(x < lo) return(lo);
   if(x > hi) return(hi);
   return(x);
  }

//--- shared timeframe helper (M5=0, M15=1, M30=2; anything else = -1)
int HB_TfIndex(const ENUM_TIMEFRAMES tf)
  {
   if(tf == PERIOD_M5)  return(0);
   if(tf == PERIOD_M15) return(1);
   if(tf == PERIOD_M30) return(2);
   return(-1);
  }

//+------------------------------------------------------------------+
//| CHB_Ring - fixed-size ring of the last HB_IND_RING values, with   |
//| newest-first access and simple statistics (barsAgo 0 = newest).   |
//+------------------------------------------------------------------+
class CHB_Ring
  {
private:
   double m_v[HB_IND_RING];
   int    m_count;
   int    m_head;
public:
   CHB_Ring() : m_count(0), m_head(-1) { ArrayInitialize(m_v, 0.0); }

   void Push(const double v)
     {
      m_head = (m_head + 1) % HB_IND_RING;
      m_v[m_head] = v;
      if(m_count < HB_IND_RING)
         m_count++;
     }

   int Count() const { return(m_count); }

   double At(const int barsAgo) const
     {
      if(barsAgo < 0 || barsAgo >= m_count)
         return(0.0);
      int i = (m_head - barsAgo + HB_IND_RING) % HB_IND_RING;
      return(m_v[i]);
     }

   double Sum(const int period) const
     {
      double s = 0.0;
      int n = (period < m_count ? period : m_count);
      for(int k = 0; k < n; k++)
         s += At(k);
      return(s);
     }

   //--- population standard deviation of the newest `period` values
   double StdDev(const int period) const
     {
      int n = (period < m_count ? period : m_count);
      if(n < 2)
         return(0.0);
      double mean = Sum(n) / n;
      double acc = 0.0;
      for(int k = 0; k < n; k++)
        {
         double d = At(k) - mean;
         acc += d * d;
        }
      return(MathSqrt(acc / n));
     }

   //--- median of the newest `period` values
   double Median(const int period) const
     {
      int n = (period < m_count ? period : m_count);
      if(n <= 0)
         return(0.0);
      double tmp[HB_IND_RING];
      // MQL5 ArraySort takes no count argument: park the unused tail at
      // DBL_MAX so it sorts after the n real values and the median holds
      ArrayInitialize(tmp, DBL_MAX);
      for(int k = 0; k < n; k++)
         tmp[k] = At(k);
      ArraySort(tmp);
      if(n % 2 == 1)
         return(tmp[n / 2]);
      return((tmp[n / 2 - 1] + tmp[n / 2]) * 0.5);
     }

   double Max(const int period) const
     {
      int n = (period < m_count ? period : m_count);
      if(n <= 0)
         return(0.0);
      double m = At(0);
      for(int k = 1; k < n; k++)
         if(At(k) > m) m = At(k);
      return(m);
     }

   double Min(const int period) const
     {
      int n = (period < m_count ? period : m_count);
      if(n <= 0)
         return(0.0);
      double m = At(0);
      for(int k = 1; k < n; k++)
         if(At(k) < m) m = At(k);
      return(m);
     }
  };

//+------------------------------------------------------------------+
//| CHB_IConfirmation - Part 1 lifecycle interface.                   |
//| F.4: the old Score()/Veto() design is NOT built.                  |
//| Part 5 (5.11): Evaluate() added; Init gains structure/candles   |
//| inputs; scoring lives in each Conf_* (5.2) and the agg (5.8).   |
//+------------------------------------------------------------------+
class CHB_IConfirmation
  {
public:
   virtual string Name() const = 0;
   virtual bool   Init(CHB_DataManager *data, CHB_InstrumentProfile *prof,
                       CHB_ParamLibrary *lib, CHB_Calibrator *cal, CHB_Logger *log,
                       CHB_StructureEngine *structure, CHB_CandleReader *candles) = 0;
   //--- called once per CLOSED bar of `tf` (F.2 discipline)
   virtual void   Update(const ENUM_TIMEFRAMES tf) = 0;
   //--- Part 5 (5.11): raw input -> score/wait/threshold/risk (5.2)
   virtual bool   Evaluate(const int direction, const SHB_Setup &setup,
                           SHB_ConfOutput &out) const = 0;
   //--- one line of raw values for the debug log (Part 5 turns these into scores)
   virtual string Describe() const = 0;
   virtual void   Deinit() = 0;
  };

#endif // HUBOT_ICONFIRMATION_MQH
