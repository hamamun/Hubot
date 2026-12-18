//+------------------------------------------------------------------+
//| MQL5/Experts/HuBot/HuBot.mq5                                                |
//| Main Expert Advisor. Exactly two inputs (section L).              |
//| Event flow per section J; every detail lives in MQL5\Include\HuBot.|
//+------------------------------------------------------------------+
#property copyright "HuBot"
#property version   "1.020"   // Market format needs major >= 1: EA 1.020 = specification v0.20
#property description "HuBot - structure-based forex trading assistant"

#include <HuBot\Controller.mqh>

//+------------------------------------------------------------------+
//| The two inputs of section L (no others are permitted - A.8)       |
//+------------------------------------------------------------------+
input bool InpAllowTrading = false;           // Allow trading: false = signal-only (paper broker, no order is ever sent); true = real orders are sent (demo or real account)
input bool InpDisableRiskManagement = false;  // Do not allow risk management to block: true = bypass ALL risk blocks (locks, halt flag, caution ladder / 3-loss probation) and keep placing orders per the forecast

CHB_Controller g_controller;

//+------------------------------------------------------------------+
//| Initialization (J): full flow inside Controller::Init             |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(!g_controller.Init(InpAllowTrading, InpDisableRiskManagement))
      return(INIT_FAILED);
   if(!EventSetTimer(1))
     {
      Print("[HuBot][ERROR] Cannot start the 1-second timer");
      return(INIT_FAILED);
     }
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| Deinitialization                                                  |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   g_controller.OnDeinit(reason);
  }

//+------------------------------------------------------------------+
//| Tick: cheap safety + new-bar detection only (J)                   |
//+------------------------------------------------------------------+
void OnTick()
  {
   g_controller.OnTick();
  }

//+------------------------------------------------------------------+
//| Timer (1 s): heartbeat, history wait, periodic state save         |
//+------------------------------------------------------------------+
void OnTimer()
  {
   g_controller.OnTimer();
  }

//+------------------------------------------------------------------+
//| OnTester: criterion formula arrives with Part 10 (J); E.1        |
//| requires the forward from the start                                |
//+------------------------------------------------------------------+
double OnTester()
  {
   return(g_controller.OnTester());
  }

//+------------------------------------------------------------------+
//| Trade transaction feedback (Part 7 wires the handling)            |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   g_controller.OnTradeTransaction(trans, request, result);
  }
//+------------------------------------------------------------------+
