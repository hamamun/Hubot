//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/RiskManager.mqh                                         |
//| HuBot - Part 4 section 4.7.4 account caution interface (stub until |
//| Part 7). Returns the account-level thresholdAdd and riskMult from |
//| the ladders in Part 1 section L. Until Part 7 exists the stub    |
//| returns 0 and 1.0. It also returns 0 and 1.0 whenever            |
//| InpDisableRiskManagement = true (D82): the ladder is bypassed,   |
//| and a bypassed block would log a WARNING (details in 7.3.1).     |
//| Self-test: default call = 0/1.0; disableRisk = true = 0/1.0.     |
//+------------------------------------------------------------------+
#ifndef HUBOT_RISKMGR_MQH
#define HUBOT_RISKMGR_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>

//+------------------------------------------------------------------+
//| CHB_RiskManager                                                    |
//+------------------------------------------------------------------+
class CHB_RiskManager
  {
private:
   CHB_Logger *m_log;
   bool        m_disableRisk;   // InpDisableRiskManagement (D82)
   bool        m_warned;

public:
   CHB_RiskManager() { m_log = NULL; m_disableRisk = false; m_warned = false; }

   bool Init(const bool disableRisk, CHB_Logger *log)
     {
      m_disableRisk = disableRisk;
      m_log = log;
      m_warned = false;
      return(true);
     }

   //--- 4.7.4: the account caution the Part 4 ledger must add
   bool GetAccountCaution(SHB_Caution &out)
     {
      out.thresholdAdd = 0;
      out.riskMult     = 1.0;
      out.reasons      = "";
      if(m_disableRisk)
        {
         //--- D82: bypassed entirely; warn once when it would have fired
         if(!m_warned && m_log != NULL)
           {
            m_log.Warn("RISK MANAGEMENT DISABLED (InpDisableRiskManagement=true) "
                       + "- account caution ladder bypassed (D82)");
            m_warned = true;
           }
         out.reasons = "bypassed-D82";
         return(true);
        }
      //--- Part 7 will fill the losing-streak / drawdown / daily-loss ladders
      out.reasons = "stub";
      return(true);
     }
  };

#endif // HUBOT_RISKMGR_MQH
