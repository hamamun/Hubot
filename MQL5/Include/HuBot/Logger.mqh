//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Logger.mqh                                               |
//| HuBot - levelled log (Experts tab + file) and the decision CSV.   |
//| Sources: E.2 (module table), K (output channels, always on),      |
//| N (logging rules).                                                |
//| Hard rule: ONLY this module writes logs.                          |
//+------------------------------------------------------------------+
#ifndef HUBOT_LOGGER_MQH
#define HUBOT_LOGGER_MQH

#include <HuBot\Config.mqh>

//+------------------------------------------------------------------+
//| CHB_Logger                                                        |
//+------------------------------------------------------------------+
class CHB_Logger
  {
private:
   ENUM_HB_LOG_LEVEL m_level;
   string            m_symbol;
   int               m_logHandle;     // text log: HuBot\log_<symbol>.log
   int               m_csvHandle;     // decision CSV: HuBot\decisions_<symbol>.csv
   bool              m_logOk;
   bool              m_csvOk;
   bool              m_filesWarned;

   //--- escape one CSV field (quotes + doubles quotes; commas made safe)
   string CsvEscape(const string s) const
     {
      string t = s;
      StringReplace(t, "\"", "\"\"");
      if(StringFind(t, ",") >= 0 || StringFind(t, "\"") >= 0 || StringFind(t, ";") >= 0)
         t = "\"" + t + "\"";
      return(t);
     }

   //--- one line to Experts tab and to the log file
   void Out(const ENUM_HB_LOG_LEVEL lvl, const string msg)
     {
      if(lvl > m_level)
         return;
      string tag;
      switch(lvl)
        {
         case HB_LOG_ERROR: tag = "ERROR"; break;
         case HB_LOG_WARN:  tag = "WARN";  break;
         case HB_LOG_INFO:  tag = "INFO";  break;
         default:           tag = "DEBUG"; break;
        }
      string line = TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS)
                    + " [" + HB_PRODUCT + "][" + tag + "] " + msg;
      Print(line);
      if(m_logOk && m_logHandle != INVALID_HANDLE)
        {
         FileWriteString(m_logHandle, line + "\n");
         FileFlush(m_logHandle);
        }
     }

public:
   //--- decision CSV (K): one pre-built row per candidate event
   void WriteCsvRaw(const string line)
     {
      if(m_csvHandle == INVALID_HANDLE)
         return;
      FileWriteString(m_csvHandle, line + "\n");
      FileFlush(m_csvHandle);
     }

   //--- open both outputs; never fails the EA (falls back to Experts-only)
   bool Init(const string symbol, const ENUM_HB_LOG_LEVEL level)
     {
      m_symbol      = symbol;
      m_level       = level;
      m_logHandle   = INVALID_HANDLE;
      m_csvHandle   = INVALID_HANDLE;
      m_logOk       = false;
      m_csvOk       = false;
      m_filesWarned = false;

      // file names use the sanitized symbol (broker symbols may contain '.')
      string fsym = HB_SanitizeName(symbol);
      // text log (append)
      string logName = HB_FILES_DIR + HB_LOG_FILE_PREFIX + fsym + ".log";
      m_logHandle = FileOpen(logName, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
      if(m_logHandle != INVALID_HANDLE)
        {
         FileSeek(m_logHandle, 0, SEEK_END);
         m_logOk = true;
        }
      // decision CSV (append; header when new/empty) - K: always on
      // written as raw text lines: DecisionRow builds the comma-joined row itself
      string csvName = HB_FILES_DIR + HB_DECISION_CSV + fsym + ".csv";
      m_csvHandle = FileOpen(csvName, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
      if(m_csvHandle != INVALID_HANDLE)
        {
         long size = (long)FileSize(m_csvHandle);
         FileSeek(m_csvHandle, 0, SEEK_END);
         if(size == 0)
            WriteCsvRaw("time,tf,state,zoneId,prices,scorePA,scoreIND,waits,caution,confidence,"
                        "forecast,session,spread,decision");
         m_csvOk = true;
        }
      if(!m_logOk || !m_csvOk)
        {
         m_filesWarned = true;
         Print("[" + HB_PRODUCT + "][WARN] Cannot open files under MQL5\\Files\\" + HB_FILES_DIR
               + " - create that folder once in the terminal (F3 / data folder). Experts log continues.");
        }
      Out(HB_LOG_INFO, "Logger started (level " + IntegerToString((int)m_level)
          + ", symbol " + symbol + ", log=" + (m_logOk ? "ok" : "experts-only")
          + ", csv=" + (m_csvOk ? "ok" : "failed") + ")");
      return(true);
     }

   void Error(const string msg) { Out(HB_LOG_ERROR, msg); }
   void Warn(const string msg)  { Out(HB_LOG_WARN,  msg); }
   void Info(const string msg)  { Out(HB_LOG_INFO,  msg); }
   void Debug(const string msg) { Out(HB_LOG_DEBUG, msg); }

   void DecisionRow(const string timeStr, const string tfStr, const string state,
                    const string zoneId, const string prices, const string pa,
                    const string ind, const string waits, const string caution,
                    const string confidence, const string forecast, const string session,
                    const string spread, const string decision)
     {
      if(m_csvHandle == INVALID_HANDLE)
         return;
      string line = CsvEscape(timeStr) + "," + CsvEscape(tfStr) + "," + CsvEscape(state)
                    + "," + CsvEscape(zoneId) + "," + CsvEscape(prices) + "," + CsvEscape(pa)
                    + "," + CsvEscape(ind) + "," + CsvEscape(waits) + "," + CsvEscape(caution)
                    + "," + CsvEscape(confidence) + "," + CsvEscape(forecast)
                    + "," + CsvEscape(session) + "," + CsvEscape(spread) + "," + CsvEscape(decision);
      FileWriteString(m_csvHandle, line + "\n");
      FileFlush(m_csvHandle);
     }

   bool CsvReady() const { return(m_csvOk); }

   void Close()
     {
      if(m_logHandle != INVALID_HANDLE) { FileClose(m_logHandle); m_logHandle = INVALID_HANDLE; }
      if(m_csvHandle != INVALID_HANDLE) { FileClose(m_csvHandle); m_csvHandle = INVALID_HANDLE; }
     }
  };

#endif // HUBOT_LOGGER_MQH
