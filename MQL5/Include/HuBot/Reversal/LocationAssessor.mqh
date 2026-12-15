//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Reversal/LocationAssessor.mqh                         |
//| HuBot - Part 4, sections 4.3.4 to 4.3.6 and 4.7.3: the location-  |
//| quality table (D51), its threshold/proof/risk values, and the     |
//| break-risk and clutter caution thresholds (D52). Free functions   |
//| so the scanner, the caution ledger and the facade all read the     |
//| same single source of truth.                                       |
//| Self-test: MAJOR -3/0/1.00, STRONG 0/0/1.00, NORMAL +5/+1/0.75,   |
//| SOFT +8/+1/0.50; WEAK never eligible; breakRisk >= 0.7 -> +5;     |
//| clutter >= 3 -> +5; no single factor alone exceeds +15.           |
//+------------------------------------------------------------------+
#ifndef HUBOT_REVERSAL_LOCATIONASSESSOR_MQH
#define HUBOT_REVERSAL_LOCATIONASSESSOR_MQH

#include <HuBot\Config.mqh>

//+------------------------------------------------------------------+
//| 4.3.4 location quality: confirm-threshold add                     |
//+------------------------------------------------------------------+
int HB_QualityAdd(const ENUM_HB_LOC_QUALITY q)
  {
   if(q == HB_LQ_MAJOR) return(-3);
   if(q == HB_LQ_STRONG) return(0);
   if(q == HB_LQ_NORMAL) return(+5);
   if(q == HB_LQ_SOFT)   return(+8);
   return(0);
  }

//+------------------------------------------------------------------+
//| 4.3.4 extra proofs beyond the G3 base requirement                 |
//+------------------------------------------------------------------+
int HB_QualityExtraProofs(const ENUM_HB_LOC_QUALITY q)
  {
   if(q == HB_LQ_NORMAL || q == HB_LQ_SOFT) return(1);
   return(0);
  }

//+------------------------------------------------------------------+
//| 4.3.4 risk multiplier                                             |
//+------------------------------------------------------------------+
double HB_QualityRiskMult(const ENUM_HB_LOC_QUALITY q)
  {
   if(q == HB_LQ_MAJOR || q == HB_LQ_STRONG) return(1.00);
   if(q == HB_LQ_NORMAL) return(0.75);
   if(q == HB_LQ_SOFT)   return(0.50);
   return(1.00);
  }

//+------------------------------------------------------------------+
//| 4.3.4: WEAK zones (and anything unassessed) are not eligible     |
//+------------------------------------------------------------------+
bool HB_QualityEligible(const ENUM_HB_LOC_QUALITY q)
  {
   return(q != HB_LQ_NONE);
  }

//+------------------------------------------------------------------+
//| 4.7.3: break risk >= 0.7 adds +5 to the confirm threshold        |
//+------------------------------------------------------------------+
int HB_BreakRiskCaution(const double breakRisk)
  {
   return(breakRisk >= 0.7 ? 5 : 0);
  }

//+------------------------------------------------------------------+
//| 4.7.3: clutter >= 3 adds +5 to the confirm threshold             |
//+------------------------------------------------------------------+
int HB_ClutterCaution(const int clutter)
  {
   return(clutter >= 3 ? 5 : 0);
  }

//+------------------------------------------------------------------+
//| 4.3.5: C1 is discounted by break risk                            |
//+------------------------------------------------------------------+
double HB_C1BreakDiscount(const double breakRisk)
  {
   return(1.0 - 0.5 * breakRisk);
  }

#endif // HUBOT_REVERSAL_LOCATIONASSESSOR_MQH
