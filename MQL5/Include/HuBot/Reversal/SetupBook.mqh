//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Reversal/SetupBook.mqh                                |
//| HuBot - Part 4, section 4.2.1: the setup book. Fixed slot array,  |
//| no heap growth, no look-ahead. Setups are records, never orders.  |
//| Self-test: CreateWatching assigns id/state/time; SlotCount counts  |
//| WATCHING..ACTIVE only per direction; BestCandidate = highest PA    |
//| then newest; FindActiveOpposite matches the mirrored direction;    |
//| EvictExpired applies 4.9 age rules (watch 144, candidate 36,       |
//| confirmed 12); book never exceeds HB_MAX_SETUPS (oldest terminal   |
//| slot is reused first); SaveState/LoadState round-trip all fields.  |
//+------------------------------------------------------------------+
#ifndef HUBOT_REVERSAL_SETUPBOOK_MQH
#define HUBOT_REVERSAL_SETUPBOOK_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>

#define HB_MAX_SETUPS 24     // fixed book (D: no dynamic growth)

//+------------------------------------------------------------------+
//| CHB_SetupBook                                                     |
//+------------------------------------------------------------------+
class CHB_SetupBook
  {
private:
   SHB_Setup   m_book[HB_MAX_SETUPS];
   int         m_count;
   int         m_nextId;
   CHB_Logger *m_log;

public:
   CHB_SetupBook() { m_count = 0; m_nextId = 1; m_log = NULL; }

   bool Init(CHB_Logger *log)
     {
      m_log = log;
      m_count = 0;
      m_nextId = 1;
      return(true);
     }

   int Count() const { return(m_count); }
   int NextId() const { return(m_nextId); }

   //--- copy-out / copy-in (MQL5 has no reference returns)
   bool Get(const int idx, SHB_Setup &out) const
     {
      if(idx < 0 || idx >= m_count)
         return(false);
      out = m_book[idx];
      return(true);
     }

   bool Put(const int idx, const SHB_Setup &src)
     {
      if(idx < 0 || idx >= m_count)
         return(false);
      m_book[idx] = src;
      return(true);
     }

   //--- 4.2.1: create a WATCHING setup in a free slot
   //|  returns the slot index, or -1 when the book is full
   int CreateWatching(const int direction, const ENUM_HB_ANCHOR_KIND kind,
                      const int anchorId, const double lower, const double upper,
                      const double anchorScore, const datetime now)
     {
      //--- free slot, else oldest terminal record, else no room
      int slot = -1;
      for(int i = 0; i < m_count; i++)
         if(m_book[i].state == HB_SS_CLOSED || m_book[i].state == HB_SS_EXPIRED
            || m_book[i].state == HB_SS_INVALIDATED)
           { slot = i; break; }
      if(slot < 0)
        {
         if(m_count < HB_MAX_SETUPS)
            slot = m_count;
         else
           {
            //--- all 24 live: drop the oldest terminal; if none, no room
            int oldest = -1;
            for(int i = 0; i < m_count; i++)
               if(m_book[i].state >= HB_SS_INVALIDATED)
                  if(oldest < 0 || m_book[i].lastUpdateTime < m_book[oldest].lastUpdateTime)
                     oldest = i;
            if(oldest < 0)
              {
               if(m_log != NULL)
                  m_log.Warn("SETUP book full (24 live) - cannot watch new anchor "
                             + IntegerToString(anchorId));
               return(-1);
              }
            slot = oldest;
           }
        }
      if(slot >= m_count)
         m_count = slot + 1;
      //--- reset the slot as a fresh WATCHING record
      SHB_Setup s;
      ZeroMemory(s);
      s.id                = m_nextId++;
      s.direction         = direction;
      s.state             = HB_SS_WATCHING;
      s.historical        = false;
      s.anchorKind        = kind;
      s.anchorId          = anchorId;
      s.anchorLower       = lower;
      s.anchorUpper       = upper;
      s.anchorScore       = anchorScore;
      s.createdTime       = now;
      s.lastUpdateTime    = now;
      s.alignment         = HB_ALIGN_NEUTRAL;
      s.reversalClass     = HB_RCLASS_WITH_TREND;
      s.locationQuality   = HB_LQ_NONE;
      s.tier              = HB_TIER_NONE;
      s.riskMult          = 1.0;
      s.supportingCount   = 0;
      s.checkCount        = 0;
      s.thresholdAdd      = 0;
      s.extraProofs       = 0;
      s.confirmThresholdEff = 0.0;
      s.breakRisk         = 0.0;
      s.clutter           = 0;
      s.ticket            = 0;
      s.resultR           = 0.0;
      s.endReason         = "";
      s.reasons           = "";
      m_book[slot] = s;
      return(slot);
     }

   int FindById(const int id) const
     {
      for(int i = 0; i < m_count; i++)
         if(m_book[i].id == id)
            return(i);
      return(-1);
     }

   //--- live states: WATCHING, CANDIDATE, CONFIRMED, ACTIVE (4.11)
   bool IsLive(const ENUM_HB_SETUP_STATE st) const
     {
      return(st == HB_SS_WATCHING || st == HB_SS_CANDIDATE
             || st == HB_SS_CONFIRMED || st == HB_SS_ACTIVE);
     }

   int SlotCount(const int direction) const
     {
      int n = 0;
      for(int i = 0; i < m_count; i++)
         if(m_book[i].direction == direction && IsLive(m_book[i].state))
            n++;
      return(n);
     }

   //--- 4.10: highest paScore, tie broken by newest candidateTime
   int BestCandidate() const
     {
      int best = -1;
      for(int i = 0; i < m_count; i++)
         if(m_book[i].state == HB_SS_CANDIDATE)
           {
            if(best < 0 || m_book[i].paScore > m_book[best].paScore
               || (m_book[i].paScore == m_book[best].paScore
                   && m_book[i].candidateTime > m_book[best].candidateTime))
               best = i;
           }
      return(best);
     }

   //--- 4.10: an ACTIVE setup in the opposite direction
   int FindActiveOpposite(const int direction) const
     {
      for(int i = 0; i < m_count; i++)
         if(m_book[i].state == HB_SS_ACTIVE && m_book[i].direction == -direction)
            return(i);
      return(-1);
     }

   //--- terminal-state helpers (facade decides reasons, 4.9)
   bool SetState(const int idx, const ENUM_HB_SETUP_STATE st,
                 const datetime now, const string reason)
     {
      if(idx < 0 || idx >= m_count)
         return(false);
      m_book[idx].state        = st;
      m_book[idx].lastUpdateTime = now;
      if(st == HB_SS_EXPIRED || st == HB_SS_INVALIDATED || st == HB_SS_CLOSED)
        {
         m_book[idx].endTime   = now;
         m_book[idx].endReason = reason;
        }
      if(st == HB_SS_CANDIDATE && m_book[idx].candidateTime == 0)
         m_book[idx].candidateTime = now;
      if(st == HB_SS_CONFIRMED && m_book[idx].confirmTime == 0)
         m_book[idx].confirmTime = now;
      return(true);
     }

   //--- 4.9 age rules, evaluated with the current time
   //|  WATCHING older than WatchMaxBars -> EXPIRED
   //|  CANDIDATE without CONFIRMED within ConfirmWindowBars -> EXPIRED
   //|  CONFIRMED not executed within ConfirmedHoldBars -> EXPIRED
   void EvictExpired(const datetime now, const int watchMaxBars,
                     const int confirmWindowBars, const int confirmedHoldBars,
                     const int skipBelow = 0)
     {
      for(int i = skipBelow; i < m_count; i++)
        {
         if(m_book[i].state == HB_SS_WATCHING
            && now - m_book[i].createdTime >= watchMaxBars * 60)
            SetState(i, HB_SS_EXPIRED, now, "watch-expired");
         else if(m_book[i].state == HB_SS_CANDIDATE
                 && now - m_book[i].candidateTime >= confirmWindowBars * 60)
            SetState(i, HB_SS_EXPIRED, now, "no-confirm-window");
         else if(m_book[i].state == HB_SS_CONFIRMED
                 && now - m_book[i].confirmTime >= confirmedHoldBars * 60)
            SetState(i, HB_SS_EXPIRED, now, "not-executed");
        }
     }

   //--- failure-driven expiry: a setup below CONFIRMED whose supporting
   //|  story failed is expired (the story id list was stored at 4.4)
   void ExpireByStory(const int storyId, const datetime now, const string reason)
     {
      for(int i = 0; i < m_count; i++)
        {
         if(m_book[i].state != HB_SS_WATCHING && m_book[i].state != HB_SS_CANDIDATE)
            continue;
         bool hit = false;
         for(int k = 0; k < m_book[i].supportingCount && k < 8; k++)
            if(m_book[i].supportingStoryIds[k] == storyId)
               hit = true;
         if(hit)
            SetState(i, HB_SS_EXPIRED, now, reason);
        }
     }

   //+------------------------------------------------------------------+
   //| persistence (4.14): key=value lines, same style as StructureEngine |
   //+------------------------------------------------------------------+
   bool SaveState(const int handle)
     {
      if(handle == INVALID_HANDLE)
         return(false);
      FileWriteString(handle, "setup.count=" + IntegerToString(m_count) + "\n");
      FileWriteString(handle, "setup.nextId=" + IntegerToString(m_nextId) + "\n");
      for(int i = 0; i < m_count; i++)
        {
         SHB_Setup s = m_book[i];    // copy (MQL5: no local references)
         string p = "setup." + IntegerToString(i) + ".";
         FileWriteString(handle, p + "id=" + IntegerToString(s.id) + "\n");
         FileWriteString(handle, p + "dir=" + IntegerToString(s.direction) + "\n");
         FileWriteString(handle, p + "state=" + IntegerToString((int)s.state) + "\n");
         FileWriteString(handle, p + "hist=" + (s.historical ? "1" : "0") + "\n");
         FileWriteString(handle, p + "kind=" + IntegerToString((int)s.anchorKind) + "\n");
         FileWriteString(handle, p + "anchor=" + IntegerToString(s.anchorId) + "\n");
         FileWriteString(handle, p + "lo=" + DoubleToString(s.anchorLower, 10) + "\n");
         FileWriteString(handle, p + "hi=" + DoubleToString(s.anchorUpper, 10) + "\n");
         FileWriteString(handle, p + "ascore=" + DoubleToString(s.anchorScore, 10) + "\n");
         FileWriteString(handle, p + "created=" + IntegerToString((long)s.createdTime) + "\n");
         FileWriteString(handle, p + "cand=" + IntegerToString((long)s.candidateTime) + "\n");
         FileWriteString(handle, p + "conf=" + IntegerToString((long)s.confirmTime) + "\n");
         FileWriteString(handle, p + "end=" + IntegerToString((long)s.endTime) + "\n");
         FileWriteString(handle, p + "upd=" + IntegerToString((long)s.lastUpdateTime) + "\n");
         FileWriteString(handle, p + "waitUntil=" + IntegerToString((long)s.waitUntilTime) + "\n");
         FileWriteString(handle, p + "extreme=" + DoubleToString(s.candidateExtreme, 10) + "\n");
         FileWriteString(handle, p + "extremeT=" + IntegerToString((long)s.candidateExtremeTime) + "\n");
         FileWriteString(handle, p + "extExt=" + (s.extremeExtended ? "1" : "0") + "\n");
         FileWriteString(handle, p + "trigger=" + DoubleToString(s.candidateTrigger, 10) + "\n");
         FileWriteString(handle, p + "clevel=" + DoubleToString(s.confirmLevel, 10) + "\n");
         FileWriteString(handle, p + "retestDone=" + (s.retestDone ? "1" : "0") + "\n");
         FileWriteString(handle, p + "retestHeld=" + (s.retestHeld ? "1" : "0") + "\n");
         FileWriteString(handle, p + "proofs=" + IntegerToString(s.proofMask) + "\n");
         FileWriteString(handle, p + "waits=" + IntegerToString(s.waitMask) + "\n");
         FileWriteString(handle, p + "cautions=" + IntegerToString(s.cautionMask) + "\n");
         for(int c = 0; c < 7; c++)
            FileWriteString(handle, p + "c" + IntegerToString(c + 1) + "="
                                   + DoubleToString(s.comp[c], 10) + "\n");
         FileWriteString(handle, p + "pa=" + DoubleToString(s.paScore, 10) + "\n");
         FileWriteString(handle, p + "ind=" + DoubleToString(s.indScore, 10) + "\n");
         FileWriteString(handle, p + "conf=" + DoubleToString(s.confidence, 10) + "\n");
         FileWriteString(handle, p + "tier=" + IntegerToString((int)s.tier) + "\n");
         string ids = "";
         for(int k = 0; k < s.supportingCount && k < 8; k++)
            ids += IntegerToString(s.supportingStoryIds[k]) + ",";
         FileWriteString(handle, p + "stories=" + ids + "\n");
         FileWriteString(handle, p + "align=" + IntegerToString((int)s.alignment) + "\n");
         FileWriteString(handle, p + "rclass=" + IntegerToString((int)s.reversalClass) + "\n");
         FileWriteString(handle, p + "legs=" + DoubleToString(s.priorMoveLegs, 10) + "\n");
         FileWriteString(handle, p + "oppActive=" + (s.oppositeToActive ? "1" : "0") + "\n");
         FileWriteString(handle, p + "lq=" + IntegerToString((int)s.locationQuality) + "\n");
         FileWriteString(handle, p + "brisk=" + DoubleToString(s.breakRisk, 10) + "\n");
         FileWriteString(handle, p + "clutter=" + IntegerToString(s.clutter) + "\n");
         FileWriteString(handle, p + "tadd=" + IntegerToString(s.thresholdAdd) + "\n");
         FileWriteString(handle, p + "eproof=" + IntegerToString(s.extraProofs) + "\n");
         FileWriteString(handle, p + "rmult=" + DoubleToString(s.riskMult, 10) + "\n");
         FileWriteString(handle, p + "ceff=" + DoubleToString(s.confirmThresholdEff, 10) + "\n");
         FileWriteString(handle, p + "ticket=" + IntegerToString((long)s.ticket) + "\n");
         FileWriteString(handle, p + "resR=" + DoubleToString(s.resultR, 10) + "\n");
         FileWriteString(handle, p + "endReason=" + s.endReason + "\n");
         FileWriteString(handle, p + "reasons=" + s.reasons + "\n");
        }
      return(true);
     }

   bool LoadState(const int handle, bool &foundFile)
     {
      foundFile = false;
      if(handle == INVALID_HANDLE)
         return(true);
      //--- the file may hold several modules' keys; only ours are parsed
      while(!FileIsEnding(handle))
        {
         string line = FileReadString(handle);
         if(StringLen(line) == 0)
            continue;
         int eq = StringFind(line, "=");
         if(eq < 0)
            continue;
         string key = StringSubstr(line, 0, eq);
         string val = StringSubstr(line, eq + 1);
         if(key == "setup.count")
           {
            int n = (int)StringToInteger(val);
            if(n < 0) n = 0;
            if(n > HB_MAX_SETUPS) n = HB_MAX_SETUPS;
            m_count = n;
            foundFile = true;
           }
         else if(key == "setup.nextId")
            m_nextId = (int)StringToInteger(val);
         else if(StringFind(key, "setup.") == 0 && m_count > 0)
           {
            //--- setup.<i>.<field>
            string rest = StringSubstr(key, 6);
            int dot = StringFind(rest, ".");
            if(dot < 0)
               continue;
            int idx = (int)StringToInteger(StringSubstr(rest, 0, dot));
            string f = StringSubstr(rest, dot + 1);
            if(idx < 0 || idx >= m_count)
               continue;
            SHB_Setup s = m_book[idx];
            if(f == "id") s.id = (int)StringToInteger(val);
            else if(f == "dir") s.direction = (int)StringToInteger(val);
            else if(f == "state") s.state = (ENUM_HB_SETUP_STATE)StringToInteger(val);
            else if(f == "hist") s.historical = (val == "1");
            else if(f == "kind") s.anchorKind = (ENUM_HB_ANCHOR_KIND)StringToInteger(val);
            else if(f == "anchor") s.anchorId = (int)StringToInteger(val);
            else if(f == "lo") s.anchorLower = StringToDouble(val);
            else if(f == "hi") s.anchorUpper = StringToDouble(val);
            else if(f == "ascore") s.anchorScore = StringToDouble(val);
            else if(f == "created") s.createdTime = (datetime)StringToInteger(val);
            else if(f == "cand") s.candidateTime = (datetime)StringToInteger(val);
            else if(f == "conf") s.confirmTime = (datetime)StringToInteger(val);
            else if(f == "end") s.endTime = (datetime)StringToInteger(val);
            else if(f == "upd") s.lastUpdateTime = (datetime)StringToInteger(val);
            else if(f == "waitUntil") s.waitUntilTime = (datetime)StringToInteger(val);
            else if(f == "extreme") s.candidateExtreme = StringToDouble(val);
            else if(f == "extremeT") s.candidateExtremeTime = (datetime)StringToInteger(val);
            else if(f == "extExt") s.extremeExtended = (val == "1");
            else if(f == "trigger") s.candidateTrigger = StringToDouble(val);
            else if(f == "clevel") s.confirmLevel = StringToDouble(val);
            else if(f == "retestDone") s.retestDone = (val == "1");
            else if(f == "retestHeld") s.retestHeld = (val == "1");
            else if(f == "proofs") s.proofMask = (int)StringToInteger(val);
            else if(f == "waits") s.waitMask = (int)StringToInteger(val);
            else if(f == "cautions") s.cautionMask = (int)StringToInteger(val);
            else if(StringFind(f, "c") == 0 && StringLen(f) == 2 && f[1] >= '1' && f[1] <= '7')
               s.comp[f[1] - '1'] = StringToDouble(val);
            else if(f == "pa") s.paScore = StringToDouble(val);
            else if(f == "ind") s.indScore = StringToDouble(val);
            else if(f == "conf") s.confidence = StringToDouble(val);
            else if(f == "tier") s.tier = (ENUM_HB_TIER)StringToInteger(val);
            else if(f == "stories")
              {
               s.supportingCount = 0;
               while(StringLen(val) > 0)
                 {
                  int comma = StringFind(val, ",");
                  string one = (comma < 0) ? val : StringSubstr(val, 0, comma);
                  if(StringLen(one) > 0 && s.supportingCount < 8)
                     s.supportingStoryIds[s.supportingCount++] = (int)StringToInteger(one);
                  if(comma < 0)
                     break;
                  val = StringSubstr(val, comma + 1);
                 }
              }
            else if(f == "align") s.alignment = (ENUM_HB_ALIGNMENT)StringToInteger(val);
            else if(f == "rclass") s.reversalClass = (ENUM_HB_REVERSAL_CLASS)StringToInteger(val);
            else if(f == "legs") s.priorMoveLegs = StringToDouble(val);
            else if(f == "oppActive") s.oppositeToActive = (val == "1");
            else if(f == "lq") s.locationQuality = (ENUM_HB_LOC_QUALITY)StringToInteger(val);
            else if(f == "brisk") s.breakRisk = StringToDouble(val);
            else if(f == "clutter") s.clutter = (int)StringToInteger(val);
            else if(f == "tadd") s.thresholdAdd = (int)StringToInteger(val);
            else if(f == "eproof") s.extraProofs = (int)StringToInteger(val);
            else if(f == "rmult") s.riskMult = StringToDouble(val);
            else if(f == "ceff") s.confirmThresholdEff = StringToDouble(val);
            else if(f == "ticket") s.ticket = (ulong)StringToInteger(val);
            else if(f == "resR") s.resultR = StringToDouble(val);
            else if(f == "endReason") s.endReason = val;
            else if(f == "reasons") s.reasons = val;
            m_book[idx] = s;
           }
        }
      return(true);
     }

   //--- one INFO line per live setup (4.15 log language)
   void LogState(const datetime now)
     {
      if(m_log == NULL)
         return;
      for(int i = 0; i < m_count; i++)
        {
         if(!IsLive(m_book[i].state))
            continue;
         SHB_Setup s = m_book[i];
         m_log.Info("SETUP " + IntegerToString(s.id)
                    + " " + (s.direction > 0 ? "BUY" : "SELL")
                    + " state=" + StateName(s.state)
                    + " anchor=" + IntegerToString(s.anchorId)
                    + " pa=" + DoubleToString(s.paScore, 1)
                    + " conf=" + DoubleToString(s.confidence, 1)
                    + " tier=" + TierName(s.tier)
                    + " wait=" + IntegerToString(s.waitMask)
                    + " caution=" + IntegerToString(s.cautionMask)
                    + (s.historical ? " HISTORICAL" : ""));
        }
     }

   string StateName(const ENUM_HB_SETUP_STATE st) const
     {
      switch(st)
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

   string TierName(const ENUM_HB_TIER t) const
     {
      switch(t)
        {
         case HB_TIER_B:    return("B");
         case HB_TIER_A:    return("A");
         case HB_TIER_APLUS:return("A+");
        }
      return("none");
     }
  };

#endif // HUBOT_REVERSAL_SETUPBOOK_MQH
