//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/StateStore.mqh                                           |
//| HuBot - session persistence (M). Skeleton save/load: one file per |
//| symbol+magic under MQL5\Files\HuBot\, key=value lines.            |
//| Later Parts append their own keys - unknown keys are ignored, so  |
//| old files stay loadable (M).                                      |
//| In the Strategy Tester, saving/loading is disabled so runs are    |
//| clean and reproducible.                                           |
//+------------------------------------------------------------------+
#ifndef HUBOT_STATESTORE_MQH
#define HUBOT_STATESTORE_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\ReversalStateMachine.mqh>
#include <HuBot\AnalogStats.mqh>
#include <HuBot\TradeLedger.mqh>
#include <HuBot\VirtualBroker.mqh>
#include <HuBot\TradeManager.mqh>

//+------------------------------------------------------------------+
//| CHB_StateStore                                                    |
//+------------------------------------------------------------------+
class CHB_StateStore
  {
private:
   CHB_Logger *m_log;
   string      m_path;
   bool        m_enabled;
   bool        m_inTester;

public:
   CHB_StateStore() { m_log = NULL; m_enabled = false; m_inTester = false; }

   bool Init(const string symbol, const long magic, CHB_Logger *log)
     {
      m_log      = log;
      m_path     = HB_FILES_DIR + HB_SanitizeName(symbol) + "_"
                  + IntegerToString(magic) + ".dat";
      m_inTester = (bool)MQLInfoInteger(MQL_TESTER);
      m_enabled  = !m_inTester;   // M: no state load/save in the tester
      if(m_log != NULL)
         m_log.Debug("StateStore: " + m_path + (m_enabled ? " (active)" : " (disabled in tester)"));
      return(true);
     }

   bool Enabled() const { return(m_enabled); }
   string Path() const { return(m_path); }

   //--- write the whole snapshot (Part 1: calibration values,
   //|  Part 2: phase/events/zones/scorecard)
   bool Save(CHB_Calibrator *cal, CHB_StructureEngine *engine = NULL,
             CHB_ReversalSM *reversal = NULL, CHB_AnalogStats *analogs = NULL,
             CHB_TradeManager *tm = NULL, CHB_RiskManager *risk = NULL,
             CHB_TradeLedger *ledger = NULL, CHB_VirtualBroker *virt = NULL)
     {
      if(!m_enabled)
         return(true);
      if(cal == NULL)
         return(false);
      int h = FileOpen(m_path, FILE_WRITE | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
      if(h == INVALID_HANDLE)
        {
         if(m_log != NULL)
            m_log.Error("StateStore: cannot write " + m_path
                        + " - create folder MQL5\\Files\\" + HB_FILES_DIR + " once (F3)");
         return(false);
        }
      FileWriteString(h, "version=1\n");
      bool ok = cal.SaveState(h);
      if(engine != NULL)
         ok = engine.SaveState(h) && ok;
      if(reversal != NULL)
         ok = reversal.SaveState(h) && ok;
         if(analogs != NULL)
            ok = analogs.SaveState(h) && ok;
      //--- Part 7 (7.7): trade states, risk counters, ledger, paper broker
      if(tm != NULL)
         ok = tm.SaveState(h) && ok;
      if(risk != NULL)
         ok = risk.SaveState(h) && ok;
      if(ledger != NULL)
         ok = ledger.SaveState(h) && ok;
      if(virt != NULL)
         ok = virt.SaveState(h) && ok;
      FileClose(h);
      if(m_log != NULL && ok)
         m_log.Debug("StateStore: saved " + m_path);
      return(ok);
     }

   //--- restore a snapshot; a missing file is a normal first run.
   //|  foundFile = true only when a file really existed and was read.
   //|  Engine keys are read first, then the file rewinds for the
   //|  calibrator (each side ignores the other's keys).
   bool Load(CHB_Calibrator *cal, bool &foundFile, CHB_StructureEngine *engine = NULL,
             CHB_ReversalSM *reversal = NULL, CHB_AnalogStats *analogs = NULL,
             CHB_TradeManager *tm = NULL, CHB_RiskManager *risk = NULL,
             CHB_TradeLedger *ledger = NULL, CHB_VirtualBroker *virt = NULL)
     {
      foundFile = false;
      if(!m_enabled)
        {
         if(m_log != NULL)
            m_log.Debug("StateStore: loading disabled in the Strategy Tester (M)");
         return(true);
        }
      if(cal == NULL)
         return(false);
      int h = FileOpen(m_path, FILE_READ | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
      if(h == INVALID_HANDLE)
        {
         if(m_log != NULL)
            m_log.Info("StateStore: no state file yet (" + m_path + ") - first run");
         return(true);
        }
      bool engFound = false;
      if(engine != NULL)
         engine.LoadState(h, engFound);
      FileSeek(h, 0, SEEK_SET);
      bool innerFound = false;
      bool ok = cal.LoadState(h, innerFound);
      //--- Part 4 keys (setup.* / fail.*) get their own pass
      FileSeek(h, 0, SEEK_SET);
      if(reversal != NULL)
         ok = reversal.LoadState(h) && ok;
      //--- Part 6 keys (analog.*) get their own pass
      FileSeek(h, 0, SEEK_SET);
      if(analogs != NULL)
         ok = analogs.LoadState(h) && ok;
      //--- Part 7 (7.7) passes: each scans the whole file for its keys
      FileSeek(h, 0, SEEK_SET);
      if(tm != NULL)
         ok = tm.LoadState(h) && ok;
      FileSeek(h, 0, SEEK_SET);
      if(risk != NULL)
         ok = risk.LoadState(h) && ok;
      FileSeek(h, 0, SEEK_SET);
      if(ledger != NULL)
         ok = ledger.LoadState(h) && ok;
      FileSeek(h, 0, SEEK_SET);
      if(virt != NULL)
         ok = virt.LoadState(h) && ok;
      FileClose(h);
      foundFile = (engFound || innerFound);
      if(m_log != NULL && foundFile)
         m_log.Info("StateStore: restored " + m_path);
      return(ok);
     }
  };

#endif // HUBOT_STATESTORE_MQH
