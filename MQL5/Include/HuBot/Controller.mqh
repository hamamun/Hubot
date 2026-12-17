//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Controller.mqh                                           |
//| HuBot - lifecycle, event flow and the decision cycle orchestration.|
//| Sources: J (event flow), O.9 (Part 1 deliverable), A.1, E.2.      |
//| Part 1 implements: init flow, new-bar detection, data step (1),   |
//| confirmation refresh, state save/restore, lock + heartbeat.       |
//| Steps 2-9 of the decision cycle arrive with Parts 2..7.           |
//+------------------------------------------------------------------+
#ifndef HUBOT_CONTROLLER_MQH
#define HUBOT_CONTROLLER_MQH

#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\DataManager.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\CandleReader.mqh>
#include <HuBot\StateStore.mqh>
#include <HuBot\Confirmations\ConfAggregator.mqh>
#include <HuBot\ReversalStateMachine.mqh>
#include <HuBot\AnalogStats.mqh>
#include <HuBot\ForecastEngine.mqh>
#include <HuBot\Forecast\PlanAudit.mqh>
#include <HuBot\OrderExecutor.mqh>
#include <HuBot\VirtualBroker.mqh>
#include <HuBot\TrailManager.mqh>
#include <HuBot\Dashboard.mqh>

//+------------------------------------------------------------------+
//| CHB_Controller                                                    |
//+------------------------------------------------------------------+
class CHB_Controller
  {
private:
   //--- the two inputs of section L, forwarded from HuBot.mq5
   bool               m_allowTrading;
   bool               m_disableRisk;

   //--- modules (value members; construction order = dependency order)
   CHB_Logger              m_log;
   CHB_InstrumentProfile   m_prof;
   CHB_ParamLibrary        m_lib;
   CHB_DataManager         m_data;
   CHB_Calibrator          m_cal;
   CHB_ConfAggregator      m_conf;
   CHB_StructureEngine     m_struct;
   CHB_CandleReader        m_candles;
   CHB_StateStore          m_state;
   CHB_AnalogStats         m_analogs;      // Part 6 (6.2)
   CHB_ForecastEngine      m_forecast;     // Part 6 (6.1)
   CHB_PlanAudit           m_planAudit;    // Part 6 (6.13)
   CHB_TradeLedger         m_ledger;    // Part 7 (7.3.3)
   CHB_RiskManager         m_risk;      // Part 7 (7.3/7.9)
   CHB_ReversalSM          m_reversal;  // Part 4 4.12
   CHB_OrderExecutor       m_exec;      // Part 7 (7.2): the only CTrade user
   CHB_VirtualBroker       m_virt;      // Part 7 (7.1.3): paper broker
   CHB_IBroker            *m_broker;    // active broker (exec or virt)
   CHB_TrailManager        m_trail;      // Part 8 (8.4): computes stop floors only
   CHB_TradeManager        m_tm;        // Part 7 + Part 8 trade management
   CHB_Dashboard           m_dashboard; // Part 9 (K2): read-only display
   bool                    m_dashboardReady;
   SHB_Forecast            m_lastDashboardForecast;
   bool                    m_hasDashboardForecast;
   bool                    m_warmed;   // D30 warm-up finished

   //--- run state
   long               m_magic;
   bool               m_historyReady;
   bool               m_foundState;
   bool               m_locked;
   bool               m_describedOnce;
   string             m_lockName;
   datetime           m_lastHeartbeat;
   datetime           m_lastStateSave;
   datetime           m_lastHistoryLog;
   datetime           m_lastCalibAttempt;

   //--- instance lock with heartbeat (J.2) ---------------------------
   //|  lock name sanitized: symbols may contain '.', '#', '-' which are
   //|  unsafe in global-variable names
   bool AcquireLock()
     {
      m_lockName = HB_SanitizeName("HB_LOCK_" + m_prof.Symbol() + "_" + IntegerToString(m_magic));
      if(GlobalVariableCheck(m_lockName))
        {
         double last = GlobalVariableGet(m_lockName);
         double age  = (double)(TimeCurrent() - (datetime)last);
         if(age <= HB_HEARTBEAT_SECS)
           {
            m_log.Error("Another HuBot instance is already running on " + m_prof.Symbol()
                        + " (heartbeat " + IntegerToString((int)age) + "s old) - refusing to start");
            return(false);
           }
         m_log.Warn("Stale instance lock (" + IntegerToString((int)age)
                    + "s) - taking over");
        }
      GlobalVariableSet(m_lockName, (double)TimeCurrent());
      m_locked = true;
      m_lastHeartbeat = TimeCurrent();
      return(true);
     }

   void Heartbeat()
     {
      if(!m_locked)
         return;
      if(TimeCurrent() - m_lastHeartbeat >= HB_HEARTBEAT_EVERY)
        {
         GlobalVariableSet(m_lockName, (double)TimeCurrent());
         m_lastHeartbeat = TimeCurrent();
        }
     }

   void ReleaseLock()
     {
      if(m_locked)
        {
         GlobalVariableDel(m_lockName);
         m_locked = false;
        }
     }

   void SaveState()
     {
      m_state.Save(&m_cal, &m_struct, &m_reversal, &m_analogs,
                   &m_tm, &m_risk, &m_ledger, &m_virt);
      m_analogs.SaveFile();                    // 6.2.2: analogs_<symbol>.dat
      m_lastStateSave = TimeCurrent();
     }

   //--- history gate (J.1), throttled --------------------------------
   void CheckHistoryWait()
     {
      if(m_historyReady)
         return;
      if(TimeCurrent() - m_lastHistoryLog < HB_HISTORY_RECHECK_SECS)
         return;
      m_lastHistoryLog = TimeCurrent();
      if(m_data.HistoryCheck())
        {
         m_historyReady = true;
         m_data.LogHistoryState();
         m_log.Info("HISTORY ready - starting calibration");
         if(!m_cal.CalibrateAll(!m_foundState, m_foundState ? "restart-restore" : "start"))
           {
            m_historyReady = false;
            m_log.Warn("Calibration failed - waiting for more history");
            return;
           }
         m_data.PrimeBars();
         if(!m_warmed)
           {
            m_struct.WarmUp();
            m_candles.WarmUp();
            m_reversal.WarmUp();       // D48 replay (restored slots are skipped)
            m_reversal.SetLiveStart(TimeCurrent());
            m_warmed = true;
           }
         SaveState();
         m_log.Info("Calibration complete - decision cycle active");
        }
      else
         m_data.LogHistoryState();   // logs the WAIT lines (acceptance test 9)
     }

   //--- daily recalibration: first M30 close after the server-day
   //|  rollover (G.2 schedule). Runs before any trade management in the
   //|  cycle, so an open trade is never managed mid-recalibration.
   bool DailyCalibDue()
     {
      datetime closed30 = iTime(m_prof.Symbol(), PERIOD_M30, 1);
      if(closed30 <= 0)
         return(false);
      datetime last = m_cal.LastCalibration();
      if(last <= 0)
         return(true);
      MqlDateTime a, b;
      TimeToStruct(closed30, a);
      TimeToStruct(last, b);
      return(a.year != b.year || a.mon != b.mon || a.day != b.day);
     }

   //+---------------------------------------------------------------+
   //| Decision cycle (J): steps 1-9. Part 1 implements step 1 (data) |
   //| + confirmation refresh + logging; later Parts fill steps 2-9.  |
   //+---------------------------------------------------------------+
   void DecisionCycle()
     {
      // The display snapshot is refreshed only by normal decision output;
      // clearing it cannot affect the forecast or any trading decision.
      m_hasDashboardForecast = false;
      ZeroMemory(m_lastDashboardForecast);
      datetime tClosed = iTime(m_prof.Symbol(), PERIOD_M5, 1);
      m_log.Info("New M5 bar closed " + TimeToString(tClosed, TIME_DATE | TIME_SECONDS));

      //--- M15 / M30 closes are checked on every M5 cycle (F.2)
      bool m30New = m_data.IsNewBar(2);
      if(m30New)
         m_log.Info("New M30 bar closed " + TimeToString(iTime(m_prof.Symbol(), PERIOD_M30, 1),
                                                        TIME_DATE | TIME_SECONDS));
      bool m15New = m_data.IsNewBar(1);
      if(m15New)
         m_log.Info("New M15 bar closed " + TimeToString(iTime(m_prof.Symbol(), PERIOD_M15, 1),
                                                        TIME_DATE | TIME_SECONDS));

      //--- daily recalibration is checked on the 1-second timer (J OnTimer row, G.2)

      //--- step 1: data - DataManager serves closed bars on demand;
      //|  refresh confirmations M30 -> M15 -> M5 (E.2)
      if(m30New) m_conf.Update(PERIOD_M30);
      if(m15New) m_conf.Update(PERIOD_M15);
      m_conf.Update(PERIOD_M5);

      //--- raw confirmation values: INFO on the first cycle, DEBUG after
      if(!m_describedOnce)
        {
         m_log.Info("VALUES " + m_conf.Describe());
         m_describedOnce = true;
        }
      else
         m_log.Debug("VALUES " + m_conf.Describe());

      //--- step 2: market structure engine (Part 2) - call order M30, M15, M5 (F.2)
      if(m30New) m_struct.OnNewBar(PERIOD_M30);
      if(m15New) m_struct.OnNewBar(PERIOD_M15);
      m_struct.OnNewBar(PERIOD_M5);
      //--- verification output (2.12): zones CSV on M30 close, events as they fire
      if(m30New) m_struct.WriteZonesCsv();
      m_struct.AppendNewEventsCsv();

      //--- step 3  : candle reading (Part 3) - after structure, order M30, M15, M5 (3.1)
      if(m30New) m_candles.OnNewBar(PERIOD_M30);
      if(m15New) m_candles.OnNewBar(PERIOD_M15);
      m_candles.OnNewBar(PERIOD_M5);
      //--- step 4  : reversal engine (Part 4): anchors, candidates, gates
      m_reversal.OnNewBar(PERIOD_M5);
      //--- step 5  : confirmation aggregation + score -> Part 5
      //--- step 6  : Part 6 - analog windows advance (6.1)
      m_analogs.OnNewBar(PERIOD_M5);
      //--- Part 7 (7.8): advance the broker on the closed bar first (the
      //|  paper broker fills and exits here; the real broker is a no-op),
      //|  then risk bookkeeping, trade management and the one-trade-at-
      //|  a-time entry flow (never intrabar, closed bars only)
      if(m_broker != NULL)
         m_broker.OnNewBar();
      m_risk.OnBar();
      m_tm.OnNewBar();
      SubmitIfNoTrade();
      //--- step 9  : decision log / CSV (Part 4, section 4.15)
      DrainDecisions();
      if(m_dashboardReady)
         m_dashboard.Refresh(m_lastDashboardForecast, m_hasDashboardForecast, true);
     }

   //+---------------------------------------------------------------+
   //| Part 7 (7.8 step 4): with no live trade, take the best         |
   //|  CONFIRMED setup, ask Part 6 to Build it, run the 7.2.1        |
   //|  pre-flight and submit through the active broker. A coded      |
   //|  rejection keeps the setup CONFIRMED and is asked again next   |
   //|  bar (6.1).                                                    |
   //+---------------------------------------------------------------+
   void SubmitIfNoTrade()
     {
      //--- one trade at a time (7.1): nothing new while anything lives
      SHB_TradeState live[];
      if(m_broker != NULL && m_broker.Trades(live) > 0)
         return;
      SHB_Setup s;
      if(!m_reversal.GetBestConfirmed(s))
         return;                              // nothing confirmed: no plan
      SHB_Forecast f;
      ENUM_HB_FORECAST_REASON why = HB_FR_OK;
      if(!m_forecast.Build(s, f, why))
        {
         //--- post-TP rejections still carry valid geometry (6.13)
         if(f.tp > 0.0)
            m_planAudit.RecordPlan(s, f, why);
         m_log.Info("FORECAST REJECTED setup=" + IntegerToString(s.id)
                    + " reason=" + HB_ForecastReasonName(why));
         if(m_dashboardReady)
            m_dashboard.SetForecastEvent(TimeCurrent(),
                                         (s.direction > 0 ? "BUY" : "SELL")
                                         + " skipped: " + HB_ForecastReasonName(why));
         return;
        }
      m_lastDashboardForecast = f;
      m_hasDashboardForecast = true;
      if(m_dashboardReady)
         m_dashboard.SetForecastEvent(TimeCurrent(),
                                      (f.direction > 0 ? "BUY" : "SELL")
                                      + " forecast ready");
      m_planAudit.RecordPlan(s, f, HB_FR_OK);
      m_log.Info("FORECAST " + m_forecast.Explain(f));
      //--- 7.2.1 pre-flight: any lock or policy check refuses the order
      string reason = "";
      if(!m_risk.CheckNewOrder(f, reason))
        {
         m_log.Warn("ORDER REJECTED setup=" + IntegerToString(s.id)
                    + " check=" + reason);
         DealEvent("REJECTED", 0, 0.0, reason);
         if(m_dashboardReady)
           {
            const string side = (f.direction > 0 ? "BUY" : "SELL");
            m_dashboard.SetForecastEvent(TimeCurrent(), side + " skipped: " + reason);
            m_dashboard.SetTradingEvent(TimeCurrent(), side + " skipped: " + reason);
           }
         return;
        }
      //--- submit through the active broker (7.2); market orders carry
      //|  price 0, limit orders the plan's entry price
      const string comment = "HB:" + IntegerToString(s.id);
      const bool isBuy = (f.direction == 1);
      const double px = (f.entryType == HB_ENTRY_MARKET) ? 0.0 : f.entry;
      bool ok = false;
      if(isBuy)
         ok = m_broker.Buy(comment, f.lots, px, f.sl, f.tp, 0.0);
      else
         ok = m_broker.Sell(comment, f.lots, px, f.sl, f.tp, 0.0);
      if(!ok)
        {
         m_log.Error("ORDER FAILED setup=" + IntegerToString(s.id));
         DealEvent("REJECTED", 0, 0.0, "send failed");
         if(m_dashboardReady)
           {
            const string side = (f.direction > 0 ? "BUY" : "SELL");
            m_dashboard.SetForecastEvent(TimeCurrent(), side + " send failed");
            m_dashboard.SetTradingEvent(TimeCurrent(), side + " send failed");
           }
         return;
        }
      //--- hand the plan to the manager and mark the setup ACTIVE
      m_tm.Register(f, f.lots);
      ulong ticket = 0;
      SHB_TradeState now[];
      const int nn = m_broker.Trades(now);
      for(int i = 0; i < nn; i++)
         if(now[i].setupId == s.id)
            ticket = now[i].ticket;
      m_reversal.MarkActive(s.id, ticket);
      DealEvent("SENT", ticket, 0.0,
                (f.entryType == HB_ENTRY_MARKET ? "MARKET" : "LIMIT")
                + " lots=" + DoubleToString(f.lots, 2));
      if(m_dashboardReady)
        {
         const string side = (f.direction > 0 ? "BUY" : "SELL");
         const string orderType = (f.entryType == HB_ENTRY_MARKET ? "market" : "limit");
         const string price = DoubleToString(f.entry,
                                             (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
         m_dashboard.SetForecastEvent(TimeCurrent(), side + " " + orderType + " submitted");
         m_dashboard.SetTradingEvent(TimeCurrent(), side + " " + orderType + " sent @ " + price);
        }
      m_log.Info("ORDER SENT setup=" + IntegerToString(s.id)
                 + " ticket=" + IntegerToString((long)ticket)
                 + " " + (f.entryType == HB_ENTRY_MARKET ? "MARKET" : "LIMIT")
                 + " dir=" + (isBuy ? "BUY" : "SELL")
                 + " lots=" + DoubleToString(f.lots, 2)
                 + " entry=" + DoubleToString(f.entry, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS))
                 + " sl=" + DoubleToString(f.sl, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS))
                 + " tp=" + DoubleToString(f.tp, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS)));
     }

   //+---------------------------------------------------------------+
   //| 7.6.2: deals_<symbol>.csv - execution events and deal money    |
   //+---------------------------------------------------------------+
   void DealEvent(const string ev, const ulong ticket, const double money, const string detail)
     {
      const string name = "deals_" + m_prof.Symbol() + ".csv";
      const bool exists = FileIsExist(name, FILE_COMMON);
      int h = FileOpen(name, FILE_CSV | FILE_WRITE | FILE_ANSI | FILE_COMMON, ',');
      if(h == INVALID_HANDLE)
         return;
      if(!exists)
         FileWrite(h, "time", "event", "ticket", "money", "detail");
      FileWrite(h, (long)TimeCurrent(), ev, (long)ticket, money, detail);
      FileClose(h);
     }

   //+---------------------------------------------------------------+
   //| step 9 (4.15): drain state-change rows into decisions CSV      |
   //+---------------------------------------------------------------+
   void DrainDecisions()
     {
      SHB_Setup rows[HB_DEC_SLOTS];
      string    evs[HB_DEC_SLOTS];
      int n = m_reversal.DrainDecisions(rows, evs, HB_DEC_SLOTS);
      for(int i = 0; i < n; i++)
        {
         datetime when = rows[i].lastUpdateTime;
         string session = m_prof.SessionName(m_prof.GetSession(when));
         string spread = IntegerToString((int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD));
         m_log.SetupDecisionRow(rows[i], evs[i], session, spread);
        }
     }

public:
   CHB_Controller()
     {
      m_allowTrading  = false;
      m_disableRisk   = false;
      m_magic         = HB_MAGIC_BASE;
      m_historyReady  = false;
      m_foundState    = false;
      m_locked        = false;
      m_describedOnce = false;
      m_lastHeartbeat = 0;
      m_lastStateSave = 0;
      m_lastHistoryLog = 0;
      m_lastCalibAttempt = 0;
      m_dashboardReady = false;
      ZeroMemory(m_lastDashboardForecast);
      m_hasDashboardForecast = false;
      m_warmed           = false;
      m_broker           = NULL;
     }

   //+---------------------------------------------------------------+
   //| OnInit flow (J): inputs -> hedging -> profile -> library ->    |
   //| DataManager -> history -> calibrator -> confirmations -> lock  |
   //| -> restore -> timer (EventSetTimer in HuBot.mq5).              |
   //+---------------------------------------------------------------+
   bool Init(const bool allowTrading, const bool disableRisk)
     {
      m_allowTrading = allowTrading;
      m_disableRisk  = disableRisk;

      //--- 1. logger first so everything below can be logged
      if(!m_log.Init(_Symbol, HB_LOG_LEVEL))
         return(false);
      m_log.Info("INPUT InpAllowTrading=" + (m_allowTrading ? "true" : "false")
                 + " InpDisableRiskManagement=" + (m_disableRisk ? "true" : "false"));

      //--- 2. hedging only (F.5): netting is refused with the exact message
      if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
        {
         m_log.Error("HuBot requires a hedging account.");
         m_log.Close();
         return(false);
        }

      //--- account facts (acceptance test 4) + algo-trading state
      string mm;
      switch((int)AccountInfoInteger(ACCOUNT_MARGIN_MODE))   // cast: switch works on int
        {
         case ACCOUNT_MARGIN_MODE_RETAIL_NETTING: mm = "NETTING";     break;
         case ACCOUNT_MARGIN_MODE_RETAIL_HEDGING: mm = "HEDGING";     break;
         case ACCOUNT_MARGIN_MODE_EXCHANGE:        mm = "EXCHANGE";   break;
         default:                                 mm = "UNKNOWN";    break;
        }
      bool algoOn = TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)
                    && AccountInfoInteger(ACCOUNT_TRADE_ALLOWED);
      m_log.Info("ACCOUNT login=" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))
                 + " server=" + AccountInfoString(ACCOUNT_SERVER)
                 + " currency=" + AccountInfoString(ACCOUNT_CURRENCY)
                 + " leverage=1:" + IntegerToString(AccountInfoInteger(ACCOUNT_LEVERAGE))
                 + " marginMode=" + mm
                 + " algoTrading=" + (algoOn ? "on" : "off"));
      if(!algoOn)
         m_log.Warn("Algorithmic trading is off - HuBot will read data and log decisions only "
                    "(enable Algo Trading to allow orders; SYSTEM checks complete in Part 7)");
      m_log.Info("MODE " + (m_allowTrading
                            ? "TRADING ENABLED (InpAllowTrading=true)"
                            : "PAPER - no orders will be sent (InpAllowTrading=false)"));
      if(m_disableRisk)
         m_log.Warn("RISK MANAGEMENT DISABLED (InpDisableRiskManagement=true) - temporary "
                    "testing bypass only (J baseline)");

      //--- magic = HB_MAGIC_BASE + hash(symbol) % 10000 (E.1)
      long hash = 0;
      for(int i = 0; i < StringLen(_Symbol); i++)
         hash = (hash * 131 + StringGetCharacter(_Symbol, i)) % 10000;
      m_magic = HB_MAGIC_BASE + hash;
      m_log.Info("MAGIC " + IntegerToString(m_magic) + " (base " + IntegerToString(HB_MAGIC_BASE)
                 + " + hash of " + _Symbol + ")");

      //--- 3. instrument profile (I.1 / I.2)
      if(!m_prof.Init(_Symbol, &m_log))
        {
         m_log.Error("Instrument profile failed for " + _Symbol);
         m_log.Close();
         return(false);
        }

      //--- 4. parameter library (G.1): log the chosen set per timeframe
      m_lib.Init(&m_log);
      m_lib.LogSet(m_prof.Class());

      //--- 5. DataManager + built-in handles (M5/M15/M30 only, D2)
      if(!m_data.Init(_Symbol, &m_log, &m_lib, m_prof.Class()))
        {
         m_log.Error("DataManager initialization failed");
         m_log.Close();
         return(false);
        }

      //--- 6. history sync (J.1)
      m_historyReady = m_data.HistoryCheck();
      m_data.LogHistoryState();
      m_lastHistoryLog = TimeCurrent();

      //--- 7. calibrator: init, then RUN it (J OnInit order: ... verify history,
      //|  run the Calibrator, init confirmations, lock, restore, timer)
      if(!m_cal.Init(&m_data, &m_lib, &m_prof, &m_log, m_prof.Class(), _Symbol))
        {
         m_log.Error("Calibrator initialization failed");
         m_data.Deinit();
         m_log.Close();
         return(false);
        }
      if(m_historyReady)
        {
         if(!m_cal.CalibrateAll(true, "start"))
           {
            m_historyReady = false;
            m_log.Warn("Initial calibration incomplete - waiting for history (will retry)");
           }
         else
            m_data.PrimeBars();
        }
      else
         m_log.Warn("Waiting for at least " + IntegerToString(HB_MIN_HISTORY_BARS)
                    + " synchronized bars on M5, M15 and M30 - HuBot will wait and log, not crash");

      //--- 7.5 market structure engine (Part 2): always init, warm-up (D30)
      //|  only when history is ready - replay and live share this code
      if(!m_struct.Init(&m_data, &m_prof, &m_lib, &m_cal, &m_log))
        {
         m_log.Error("Structure engine initialization failed");
         m_cal.Deinit();
         m_data.Deinit();
         m_log.Close();
         return(false);
        }
      //--- 7b. candle reader (Part 3): init after the engine, warm-up
      //|  with it once history is ready (D30)
      if(!m_candles.Init(&m_data, &m_prof, &m_lib, &m_cal, &m_struct, &m_log))
        {
         m_log.Error("Candle reader initialization failed");
         m_cal.Deinit();
         m_data.Deinit();
         m_log.Close();
         return(false);
        }
      m_warmed = false;
      if(m_historyReady)
        {
         m_struct.WarmUp();
         m_candles.WarmUp();
         m_warmed = true;
        }

      //--- 8. init the 7 confirmations
      if(!m_conf.Init(&m_data, &m_prof, &m_lib, &m_cal, &m_log, &m_struct, &m_candles))
        {
         m_log.Error("Confirmation aggregator initialization failed");
         m_cal.Deinit();
         m_data.Deinit();
         m_log.Close();
         return(false);
        }

      //--- 8b. Part 7 (7.9): ledger + risk manager (locks, halt, ladder)
      m_ledger.Init(&m_prof, &m_lib, &m_log);
      m_ledger.SetPaperMode(!m_allowTrading);
      if(!m_risk.Init(&m_prof, &m_lib, &m_ledger, &m_log))
        {
         m_log.Error("Risk manager initialization failed");
         m_conf.Deinit();
         m_cal.Deinit();
         m_data.Deinit();
         m_log.Close();
         return(false);
        }
      m_risk.SetPaper(!m_allowTrading);
      m_risk.SetDisableRisk(m_disableRisk);
      //--- 8c. Part 6: analog statistics (loads analogs_<symbol>.dat so
      //|  the D48 replay below de-duplicates against a restart)
      if(!m_analogs.Init(&m_data, &m_prof, &m_lib, &m_cal, &m_log))
        {
         m_log.Error("AnalogStats initialization failed");
         m_conf.Deinit();
         m_cal.Deinit();
         m_data.Deinit();
         m_log.Close();
         return(false);
        }
      //--- Part 6 (6.1/6.13): forecast facade + calibration audit
      if(!m_forecast.Init(&m_data, &m_prof, &m_lib, &m_cal, &m_struct,
                          &m_candles, &m_analogs, &m_log))
        {
         m_log.Error("ForecastEngine initialization failed");
         m_conf.Deinit();
         m_cal.Deinit();
         m_data.Deinit();
         m_log.Close();
         return(false);
        }
      if(!m_planAudit.Init(&m_prof, &m_lib, &m_log))
        {
         m_log.Error("PlanAudit initialization failed");
         m_conf.Deinit();
         m_cal.Deinit();
         m_data.Deinit();
         m_log.Close();
         return(false);
        }
      if(!m_reversal.Init(&m_data, &m_prof, &m_lib, &m_cal, &m_struct, &m_candles,
                          &m_conf, &m_risk, &m_analogs, &m_log))
        {
         m_log.Error("Reversal engine initialization failed");
         m_conf.Deinit();
         m_cal.Deinit();
         m_data.Deinit();
         m_log.Close();
         return(false);
        }
      if(m_historyReady)
        {
         m_reversal.WarmUp();          // D48 replay before the state restore
         m_reversal.SetLiveStart(TimeCurrent());
        }

      //--- 8d. Part 7 (7.1/7.9): brokers and the trade manager
      m_exec.Init(&m_data, &m_prof, &m_cal, &m_lib, &m_log, &m_risk);
      m_virt.Init(&m_prof, &m_lib, &m_log);
      m_virt.SetLedger(&m_ledger);
      //--- the active broker follows the input (7.1: paper is the default)
      if(m_allowTrading)
         m_broker = &m_exec;               // implicit upcast to CHB_IBroker*
      else
         m_broker = &m_virt;
      m_trail.Init(&m_data, &m_prof, &m_struct, &m_cal, &m_lib, &m_log);
      m_tm.Init(&m_prof, &m_cal, &m_lib, &m_log, m_broker, &m_trail);
      m_tm.SetRSM(&m_reversal);
      m_tm.SetStructure(&m_struct);
      m_tm.SetLedger(&m_ledger);
      m_risk.SetBroker(m_broker);
      if(!m_allowTrading)
         m_log.Info("PAPER TRADING (no orders are sent)");

      //--- 9. instance lock with heartbeat (J.2)
      if(!AcquireLock())
        {
         m_conf.Deinit();
         m_cal.Deinit();
         m_data.Deinit();
         m_log.Close();
         return(false);
        }

      //--- 10. restore state (M); tester skips inside StateStore
      m_state.Init(_Symbol, m_magic, &m_log);
      bool found = false;
      m_state.Load(&m_cal, found, &m_struct, &m_reversal, &m_analogs,
                  &m_tm, &m_risk, &m_ledger, &m_virt);
      m_foundState = found;
      //--- 7.7 / 7.12 test 23: live orders are adopted, never re-sent
      if(m_broker != NULL)
        {
         SHB_TradeState live[];
         const int nl = m_broker.Trades(live);
         int np = 0, nd = 0;
         for(int i = 0; i < nl; i++)
           {
            if(live[i].setupId < 0)
               continue;
            if(live[i].kind == HB_TK_PENDING) nd++; else np++;
           }
         if(np + nd > 0)
            m_log.Warn("RESTART: adopting " + IntegerToString(np)
                       + " positions / " + IntegerToString(nd) + " pendings"
                       + " (no time stop or invalidation; BE and trailing from entry)");
        }
      if(m_historyReady)
         SaveState();   // keep the on-disk snapshot fresh so re-attach restores (test 12)

      //--- Part 9: display-only module; a drawing failure never gates trading.
      m_dashboardReady = m_dashboard.Init(&m_prof, &m_lib, &m_cal, &m_struct,
                                          &m_conf, &m_log, &m_tm,
                                          &m_risk, m_broker, &m_ledger,
                                          m_allowTrading, m_disableRisk);
      if(m_dashboardReady)
         m_dashboard.Refresh(m_lastDashboardForecast, m_hasDashboardForecast, true);
      else
         m_log.Warn("Dashboard initialization failed; trading logic is unchanged");

      //--- done (the 1-second timer is set by HuBot.mq5 OnInit)
      m_log.Info("INIT complete - decision cycle starts on the next M5 close "
                 "(locked=" + (m_locked ? "yes" : "no")
                 + ", history=" + (m_historyReady ? "ready" : "waiting")
                 + ", state=" + (m_foundState ? "restored" : "fresh") + ")");
      return(true);
     }

   //--- OnTick: cheap safety + new-bar detection only (J) ------------
   void OnTick()
     {
      if(!m_historyReady)
        {
         CheckHistoryWait();
         return;
        }
      //--- Part 7 (7.8): the cheap safety path runs on EVERY tick
      //|  (equity locks, emergency, halt-file poll - throttled inside)
      m_risk.OnTick();
      //--- one decision cycle per CLOSED M5 bar (F.2) - never intrabar
      if(m_data.IsNewBar(0))
         DecisionCycle();
     }

   //--- OnTimer (1 s): heartbeat, history recheck, periodic save ------
   void OnTimer()
     {
      Heartbeat();
      if(!m_historyReady)
         CheckHistoryWait();
      if(m_historyReady && TimeCurrent() - m_lastStateSave >= HB_STATE_SAVE_MIN * 60)
        {
         SaveState();
         m_log.Debug("Periodic state save");
        }
      //--- scheduled recalibration check (J OnTimer row; G.2 schedule: at start,
      //|  then the first M30 bar after the daily rollover; runs before any trade
      //|  management of the cycle, so an open trade is never managed mid-recalibration)
      if(m_historyReady && DailyCalibDue()
         && TimeCurrent() - m_lastCalibAttempt >= HB_CALIB_RETRY_SECS)
        {
         m_lastCalibAttempt = TimeCurrent();
         m_log.Info("Daily recalibration due");
         if(m_cal.CalibrateAll(false, "daily-schedule"))
           {
            m_struct.LogScorecard();   // daily Location Scorecard (D54 / test 22)
            CHB_ShadowAudit *shd = m_reversal.Shadow();
            shd.Report("daily");                  // 4.7.5 shadow audit
            m_planAudit.Report("daily");          // Part 6 (6.13) calibration
            SaveState();
           }
         else
            m_log.Warn("Daily recalibration incomplete - retrying in "
                       + IntegerToString(HB_CALIB_RETRY_SECS) + "s");
        }
      //--- Part 7 adds here: daily-loss check, emergency drawdown,
      //|  position expiry, spread-spike guard
      if(m_dashboardReady)
         m_dashboard.Refresh(m_lastDashboardForecast, m_hasDashboardForecast, false);
     }

   //--- OnTester: the criterion formula is built in Part 10 (J row);
   //|  E.1 requires the forward to exist from the start
   double OnTester()
     {
      m_struct.LogScorecard();   // end-of-run scorecard (test 22)
      m_candles.PrintDistribution();   // story/follow distribution (3.11)
      FunnelReport();            // Part 4 (4.15) end-of-run funnel
      CHB_ShadowAudit *shd = m_reversal.Shadow();
      shd.Report("tester");
      m_planAudit.Report("tester");               // Part 6 (6.13) calibration
      return(0.0);
     }

   //+---------------------------------------------------------------+
   //| 4.15 funnel report: states, conversions, tiers, waits, cautions |
   //+---------------------------------------------------------------+
   void FunnelReport()
     {
      int created, w2c, c2f, confExp, inv, exp, closed;
      int tierN[4]; double tierSum[4]; int waitHit[5]; int cautHit[8];
      m_reversal.FunnelCounts(created, w2c, c2f, confExp, inv, exp, closed,
                              tierN, tierSum, waitHit, cautHit);
      SHB_Setup all[HB_DEC_SLOTS];
      int n = m_reversal.GetSetups(all, HB_DEC_SLOTS, false);
      int st[7] = {0, 0, 0, 0, 0, 0, 0};
      for(int i = 0; i < n; i++)
         st[(int)all[i].state]++;
      m_log.Info("FUNNEL states: WATCHING=" + IntegerToString(st[0])
                 + " CANDIDATE=" + IntegerToString(st[1])
                 + " CONFIRMED=" + IntegerToString(st[2])
                 + " ACTIVE=" + IntegerToString(st[3])
                 + " INVALIDATED=" + IntegerToString(st[4])
                 + " EXPIRED=" + IntegerToString(st[5])
                 + " CLOSED=" + IntegerToString(st[6]));
      m_log.Info("FUNNEL transitions: W->C=" + IntegerToString(w2c)
                 + " C->CONF=" + IntegerToString(c2f)
                 + " conf-expired=" + IntegerToString(confExp)
                 + " invalidated=" + IntegerToString(inv)
                 + " expired=" + IntegerToString(exp)
                 + " closed=" + IntegerToString(closed));
      string tNames[4] = {"none", "B", "A", "A+"};
      for(int t = 0; t < 4; t++)
         if(tierN[t] > 0)
            m_log.Info("FUNNEL tier " + tNames[t] + " n=" + IntegerToString(tierN[t])
                       + " avgConf=" + DoubleToString(tierSum[t] / tierN[t], 1));
      string wNames[5] = {"SPIKE", "NEWS", "CONFLICT", "REPEAT_FAIL", "INDICATOR"};
      for(int b = 0; b < 5; b++)
         if(waitHit[b] > 0)
            m_log.Info("FUNNEL wait " + wNames[b] + "=" + IntegerToString(waitHit[b]));
      string cNames[8] = {"ALIGN_STRONG", "ALIGN", "LOCATION", "BREAKRISK",
                          "CLUTTER", "FAILURE", "INDICATOR", "ACCOUNT"};
      for(int b = 0; b < 8; b++)
         if(cautHit[b] > 0)
            m_log.Info("FUNNEL caution " + cNames[b] + "=" + IntegerToString(cautHit[b]));
     }

   //--- OnTradeTransaction: order/deal feedback (Part 7 wires it) -----
   void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request,
                           const MqlTradeResult &result)
     {
      //--- Part 7 (7.13): the executor logs fills and rejections and
      //|  stores HB_R_<positionId>; this side writes the deals CSV
      if(m_broker == NULL)
         return;
      bool dashboardEvent = false;
      if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
        {
         // OrderExecutor assigns exactly HB_MAGIC_BASE to real requests/deals;
         // Controller::m_magic is the per-symbol persistence/lock key.
         const long magic = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
         if(magic != HB_MAGIC_BASE)
            return;
         const long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
         const long dealType = HistoryDealGetInteger(trans.deal, DEAL_TYPE);
         const string ev = (entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY)
                           ? "DEAL_OUT" : "DEAL_IN";
         DealEvent(ev, (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID),
                  HistoryDealGetDouble(trans.deal, DEAL_PROFIT),
                  HistoryDealGetString(trans.deal, DEAL_COMMENT));
         if(m_dashboardReady && (dealType == DEAL_TYPE_BUY || dealType == DEAL_TYPE_SELL))
           {
            int direction = (dealType == DEAL_TYPE_BUY ? 1 : -1);
            const bool closing = (entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY);
            if(closing)
               direction = -direction;
            const string side = (direction > 0 ? "BUY" : "SELL");
            const string action = (closing ? " closed @ " : " filled @ ");
            const double price = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
            const datetime when = (datetime)HistoryDealGetInteger(trans.deal, DEAL_TIME);
            m_dashboard.SetTradingEvent(when, side + action
                                        + DoubleToString(price, m_prof.Digits()));
            dashboardEvent = true;
           }
        }
      if(trans.type == TRADE_TRANSACTION_REQUEST &&
         result.retcode != TRADE_RETCODE_DONE &&
         result.retcode != TRADE_RETCODE_DONE_PARTIAL &&
         result.retcode != TRADE_RETCODE_PLACED &&
         result.retcode != TRADE_RETCODE_NO_CHANGES &&
         request.magic == (ulong)HB_MAGIC_BASE &&
         request.symbol == m_prof.Symbol())
        {
         DealEvent("REJECTED", request.order, 0.0,
                   "retcode=" + IntegerToString((int)result.retcode));
         if(m_dashboardReady)
           {
            const string side = (request.type == ORDER_TYPE_BUY
                                 || request.type == ORDER_TYPE_BUY_LIMIT
                                 || request.type == ORDER_TYPE_BUY_STOP
                                 || request.type == ORDER_TYPE_BUY_STOP_LIMIT)
                                ? "BUY" : "SELL";
            m_dashboard.SetTradingEvent(TimeCurrent(), side + " rejected (retcode "
                                        + IntegerToString((int)result.retcode) + ")");
            dashboardEvent = true;
           }
        }
      //--- the real broker records the same events on its side
      m_exec.OnTradeTransaction(trans, request, result);
      m_risk.OnTradeTransaction(trans, request, result);
      if(dashboardEvent && m_dashboardReady)
         m_dashboard.Refresh(m_lastDashboardForecast, m_hasDashboardForecast, true);
     }

   //--- OnDeinit: persist, release, close ----------------------------
   void OnDeinit(const int reason)
     {
      SaveState();
      m_dashboard.Shutdown();
      m_dashboardReady = false;
      m_planAudit.Report("end");  // Part 6 (6.13) final calibration snapshot
      m_struct.WriteZonesCsv();   // final zones snapshot (2.12)
      m_candles.WriteCandlesCsv(); // flush any queued candle rows (3.11)
      m_log.Info(m_tm.ProfileSummary()); // Part 8 (8.7): closed-trade profile summary
      m_conf.Deinit();
      m_data.Deinit();
      m_cal.Deinit();
      ReleaseLock();
      m_log.Info("DEINIT reason=" + IntegerToString(reason) + " - state saved, lock released");
      m_log.Close();
     }

   //--- accessors for the Parts that follow ---------------------------
   long                   Magic() const          { return(m_magic); }
   bool                   AllowTrading() const   { return(m_allowTrading); }
   bool                   RiskDisabled() const   { return(m_disableRisk); }
   CHB_Logger            *Log()                  { return(&m_log); }
   CHB_InstrumentProfile *Profile()              { return(&m_prof); }
   CHB_ParamLibrary      *Library()              { return(&m_lib); }
   CHB_DataManager       *Data()                 { return(&m_data); }
   CHB_Calibrator        *Cal()                  { return(&m_cal); }
   CHB_ConfAggregator    *Conf()                 { return(&m_conf); }
   CHB_StructureEngine   *Structure()             { return(&m_struct); }
   CHB_CandleReader      *Candles()               { return(&m_candles); }
  };

#endif // HUBOT_CONTROLLER_MQH
