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
   //--- read-only mirror of the latest row written to the decision CSV
   datetime          m_latestDecisionTime;
   int               m_latestDecisionDirection;
   string            m_latestDecisionEvent;
   string            m_latestDecisionState;
   string            m_latestDecisionReason;

   //--- escape one CSV field (quotes + doubles quotes; commas made safe)
   string CsvEscape(const string s) const
     {
      string t = s;
      StringReplace(t, "\"", "\"\"");
      if(StringFind(t, ",") >= 0 || StringFind(t, "\"") >= 0 || StringFind(t, ";") >= 0)
         t = "\"" + t + "\"";
      return(t);
     }

   bool ParseCsvLine(const string line, string &fields[]) const
     {
      ArrayResize(fields, 0);
      string field = "";
      bool inQuotes = false;
      int count = 0;
      const int length = StringLen(line);
      for(int i = 0; i < length; i++)
        {
         const string ch = StringSubstr(line, i, 1);
         if(ch == "\"")
           {
            if(inQuotes && i + 1 < length
               && StringSubstr(line, i + 1, 1) == "\"")
              {
               field += "\"";
               i++;
              }
            else
               inQuotes = !inQuotes;
            continue;
           }
         if(ch == "," && !inQuotes)
           {
            ArrayResize(fields, count + 1);
            fields[count] = field;
            count++;
            field = "";
            continue;
           }
         field += ch;
        }
      if(inQuotes)
         return(false);
      ArrayResize(fields, count + 1);
      fields[count] = field;
      return(true);
     }

   //--- seed the dashboard snapshot from the existing decision CSV on attach
   void LoadLatestDecision()
     {
      if(m_csvHandle == INVALID_HANDLE)
         return;
      FileSeek(m_csvHandle, 0, SEEK_SET);
      while(!FileIsEnding(m_csvHandle))
        {
         const string line = FileReadString(m_csvHandle);
         if(StringLen(line) == 0 || StringFind(line, "time,") == 0)
            continue;
         string fields[];
         if(!ParseCsvLine(line, fields) || ArraySize(fields) < 5)
            continue;                      // ignore malformed / legacy rows
         const datetime when = StringToTime(fields[0]);
         const int direction = (int)StringToInteger(fields[2]);
         if(when <= 0 || (direction != 1 && direction != -1))
            continue;
         if(when >= m_latestDecisionTime)
           {
            m_latestDecisionTime      = when;
            m_latestDecisionDirection = direction;
            m_latestDecisionEvent     = fields[3];
            m_latestDecisionState     = fields[4];
            m_latestDecisionReason    = fields[ArraySize(fields) - 1];
           }
        }
      FileSeek(m_csvHandle, 0, SEEK_END);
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
      m_latestDecisionTime      = 0;
      m_latestDecisionDirection = 0;
      m_latestDecisionEvent     = "";
      m_latestDecisionState     = "";
      m_latestDecisionReason    = "";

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
         bool canLoadLatestDecision = true;
         long size = (long)FileSize(m_csvHandle);
         FileSeek(m_csvHandle, 0, SEEK_END);
         if(size == 0)
            WriteCsvRaw("time,setupId,direction,event,state,anchorKind,anchorId,anchorBand,"
                        "c1,c2,c3,c4,c5,c6,c7,PA,IND,s1,s2,s3,s4,s5,s6,s7,"
                        "confidence,tier,proofMask,waitMask,cautionMask,thresholdAdd,"
                        "riskMult,locationQuality,breakRisk,alignment,reversalClass,"
                        "session,spread,reason");
         else
           {
            //--- legacy Part-1 header on an empty file -> upgrade in place (4.15)
            FileSeek(m_csvHandle, 0, SEEK_SET);
            string first = FileReadString(m_csvHandle);
            bool onlyHeader = FileIsEnding(m_csvHandle);
            if(onlyHeader && StringFind(first, "time,tf,state,zoneId") == 0)
              {
               FileClose(m_csvHandle);
               m_csvHandle = FileOpen(csvName, FILE_WRITE | FILE_TXT | FILE_ANSI, '\n', CP_ACP);
               canLoadLatestDecision = false; // this handle is write-only after the upgrade
               WriteCsvRaw("time,setupId,direction,event,state,anchorKind,anchorId,anchorBand,"
                        "c1,c2,c3,c4,c5,c6,c7,PA,IND,s1,s2,s3,s4,s5,s6,s7,"
                        "confidence,tier,proofMask,waitMask,cautionMask,thresholdAdd,"
                        "riskMult,locationQuality,breakRisk,alignment,reversalClass,"
                        "session,spread,reason");
              }
            FileSeek(m_csvHandle, 0, SEEK_END);
           }
         if(canLoadLatestDecision)
            LoadLatestDecision();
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

   //--- read-only dashboard view of the latest decision-CSV row
   void LatestDecision(datetime &when, int &direction, string &ev,
                       string &state, string &reason) const
     {
      when      = m_latestDecisionTime;
      direction = m_latestDecisionDirection;
      ev        = m_latestDecisionEvent;
      state     = m_latestDecisionState;
      reason    = m_latestDecisionReason;
     }

   //+------------------------------------------------------------------+
   //| Part 4 (4.15): one row per setup state change                    |
   //| s1..s7 = the seven indicator scores from the last refresh (5.11) |
   //+------------------------------------------------------------------+
   void SetupDecisionRow(const SHB_Setup &s, const string ev, const string session,
                         const string spread)
     {
      if(s.lastUpdateTime >= m_latestDecisionTime)
        {
         m_latestDecisionTime      = s.lastUpdateTime;
         m_latestDecisionDirection = s.direction;
         m_latestDecisionEvent     = ev;
         m_latestDecisionState     = SetupStateName(s.state);
         m_latestDecisionReason    = s.endReason;
        }
      if(m_csvHandle == INVALID_HANDLE)
         return;
      string band = DoubleToString(s.anchorLower, 5) + ".." + DoubleToString(s.anchorUpper, 5);
      string cs = "";
      for(int i = 0; i < 7; i++)
         cs += DoubleToString(s.comp[i], 3) + ",";
      string ss = "";
      for(int i = 0; i < 7; i++)
         ss += DoubleToString(s.indS[i], 2) + ",";
      string line =
         CsvEscape(TimeToString(s.lastUpdateTime, TIME_DATE | TIME_SECONDS)) + ","
         + IntegerToString(s.id) + ","
         + IntegerToString(s.direction) + ","
         + CsvEscape(ev) + ","
         + CsvEscape(SetupStateName(s.state)) + ","
         + CsvEscape(SetupKindName(s.anchorKind)) + ","
         + IntegerToString(s.anchorId) + ","
         + CsvEscape(band) + ","
         + cs
         + DoubleToString(s.paScore, 1) + ","
         + DoubleToString(s.indScore, 1) + ","
         + ss                              // s1..s7 (Part 5 indicator scores)
         + DoubleToString(s.confidence, 1) + ","
         + CsvEscape(SetupTierName(s.tier)) + ","
         + IntegerToString(s.proofMask) + ","
         + IntegerToString(s.waitMask) + ","
         + IntegerToString(s.cautionMask) + ","
         + IntegerToString(s.thresholdAdd) + ","
         + DoubleToString(s.riskMult, 2) + ","
         + IntegerToString((int)s.locationQuality) + ","
         + DoubleToString(s.breakRisk, 3) + ","
         + CsvEscape(SetupAlignName(s.alignment)) + ","
         + CsvEscape(SetupRClassName(s.reversalClass)) + ","
         + CsvEscape(session) + ","
         + CsvEscape(spread) + ","
         + CsvEscape(s.reasons);
      FileWriteString(m_csvHandle, line + "\n");
      FileFlush(m_csvHandle);
     }

   string SetupStateName(const ENUM_HB_SETUP_STATE v) const
     {
      switch(v)
        {
         case HB_SS_WATCHING:    return("WATCHING");
         case HB_SS_CANDIDATE:   return("CANDIDATE");
         case HB_SS_CONFIRMED:   return("CONFIRMED");
         case HB_SS_ACTIVE:      return("ACTIVE");
         case HB_SS_INVALIDATED: return("INVALIDATED");
         case HB_SS_EXPIRED:     return("EXPIRED");
         case HB_SS_CLOSED:      return("CLOSED");
        }
      return("?");
     }
   string SetupKindName(const ENUM_HB_ANCHOR_KIND v) const
     {
      if(v == HB_ANCHOR_ZONE) return("ZONE");
      if(v == HB_ANCHOR_SWING) return("SWING");
      return("PULLBACK");
     }
   string SetupTierName(const ENUM_HB_TIER v) const
     {
      if(v == HB_TIER_B) return("B");
      if(v == HB_TIER_A) return("A");
      if(v == HB_TIER_APLUS) return("A+");
      return("none");
     }
   string SetupAlignName(const ENUM_HB_ALIGNMENT v) const
     {
      if(v == HB_ALIGN_SUPPORTS) return("SUPPORTS");
      if(v == HB_ALIGN_NEUTRAL) return("NEUTRAL");
      if(v == HB_ALIGN_AGAINST) return("AGAINST");
      if(v == HB_ALIGN_AGAINST_STRONG) return("AGAINST_STRONG");
      return("?");
     }
   string SetupRClassName(const ENUM_HB_REVERSAL_CLASS v) const
     {
      if(v == HB_RCLASS_WITH_TREND) return("WITH_TREND");
      return("COUNTER_TREND");
     }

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
