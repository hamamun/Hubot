//+------------------------------------------------------------------+
//| RiskManager.mqh  -  Part 7 (7.3, 7.9)                             |
//| Account safety: hard locks, the halt file, the emergency close,   |
//| the caution ladder. It decides whether a new order is allowed -   |
//| it never modifies anything the machine already sent.              |
//+------------------------------------------------------------------+
#ifndef HUBOT_RISKMANAGER_MQH
#define HUBOT_RISKMANAGER_MQH

#include "Config.mqh"
#include "Logger.mqh"
#include "InstrumentProfile.mqh"
#include "ParamLibrary.mqh"
#include "TradeLedger.mqh"
#include "Broker.mqh"
#include "MarketClock.mqh"

class CHB_RiskManager
  {
private:
   CHB_InstrumentProfile *m_prof;
   CHB_ParamLibrary      *m_lib;
   SHB_Params           m_p;             // cached Get(class, M5)
   CHB_TradeLedger       *m_ledger;
   CHB_Logger            *m_log;
   CHB_IBroker           *m_broker;      // extra wiring (7.9 Init has no broker arg)
   CHB_MarketClock        m_clock;       // own instance: the clock is stateless
   bool                   m_disableRisk;
   bool                   m_paper;
   //--- halt file
   string                 m_haltName;
   bool                   m_haltActive;
   datetime               m_lastHaltCheck;
   //--- bookkeeping (7.7: saved and restored)
   datetime               m_lastDay;
   double                 m_dayStartEquity;
   double                 m_peakEquity;
   //--- ladder state (7.3.2)
   bool                   m_dayCutHit;    // -1.5% today (once per day)
   bool                   m_dd1Hit;       // -4% from peak (once)
   bool                   m_dd2Hit;       // -7% from peak (once)
   bool                   m_streakCut;    // 2-loss streak (once per streak)
   datetime               m_probationUntil;
   //--- emergency edge latch (7.3.1: fires on crossing, not every tick)
   bool                   m_emergencyLatched;
   //--- computed caution (refreshed on every bar)
   SHB_Caution            m_caut;
   //--- warning dedup (once per server day AND reason)
   datetime               m_lastWarnDay;
   string                 m_lastWarnMsg;

   //--- write/remove the halt flag (common files directory)
   void   HaltFileWrite()
     {
      const string name = (m_paper ? "paper_" : "") + "halt_"
                          + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + ".flag";
      int h = FileOpen(name, FILE_COMMON | FILE_WRITE | FILE_TXT);
      if(h != INVALID_HANDLE)
        {
         FileWrite(h, "HB halt", (long)TimeCurrent());
         FileClose(h);
         if(m_log != NULL)
            m_log.Error("halt flag written: " + name + " (remove it manually to re-enable)");
        }
     }
   bool   HaltFileExists() const
     {
      return(FileIsExist(m_haltName, FILE_COMMON));
     }
   //--- one warning per server day per reason
   void   WarnOnce(const string msg)
     {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      const datetime today = TimeCurrent() - dt.hour * 3600 - dt.min * 60 - dt.sec;
      if(m_lastWarnDay == today && m_lastWarnMsg == msg)
         return;                            // same reason today: stay quiet
      m_lastWarnDay  = today;
      m_lastWarnMsg  = msg;
      if(m_log != NULL)
         m_log.Warn(msg);
     }

public:
   //--- 7.9 exact Init (profile, lib, ledger, log); broker/paper/disableRisk
   //--- arrive through setters (Controller wires them right after Init)
   bool Init(CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_TradeLedger *ledger, CHB_Logger *log)
     {
      m_prof  = prof;
      m_lib   = lib;
      m_p     = m_lib.Get(prof.Class(), PERIOD_M5);
      m_ledger= ledger;
      m_log   = log;
      m_broker= NULL;
      m_clock.Init(prof, lib, log);
      m_disableRisk = false;
      m_paper = false;
      m_haltName = (m_paper ? "paper_" : "") + "halt_"
                   + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + ".flag";
      m_haltActive     = false;
      m_lastHaltCheck  = 0;
      m_lastDay        = 0;
      m_dayStartEquity = 0.0;
      m_peakEquity     = 0.0;
      m_dayCutHit = false; m_dd1Hit = false; m_dd2Hit = false;
      m_streakCut = false;
      m_probationUntil = 0;
      m_emergencyLatched = false;
      m_lastWarnDay    = 0;
      m_caut.thresholdAdd = 0;
      m_caut.riskMult     = 1.0;
      m_caut.reasons      = "";
      return(true);
     }
   void SetBroker(CHB_IBroker *broker)  { m_broker = broker; }
   void SetPaper(const bool paper)
     {
      m_paper = paper;
      m_haltName = (m_paper ? "paper_" : "") + "halt_"
                   + IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + ".flag";
     }
   void SetDisableRisk(const bool dis)  { m_disableRisk = dis; }

   //--- 7.9: cheap path - halt poll + emergency, throttled (7.10 haltCheckSec)
   void OnTick()
     {
      if(m_broker == NULL)
         return;
      //--- halt file poll
      if(TimeCurrent() - m_lastHaltCheck >= m_p.haltCheckSec)
        {
         m_lastHaltCheck = TimeCurrent();
         const bool was = m_haltActive;
         m_haltActive = HaltFileExists();
         if(m_haltActive && !was && m_log != NULL)
            m_log.Warn("halt flag detected: " + m_haltName + " - every new order is blocked");
         if(!m_haltActive && was && m_log != NULL)
            m_log.Info("halt flag removed: " + m_haltName + " - new orders allowed again");
        }
      //--- emergency check (runs on every tick)
      EmergencyCheck();
     }

   //--- 7.3.1: emergency on the edge (crossing 15%), close-all + flag
   void EmergencyCheck()
     {
      if(m_broker == NULL || m_disableRisk)
         return;
      const double eq  = m_broker.Equity();
      const double base = (m_peakEquity > 0.0) ? m_peakEquity : eq;
      if(base <= 0.0)
         return;
      const double dd = 100.0 * (base - eq) / base;
      if(dd >= HB_EMERGENCY_DRAWDOWN_PCT)
        {
         if(!m_emergencyLatched)
           {
            m_emergencyLatched = true;
            if(m_log != NULL)
               m_log.Error("EMERGENCY: drawdown " + DoubleToString(dd, 2)
                           + "% >= " + DoubleToString(HB_EMERGENCY_DRAWDOWN_PCT, 0)
                           + "% - closing everything");
            m_broker.CloseAll("HB_EMERGENCY", 0.0);
            HaltFileWrite();
            m_haltActive = true;
           }
        }
      else
         m_emergencyLatched = false;      // recovered: re-arm the edge
     }

   //--- 7.3.2: per-bar bookkeeping (new day, peak, ladder)
   void OnBar()
     {
      if(m_broker == NULL)
         return;
      const double eq = m_broker.Equity();
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      const datetime today = TimeCurrent() - dt.hour * 3600 - dt.min * 60 - dt.sec;
      if(m_lastDay != today)
        {
         //--- new server day (7.3.2 example D: the day-start moves)
         m_lastDay        = today;
         m_dayStartEquity = eq;
         m_dayCutHit      = false;
         if(m_log != NULL)
            m_log.Info("RISK day start equity=" + DoubleToString(eq, 2));
        }
      if(eq > m_peakEquity)
         m_peakEquity = eq;
      //--- ladder steps (evaluated fresh each bar; hits are one-shot)
      const double dayLossPct = (m_dayStartEquity > 0.0)
                                ? 100.0 * (m_dayStartEquity - eq) / m_dayStartEquity : 0.0;
      if(!m_dayCutHit && dayLossPct >= m_p.ladderDailyLossPct)
        {
         m_dayCutHit = true;
         if(m_log != NULL)
            m_log.Warn("CAUTION ladder: day loss " + DoubleToString(dayLossPct, 2)
                       + "% -> x" + DoubleToString(m_p.ladderDailyMult, 2));
        }
      const double ddPct = (m_peakEquity > 0.0)
                           ? 100.0 * (m_peakEquity - eq) / m_peakEquity : 0.0;
      if(!m_dd2Hit && ddPct >= m_p.ladderDd2Pct)
         m_dd2Hit = true;
      if(!m_dd1Hit && ddPct >= m_p.ladderDd1Pct)
         m_dd1Hit = true;
      //--- streak and probation (7.3.2)
      const int streak = m_ledger.ConsecutiveLosses();
      if(streak == 0)
        {
         m_streakCut = false;             // one win resets the streak
         m_probationUntil = 0;
        }
      else
        {
         if(!m_streakCut && streak >= 2)
            m_streakCut = true;
         //--- 7.3.2: probation = 6 hours SINCE THE LAST LOSS (not a
         //|  rolling window - refreshing it every bar would never end)
         if(streak >= 3)
           {
            const datetime lastLoss = m_ledger.LastLossTime();
            m_probationUntil = (lastLoss > 0)
                               ? lastLoss + m_p.probationHours * 3600 : 0;
           }
         else if(streak < 3 && m_probationUntil > 0 &&
                 m_probationUntil <= TimeCurrent())
            m_probationUntil = 0;
        }
      //--- refresh the cached caution
      RebuildCaution();
      EmergencyCheck();
     }

   //--- rebuild the caution ladder from the current state (7.3.2)
   void RebuildCaution()
     {
      m_caut.thresholdAdd = 0;
      m_caut.riskMult     = 1.0;
      m_caut.reasons      = "";
      if(m_disableRisk)
        {
         m_caut.reasons = "DISABLED (risk disabled)";
         return;
        }
      if(m_dayCutHit)
        {
         m_caut.riskMult *= m_p.ladderDailyMult;
         m_caut.thresholdAdd += 0;      // daily step carries no thresholdAdd
         m_caut.reasons += "DAILY_LOSS;";
        }
      if(m_dd1Hit)
        {
         m_caut.riskMult *= m_p.ladderDd1Mult;
         m_caut.thresholdAdd += m_p.ladderDd1Add;
         m_caut.reasons += "DRAWDOWN_1;";
        }
      if(m_dd2Hit)
        {
         m_caut.riskMult *= m_p.ladderDd2Mult;
         m_caut.thresholdAdd += m_p.ladderDd2Add;
         m_caut.reasons += "DRAWDOWN_2;";
        }
      if(m_streakCut)
        {
         m_caut.riskMult *= m_p.ladderStreakMult;
         m_caut.thresholdAdd += m_p.ladderStreakAdd;
         m_caut.reasons += "LOSS_STREAK;";
        }
      if(m_probationUntil > TimeCurrent())
        {
         m_caut.riskMult *= m_p.ladderProbationMult;
         m_caut.thresholdAdd += m_p.ladderProbationAdd;
         m_caut.reasons += "PROBATION;";
        }
      //--- 7.3.2: sum capped at MaxAccountThresholdAdd, product >= 0.25
      if(m_caut.thresholdAdd > m_p.maxAccountThresholdAdd)
         m_caut.thresholdAdd = (int)m_p.maxAccountThresholdAdd;
      if(m_caut.riskMult < m_p.riskMultFloor)
         m_caut.riskMult = m_p.riskMultFloor;
     }

   //--- 7.9: the caution RSM reads every bar (adjusts threshold + size)
   void GetAccountCaution(SHB_Caution &caution)
     {
      caution = m_caut;
     }

   //--- Part 9: read-only status for the dashboard (never runs a risk check).
   bool DashboardPaused() const
     {
      if(m_disableRisk)
         return(false);                    // the configured bypass ignores risk locks
      if(m_haltActive || m_emergencyLatched || HaltFileExists())
         return(true);
      const double eq = (m_broker != NULL) ? m_broker.Equity()
                                           : AccountInfoDouble(ACCOUNT_EQUITY);
      if(m_lastDay > 0 && m_dayStartEquity > 0.0)
        {
         MqlDateTime dt;
         TimeToStruct(TimeCurrent(), dt);
         const datetime today = TimeCurrent() - dt.hour * 3600 - dt.min * 60 - dt.sec;
         if(m_lastDay == today
            && 100.0 * (m_dayStartEquity - eq) / m_dayStartEquity >= m_p.lockDailyPct)
            return(true);
        }
      if(m_peakEquity > 0.0
         && 100.0 * (m_peakEquity - eq) / m_peakEquity >= m_p.lockDrawdownPct)
         return(true);
      return(false);
     }

   //--- 7.2.1 / 7.9: the pre-flight gate, in order; false = no order
   bool CheckNewOrder(SHB_Forecast &f, string &reason)
     {
      reason = "";
      if(m_broker == NULL)
        {
         reason = "SYSTEM (no broker)";
         return(false);
        }
      //--- fresh halt state (1. the halt file)
      if(TimeCurrent() - m_lastHaltCheck >= m_p.haltCheckSec)
        {
         m_lastHaltCheck = TimeCurrent();
         m_haltActive = HaltFileExists();
        }
      const double eq = m_broker.Equity();
      const double dayBase = (m_dayStartEquity > 0.0) ? m_dayStartEquity : eq;
      const double peak    = (m_peakEquity > 0.0) ? m_peakEquity : eq;
      //--- the money locks are always evaluated (7.2.1: 4. DRAWDOWN,
      //--- 5. EMERGENCY, 6. OPEN_RISK) so disableRisk can bypass them
      //--- with a WARNING while SYSTEM blocks anyway
      const bool ddLock = peak > 0.0 &&
                          100.0 * (peak - eq) / peak >= m_p.lockDrawdownPct;
      const bool emLock = peak > 0.0 &&
                          100.0 * (peak - eq) / peak >= HB_EMERGENCY_DRAWDOWN_PCT;
      bool riskLock = false;
      double openRisk = 0.0;
      SHB_TradeState tr[];
      const int nt = m_broker.Trades(tr);
      for(int i = 0; i < nt; i++)
         openRisk += tr[i].riskMoney;
      if(eq > 0.0 && 100.0 * openRisk / eq >= m_p.lockOpenRiskPct)
         riskLock = true;
      //--- 7. MARGIN: free margin <= 50% of the required margin
      const double used = AccountInfoDouble(ACCOUNT_MARGIN);
      const double free = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      const bool marginLock = used > 0.0 &&
                              free <= used * m_p.lockMarginMaxFreePct / 100.0;
      //--- 8. CLOSURE_WINDOW
      int minsLeft = 0;
      const bool closureLock = m_clock.ClosureWindowNow(minsLeft);
      //--- 9. news (live only)
      const bool newsLock = m_clock.NewsRestrictedNow();
      //--- 2. SYSTEM: disabled or halted (disableRisk = blocking test mode)
      if(m_disableRisk)
        {
         if(ddLock)
            WarnOnce("DRAWDOWN lock would block (bypassed: risk disabled)");
         if(emLock)
            WarnOnce("EMERGENCY level reached (bypassed: risk disabled)");
         if(riskLock)
            WarnOnce("OPEN_RISK lock would block (bypassed: risk disabled)");
         reason = "SYSTEM (risk disabled)";
         WarnOnce("order blocked: risk management disabled (InpDisableRiskManagement)");
         return(false);
        }
      if(m_haltActive)
        {
         reason = "SYSTEM (halt flag)";
         return(false);
        }
      //--- 3. DAILY loss
      if(dayBase > 0.0 && 100.0 * (dayBase - eq) / dayBase >= m_p.lockDailyPct)
        {
         reason = "DAILY (day loss)";
         WarnOnce("order blocked: DAILY loss lock");
         return(false);
        }
      //--- active locks (disableRisk already returned above)
      if(ddLock)
        {
         reason = "DRAWDOWN (equity -10% from peak)";
         return(false);
        }
      if(emLock)
        {
         reason = "EMERGENCY (equity -15% from peak)";
         return(false);
        }
      if(riskLock)
        {
         reason = "OPEN_RISK (open risk " + DoubleToString(eq > 0 ? 100.0 * openRisk / eq : 0.0, 2)
                  + "% >= " + DoubleToString(m_p.lockOpenRiskPct, 1) + "%)";
         return(false);
        }
      if(marginLock)
        {
         reason = "MARGIN (free " + DoubleToString(free, 2)
                  + " <= " + DoubleToString(m_p.lockMarginMaxFreePct, 0)
                  + "% of required)";
         return(false);
        }
      if(closureLock)
        {
         reason = "CLOSURE_WINDOW (closes in " + IntegerToString(minsLeft) + " min)";
         return(false);
        }
      if(newsLock)
        {
         reason = "NEWS (high-impact window)";
         return(false);
        }
      //--- all clear (f.entryType sanity is the caller's concern)
      reason = "";
      return(true);
     }

   //--- 7.9: bookkeeping hook (deal events update the ledger's history view)
   void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request,
                           const MqlTradeResult &result)
     {
      return;
     }

   //--- 7.7: counters and lock state survive a restart (key=value lines)
   bool SaveState(const int file_h)
     {
      if(file_h == INVALID_HANDLE)
         return(false);
      const uint written = FileWriteString(file_h, "rk.state=" +
                     IntegerToString((long)m_lastDay) + "\t" +
                     DoubleToString(m_dayStartEquity, 8) + "\t" +
                     DoubleToString(m_peakEquity, 8) + "\t" +
                     (m_dayCutHit ? "1" : "0") + "\t" +
                     (m_dd1Hit ? "1" : "0") + "\t" +
                     (m_dd2Hit ? "1" : "0") + "\t" +
                     (m_streakCut ? "1" : "0") + "\t" +
                     IntegerToString((long)m_probationUntil) + "\t" +
                     (m_haltActive ? "1" : "0") + "\t" +
                     (m_emergencyLatched ? "1" : "0") + "\n");
      return(written > 0);
     }
   bool LoadState(const int file_h)
     {
      if(file_h == INVALID_HANDLE)
         return(false);
      while(!FileIsEnding(file_h))
        {
         string line = FileReadString(file_h);
         if(StringFind(line, "rk.state=") != 0)
            continue;
         string parts[];
         if(StringSplit(StringSubstr(line, 9), '\t', parts) < 10)
            return(false);
         m_lastDay          = (datetime)StringToInteger(parts[0]);
         m_dayStartEquity   = StringToDouble(parts[1]);
         m_peakEquity       = StringToDouble(parts[2]);
         m_dayCutHit        = parts[3] == "1";
         m_dd1Hit           = parts[4] == "1";
         m_dd2Hit           = parts[5] == "1";
         m_streakCut        = parts[6] == "1";
         m_probationUntil   = (datetime)StringToInteger(parts[7]);
         m_haltActive       = parts[8] == "1";
         m_emergencyLatched = parts[9] == "1";
         RebuildCaution();
         return(true);
        }
      return(false);
     }
  };

#endif // HUBOT_RISKMANAGER_MQH
