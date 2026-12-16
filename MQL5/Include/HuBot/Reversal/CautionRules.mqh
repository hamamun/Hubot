//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Reversal/CautionRules.mqh                             |
//| HuBot - Part 4, sections 4.7.2 and 4.7.3: waits (temporary, never |
//| cancel a setup) and the graduated caution ledger (D50). The       |
//| ledger combines every factor into thresholdAdd, extraProofs and   |
//| riskMult exactly as section 4.7.3 specifies:                      |
//|   thresholdAdd = clamp(sum, -3, MaxThresholdAdd=20)               |
//|   extraProofs  = min(sumExtra, 2)                                 |
//|   riskMult     = max(product, 0.25)                               |
//| A single factor never makes a setup unreachable (highest single    |
//| factor = 65 + 15 = 80). Account caution arrives as a value (the   |
//| RiskManager stub is deliverable 9), so this file has no Part 7    |
//| dependency. Self-test: every ledger row contributes its exact     |
//| +add/+proof/xrisk values; INP-disabled account caution = 0/1.0;   |
//| waits set waitUntilTime to the max of active waits and expire     |
//| wholesale at that time (single waitUntilTime field, 4.11).        |
//+------------------------------------------------------------------+
#ifndef HUBOT_REVERSAL_CAUTIONRULES_MQH
#define HUBOT_REVERSAL_CAUTIONRULES_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Reversal\SetupBook.mqh>
#include <HuBot\Reversal\LocationAssessor.mqh>

//+------------------------------------------------------------------+
//| CHB_CautionRules                                                   |
//+------------------------------------------------------------------+
class CHB_CautionRules
  {
private:
   SHB_Params  m_p;          // M5 params (thresholds, alignment values)
   CHB_Logger *m_log;

public:
   CHB_CautionRules() { m_log = NULL; }

   bool Init(CHB_ParamLibrary *lib, const ENUM_HB_INSTRUMENT_CLASS cls,
             CHB_Logger *log)
     {
      m_log = log;
      m_p = lib.Get(cls, PERIOD_M5);
      return(true);
     }

   //+------------------------------------------------------------------+
   //| Waits (4.7.2): set a wait bit with its maximum duration          |
   //+------------------------------------------------------------------+
   void SetWait(SHB_Setup &s, const int bit, const int bars, const datetime now)
     {
      datetime until = now + bars * PeriodSeconds(PERIOD_M5);  // M5 bars (4.7.2 / 5.7)
      s.waitMask |= bit;
      if(until > s.waitUntilTime)
         s.waitUntilTime = until;
      s.lastUpdateTime = now;
     }

   //--- W5 indicator wait: at most IndicatorWaitMaxBars
   void SetIndicatorWait(SHB_Setup &s, const int waitMask, const datetime now)
     {
      if(waitMask == 0)
         return;
      SetWait(s, waitMask, m_p.indicatorWaitMaxBars, now);
     }

   //--- every wait has a maximum duration (4.7.2): expire the mask
   bool WaitExpired(const int idx, SHB_Setup &s, const datetime now)
     {
      if(s.waitMask == 0)
         return(false);
      if(now < s.waitUntilTime)
         return(false);
      if(m_log != NULL)
         m_log.Info("SETUP " + IntegerToString(s.id) + " WAIT expired mask="
                    + IntegerToString(s.waitMask));
      s.waitMask = 0;
      s.waitUntilTime = 0;
      s.lastUpdateTime = now;
      return(true);
     }

   //+------------------------------------------------------------------+
   //| 4.7.3 caution ledger: combine all factors into the setup         |
   //|  - location quality (4.3.4 table)                                |
   //|  - alignment AGAINST / AGAINST_STRONG                            |
   //|  - break risk >= 0.7, clutter >= 3                               |
   //|  - first failure at this anchor within FailureCooldownBars       |
   //|  - indicator caution (Part 5 SHB_IndicatorResult, capped 5.8)    |
   //|  - account caution (Part 7 stub returns 0 / 1.0; bypass D82 is  |
 //|    applied by the caller, which passes 0/1.0 when bypassed)     |
   //+------------------------------------------------------------------+
   void ApplyCaution(SHB_Setup &s, const ENUM_HB_ALIGNMENT align,
                     const int failAdd, const int indAdd, const double indRisk,
                     const SHB_Caution &acct, const datetime now)
     {
      int    sumAdd   = 0;
      int    sumExtra = 0;
      double product  = 1.0;
      int    mask     = 0;
      string parts    = "";

      //--- location quality (always present, 4.3.4)
      int locAdd = HB_QualityAdd(s.locationQuality);
      int locEx  = HB_QualityExtraProofs(s.locationQuality);
      sumAdd += locAdd;
      sumExtra += locEx;
      product *= HB_QualityRiskMult(s.locationQuality);
      if(locAdd != 0 || locEx != 0)
        {
         mask |= HB_CAUTION_LOCATION;
         parts += " loc" + (locAdd >= 0 ? "+" : "") + IntegerToString(locAdd)
                  + "/" + IntegerToString(locEx);
        }

      //--- alignment (4.7.3 rows 1-2)
      int alAdd = 0, alEx = 0;
      double alRisk = 1.0;
      if(align == HB_ALIGN_AGAINST_STRONG)
        { alAdd = 15; alEx = 1; alRisk = 0.50; mask |= HB_CAUTION_ALIGN_STRONG; }
      else if(align == HB_ALIGN_AGAINST)
        { alAdd = 8; alRisk = 0.75; mask |= HB_CAUTION_ALIGN; }
      sumAdd += alAdd;
      sumExtra += alEx;
      product *= alRisk;
      if(alAdd != 0)
         parts += " align" + IntegerToString(alAdd) + "/" + IntegerToString(alEx);

      //--- break risk and clutter (4.7.3 rows 4-5)
      int brAdd = HB_BreakRiskCaution(s.breakRisk);
      if(brAdd != 0)
        {
         sumAdd += brAdd;
         mask |= HB_CAUTION_BREAKRISK;
         parts += " brk+" + IntegerToString(brAdd);
        }
      int clAdd = HB_ClutterCaution(s.clutter);
      if(clAdd != 0)
        {
         sumAdd += clAdd;
         mask |= HB_CAUTION_CLUTTER;
         parts += " clut+" + IntegerToString(clAdd);
        }

      //--- first failure at this anchor (4.7.3 row 6)
      if(failAdd != 0)
        {
         sumAdd += failAdd;
         mask |= HB_CAUTION_FAILURE;
         parts += " fail+" + IntegerToString(failAdd);
        }

      //--- indicator caution (Part 5: thresholdAdd / riskMult from the aggregator)
      sumAdd += indAdd;
      product *= indRisk;
      if(indAdd != 0 || indRisk != 1.0)
        {
         mask |= HB_CAUTION_INDICATOR;
         parts += " ind" + IntegerToString(indAdd) + "/" + DoubleToString(indRisk, 2);
        }

      //--- account caution (Part 7; stub = 0 / 1.0, bypassed = 0 / 1.0)
      sumAdd += acct.thresholdAdd;
      product *= acct.riskMult;
      if(acct.thresholdAdd != 0 || acct.riskMult != 1.0)
        {
         mask |= HB_CAUTION_ACCOUNT;
         parts += " acct" + IntegerToString(acct.thresholdAdd)
                  + "/" + DoubleToString(acct.riskMult, 2);
        }

      //--- combining rule (4.7.3)
      int    add = sumAdd;
      if(add < -3) add = -3;
      if(add > m_p.maxThresholdAdd) add = m_p.maxThresholdAdd;
      int    extra = sumExtra;
      if(extra > 2) extra = 2;
      double risk = product;
      if(risk < 0.25) risk = 0.25;

      s.cautionMask        = mask;
      s.thresholdAdd       = add;
      s.extraProofs        = extra;
      s.riskMult           = risk;
      s.confirmThresholdEff = m_p.confirmThreshold + add;
      s.lastUpdateTime     = now;
      //--- replace any previous caution segment (bounded reasons string)
      int pos = StringFind(s.reasons, " caution[");
      if(pos >= 0)
        {
         int end = StringFind(s.reasons, "]", pos);
         if(end >= 0)
            s.reasons = StringSubstr(s.reasons, 0, pos)
                        + StringSubstr(s.reasons, end + 1);
        }
      if(parts != "")
         s.reasons += " caution[" + parts + " -> +" + IntegerToString(add)
                      + "/" + IntegerToString(extra) + "x" + DoubleToString(risk, 2) + "]";
     }
  };

#endif // HUBOT_REVERSAL_CAUTIONRULES_MQH
