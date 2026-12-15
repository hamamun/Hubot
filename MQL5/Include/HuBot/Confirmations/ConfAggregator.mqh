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
   bool        m_stubLogged;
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
      m_stubLogged = false;
      m_cATR = NULL; m_cEMA = NULL; m_cZ = NULL; m_cRSI = NULL;
      m_cREG = NULL; m_cRV = NULL; m_cSQ = NULL;
      for(int i = 0; i < HB_CONF_COUNT; i++)
         m_items[i] = NULL;
     }

   //+------------------------------------------------------------------+
   //| Part 4 section 4.6: the fixed indicator interface. Until Part 5  |
   //| is built this is the STUB: score 50 (neutral), no wait, no       |
   //| caution, logged once as "IND STUB" so it is obvious in the log.  |
   //+------------------------------------------------------------------+
   SHB_IndicatorResult Evaluate(const int direction, const SHB_Setup &setup)
     {
      SHB_IndicatorResult r;
      r.score         = 50.0;
      r.waitMask      = 0;
      r.thresholdAdd  = 0;
      r.riskMult      = 1.0;
      r.reasons       = "IND STUB (Part 5 not built)";
      r.breakdown     = "stub: neutral 50";
      r.supportCount  = 0;
      r.opposeCount   = 0;
      r.naMask        = 0;
      for(int i = 0; i < 7; i++)
         r.s[i] = 0.0;
      if(m_log != NULL && !m_stubLogged)
        {
         m_log.Info("IND STUB score=50 dir=" + IntegerToString(direction)
                    + " (Part 5 indicator layer not built yet)");
         m_stubLogged = true;
        }
      return(r);
     }

   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log)
     {
      m_log = log;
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
         if(!m_items[i].Init(data, prof, lib, cal, log))
            ok = false;
      if(ok && m_log != NULL)
         m_log.Debug("ConfAggregator: 7 confirmations initialized");
      return(ok);
     }

   //--- refresh all seven once per closed bar of `tf` (F.2)
   void Update(const ENUM_TIMEFRAMES tf)
     {
      for(int i = 0; i < HB_CONF_COUNT; i++)
         if(m_items[i] != NULL)
            m_items[i].Update(tf);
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
