//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Confirmations/ConfAggregator.mqh                         |
//| HuBot - holds the 7 confirmations (F.3). Part 1: lifecycle + raw  |
//| value refresh in M30 -> M15 -> M5 order. Part 5 adds weights,    |
//| Evaluate() and the SHB_IndicatorResult aggregation.               |
//| Sources: E.2 (module table), O.7.                                 |
//+------------------------------------------------------------------+
#ifndef HUBOT_CONFAGGREGATOR_MQH
#define HUBOT_CONFAGGREGATOR_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Confirmations\IConfirmation.mqh>
#include <HuBot\Confirmations\Conf_Volatility.mqh>
#include <HuBot\Confirmations\Conf_EMA.mqh>
#include <HuBot\Confirmations\Conf_ZScore.mqh>
#include <HuBot\Confirmations\Conf_RSIDiv.mqh>
#include <HuBot\Confirmations\Conf_Regime.mqh>
#include <HuBot\Confirmations\Conf_RelVolume.mqh>
#include <HuBot\Confirmations\Conf_Squeeze.mqh>

#define HB_CONF_COUNT 7

//+------------------------------------------------------------------+
//| CHB_ConfAggregator                                                |
//+------------------------------------------------------------------+
class CHB_ConfAggregator
  {
private:
   CHB_Logger *m_log;
   CHB_ParamLibrary *m_lib;
   ENUM_HB_INSTRUMENT_CLASS m_cls;
   CHB_StructureEngine *m_structure;
   CHB_CandleReader    *m_candles;
   //--- typed owners (deleted by exact type - no virtual destructors needed)
   CHB_Conf_Volatility *m_cATR;
   CHB_Conf_EMA           *m_cEMA;
   CHB_Conf_ZScore        *m_cZ;
   CHB_Conf_RSIDiv        *m_cRSI;
   CHB_Conf_Regime        *m_cREG;
   CHB_Conf_RelVolume     *m_cRV;
   CHB_Conf_Squeeze       *m_cSQ;
   //--- uniform access for Part 5
   CHB_IConfirmation     *m_items[HB_CONF_COUNT];

public:
   CHB_ConfAggregator()
     {
      m_log = NULL;
      m_lib = NULL;
      m_cls = HB_CLASS_OTHER;
      m_cATR = NULL; m_cEMA = NULL; m_cZ = NULL; m_cRSI = NULL;
      m_cREG = NULL; m_cRV = NULL; m_cSQ = NULL;
      for(int i = 0; i < HB_CONF_COUNT; i++)
         m_items[i] = NULL;
     }

   //+------------------------------------------------------------------+
   //| Part 5 (5.6/5.7/5.8): IND = clamp(50 + 50 x sum(w*s)/W, 0, 100) |
   //| with class modifiers, ablation, waits, caution and caps.         |
   //+------------------------------------------------------------------+
   SHB_IndicatorResult Evaluate(const int direction, const SHB_Setup &setup)
     {
      const uint t0 = GetTickCount();
      SHB_IndicatorResult r;
      r.score        = 50.0;
      r.waitMask     = 0;
      r.thresholdAdd = 0;
      r.riskMult     = 1.0;
      r.reasons      = "";
      r.breakdown    = "";
      r.supportCount = 0;
      r.opposeCount  = 0;
      r.naMask       = 0;
      for(int i = 0; i < 7; i++)
         r.s[i] = 0.0;
      if(m_lib == NULL)
         return(r);                            // not inited: neutral 50 (5.6)
      const SHB_Params p = m_lib.Get(m_cls, PERIOD_M15);
      double w[HB_CONF_COUNT];
      w[HB_IND_VOLATILITY] = p.indWVolatility;
      w[HB_IND_EMA]        = p.indWEMA;
      w[HB_IND_ZSCORE]     = p.indWZScore;
      w[HB_IND_RSIDIV]     = p.indWRSIDiv;
      w[HB_IND_REGIME]     = p.indWRegime;
      w[HB_IND_RELVOLUME]  = p.indWRelVolume;
      w[HB_IND_SQUEEZE]    = p.indWSqueeze;
      //--- class modifiers (5.5) via the library multipliers (G.1), then
      //|  W = sum of enabled weights (5.6)
      w[HB_IND_RELVOLUME] *= p.relVolWeightMult;   // 0.8 forex / 1.2 index+stock
      w[HB_IND_REGIME]    *= p.regimeWeightMult;   // 1.1 crypto
      w[HB_IND_ZSCORE]    *= p.zWeightMult;        // 1.1 crypto
      double num = 0.0, W = 0.0;
      int    wait = 0, tac = 0;
      double rm = 1.0;
      string parts[HB_CONF_COUNT];
      string lab[HB_CONF_COUNT] = {"Vol", "EMA", "Z", "RSIDiv", "Regime", "RelVol", "Squeeze"};
      for(int i = 0; i < HB_CONF_COUNT; i++)
        {
         //--- ablation (5.12): bit i set -> weight 0; release builds mask = 0
         if(((HB_ABLATE_MASK >> i) & 1) != 0)
            w[i] = 0.0;
         SHB_ConfOutput o;
         HB_ConfReset(o);
         if(m_items[i] != NULL)
            m_items[i].Evaluate(direction, setup, o);
         r.s[i] = (o.applicable ? o.score : 0.0);
         if(!o.applicable)
           {
            r.naMask |= (1 << i);
            parts[i] = lab[i] + " NA";
           }
         else
            parts[i] = lab[i] + " " + DoubleToString(o.score, 2)
                       + (o.note == "" ? "" : " (" + o.note + ")");
         num += w[i] * r.s[i];                 // NA contributes 0 through its weight
         W   += w[i];
         wait |= o.waitMask;
         tac  += o.thresholdAdd;
         rm   *= o.riskMult;
         if(r.s[i] >= 0.3)  r.supportCount++;
         if(r.s[i] <= -0.3) r.opposeCount++;
        }
      double ind = (W > 0.0 ? 50.0 + 50.0 * num / W : 50.0);   // all NA -> exactly 50
      ind = MathMax(0.0, MathMin(100.0, ind));
      //--- agreement caution (5.8): disagreeing crowd, risk unchanged
      if(r.opposeCount >= 3)
         tac += p.indDisagreeAdd;               // +5, riskMult 1.00
      //--- caps (5.8)
      if(tac > p.maxIndThresholdAdd)
         tac = p.maxIndThresholdAdd;            // at most 10
      if(rm < p.indMinRiskMult)
         rm = p.indMinRiskMult;                 // never below 0.60
      r.waitMask     = wait;
      r.thresholdAdd = tac;
      r.riskMult     = rm;
      //--- test-11 hook (5.15): force IND, side effects off for reproducibility
      if(HB_FORCE_IND_VALUE >= 0)
        {
         r.score        = (double)HB_FORCE_IND_VALUE;
         r.waitMask     = 0;
         r.thresholdAdd = 0;
         r.riskMult     = 1.0;
        }
      else
         r.score = ind;
      r.breakdown = "IND " + DoubleToString(r.score, 1) + " [";
      for(int i = 0; i < HB_CONF_COUNT; i++)
         r.breakdown += (i > 0 ? ", " : "") + parts[i];
      r.breakdown += "]";
      r.reasons = "";
      if(HB_FORCE_IND_VALUE < 0)                // forced runs: no side effects to report
        {
         if(wait != 0)
            r.reasons = "HV-wait";
         if(r.opposeCount >= 3)
            r.reasons += (r.reasons == "" ? "" : " ") + "disagree+" + IntegerToString(p.indDisagreeAdd);
         if(tac > 0)
            r.reasons += (r.reasons == "" ? "" : " ") + "indCaution=" + IntegerToString(tac);
         if(rm < 1.0)
            r.reasons += (r.reasons == "" ? "" : " ") + "risk=" + DoubleToString(rm, 2);
        }
      if(m_log != NULL)
         m_log.Info(r.breakdown + " dir=" + IntegerToString(direction)
                    + " setup=" + IntegerToString(setup.id)
                    + (r.reasons == "" ? "" : " (" + r.reasons + ")")
                    + " " + IntegerToString((int)(GetTickCount() - t0)) + "ms");
      return(r);
     }

   //--- Part 9 read-only market-data snapshot for the dashboard.
   double RegimeER(const int t) const
     { return(m_cREG != NULL ? m_cREG.ER(t) : 0.0); }

   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log,
             CHB_StructureEngine *structure, CHB_CandleReader *candles)
     {
      m_log       = log;
      m_lib       = lib;
      m_cls       = (prof != NULL ? prof.Class() : HB_CLASS_OTHER);
      m_structure = structure;
      m_candles   = candles;
      m_cATR = new CHB_Conf_Volatility();
      m_cEMA = new CHB_Conf_EMA();
      m_cZ   = new CHB_Conf_ZScore();
      m_cRSI = new CHB_Conf_RSIDiv();
      m_cREG = new CHB_Conf_Regime();
      m_cRV  = new CHB_Conf_RelVolume();
      m_cSQ  = new CHB_Conf_Squeeze();
      m_items[0] = m_cATR;
      m_items[1] = m_cEMA;
      m_items[2] = m_cZ;
      m_items[3] = m_cRSI;
      m_items[4] = m_cREG;
      m_items[5] = m_cRV;
      m_items[6] = m_cSQ;
      bool ok = true;
      for(int i = 0; i < HB_CONF_COUNT; i++)
         if(!m_items[i].Init(data, prof, lib, cal, log, structure, candles))
            ok = false;
      if(ok && m_log != NULL)
         m_log.Debug("ConfAggregator: 7 confirmations initialized");
      return(ok);
     }

   //--- refresh all seven once per closed bar of `tf` (F.2)
   void Update(const ENUM_TIMEFRAMES tf)
     {
      const uint t0 = GetTickCount();
      for(int i = 0; i < HB_CONF_COUNT; i++)
         if(m_items[i] != NULL)
            m_items[i].Update(tf);
      if(m_log != NULL)
         m_log.Debug("IND update " + EnumToString(tf) + " "
                     + IntegerToString((int)(GetTickCount() - t0)) + "ms");
     }

   CHB_IConfirmation *Get(const int i) const
     {
      if(i < 0 || i >= HB_CONF_COUNT)
         return(NULL);
      return(m_items[i]);
     }
   int Count() const { return(HB_CONF_COUNT); }

   //--- typed getters (Part 5 formulas read the raw values through these)
   CHB_Conf_Volatility *Volatility() const { return(m_cATR); }
   CHB_Conf_EMA           *EMA() const     { return(m_cEMA); }
   CHB_Conf_ZScore        *ZScore() const  { return(m_cZ); }
   CHB_Conf_RSIDiv        *RSIDiv() const  { return(m_cRSI); }
   CHB_Conf_Regime        *Regime() const  { return(m_cREG); }
   CHB_Conf_RelVolume     *RelVolume() const { return(m_cRV); }
   CHB_Conf_Squeeze       *Squeeze() const { return(m_cSQ); }

   //--- one debug line with every raw value (INFO level at first cycle,
   //|  DEBUG afterwards - Controller decides when to call it)
   string Describe() const
     {
      string s = "";
      for(int i = 0; i < HB_CONF_COUNT; i++)
         if(m_items[i] != NULL)
            s += (i > 0 ? " || " : "") + m_items[i].Describe();
      return(s);
     }

   void Deinit()
     {
      for(int i = 0; i < HB_CONF_COUNT; i++)
         m_items[i] = NULL;
      if(m_cATR != NULL) { delete m_cATR; m_cATR = NULL; }
      if(m_cEMA != NULL) { delete m_cEMA; m_cEMA = NULL; }
      if(m_cZ   != NULL) { delete m_cZ;   m_cZ   = NULL; }
      if(m_cRSI != NULL) { delete m_cRSI; m_cRSI = NULL; }
      if(m_cREG != NULL) { delete m_cREG; m_cREG = NULL; }
      if(m_cRV  != NULL) { delete m_cRV;  m_cRV  = NULL; }
      if(m_cSQ  != NULL) { delete m_cSQ;  m_cSQ  = NULL; }
     }

   ~CHB_ConfAggregator() { Deinit(); }
  };

#endif // HUBOT_CONFAGGREGATOR_MQH
