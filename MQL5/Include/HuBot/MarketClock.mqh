//+------------------------------------------------------------------+
//| MarketClock.mqh  -  Part 7 (7.1.4)                                |
//| The broker's clock is not the exchange clock: sessions, closures  |
//| and the news window come from the broker's own session table.     |
//|   NextClosure()          - next session end                       |
//|   NextSession()          - next session start                     |
//|   IsInsideLongClosure()  - now inside a gap of 12h or more        |
//|   NewsRestrictedNow()    - high-impact USD / war-attack-crash      |
//|                            events within 15 minutes               |
//+------------------------------------------------------------------+
#ifndef HUBOT_MARKETCLOCK_MQH
#define HUBOT_MARKETCLOCK_MQH

#include "Config.mqh"
#include "Logger.mqh"
#include "InstrumentProfile.mqh"
#include "ParamLibrary.mqh"

class CHB_MarketClock
  {
private:
   CHB_InstrumentProfile *m_prof;
   CHB_ParamLibrary      *m_lib;
   SHB_Params           m_p;             // cached Get(class, M5)
   CHB_Logger            *m_log;
   bool                   m_newsTesterLogged;  // OPEN-11: log the tester skip once
   datetime               m_newsCacheAt;
   bool                   m_newsCacheVal;

   //--- all session boundaries (start, end) within [from, to] across two weeks
   bool   Boundaries(const datetime from, const datetime to,
                     datetime &starts[], datetime &ends[])
     {
      ArrayResize(starts, 0);
      ArrayResize(ends, 0);
      for(int d = 0; d < 14; d++)
        {
         const ENUM_DAY_OF_WEEK dow = (ENUM_DAY_OF_WEEK)(((int)TimeDayOfWeek(from) + d) % 7);
         for(uint s = 0; s < 16; s++)
           {
            datetime st = 0, nx = 0;
            if(!SymbolInfoSessionTrade(m_prof.Symbol(), dow, s, st, nx))
               break;                      // no more sessions that day
            if(nx > from && st < to)
              {
               int n1 = ArraySize(starts);
               ArrayResize(starts, n1 + 1);
               starts[n1] = st;
               int n2 = ArraySize(ends);
               ArrayResize(ends, n2 + 1);
               ends[n2] = nx;
              }
           }
        }
      return(ArraySize(starts) > 0);
     }

public:
   void Init(CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib, CHB_Logger *log)
     {
      m_prof = prof;
      m_lib  = lib;
      m_p    = m_lib.Get(prof.Class(), PERIOD_M5);
      m_log  = log;
      m_newsTesterLogged = false;
      m_newsCacheAt      = 0;
      m_newsCacheVal     = false;
     }

   //--- next session end after now (the next closure)
   bool NextClosure(datetime &when)
     {
      when = 0;
      datetime starts[], ends[];
      if(!Boundaries(TimeCurrent() - 86400, TimeCurrent() + 30 * 86400, starts, ends))
         return(false);
      bool found = false;
      for(int i = 0; i < ArraySize(ends); i++)
         if(ends[i] > TimeCurrent() && (!found || ends[i] < when))
           {
            when = ends[i];
            found = true;
           }
      return(found);
     }

   //--- next session start after now
   bool NextSession(datetime &when)
     {
      when = 0;
      datetime starts[], ends[];
      if(!Boundaries(TimeCurrent() - 86400, TimeCurrent() + 30 * 86400, starts, ends))
         return(false);
      bool found = false;
      for(int i = 0; i < ArraySize(starts); i++)
         if(starts[i] > TimeCurrent() && (!found || starts[i] < when))
           {
            when = starts[i];
            found = true;
           }
      return(found);
     }

   //--- inside a gap of longClosureHours or more
   bool IsInsideLongClosure(const datetime now)
     {
      datetime starts[], ends[];
      if(!Boundaries(now - 86400, now + 86400, starts, ends))
         return(false);
      datetime prevEnd = 0, nextStart = 0;
      for(int i = 0; i < ArraySize(ends); i++)
         if(ends[i] <= now && ends[i] > prevEnd)
            prevEnd = ends[i];
      for(int i = 0; i < ArraySize(starts); i++)
         if(starts[i] > now && (nextStart == 0 || starts[i] < nextStart))
            nextStart = starts[i];
      if(prevEnd == 0 || nextStart == 0)
         return(false);
      const double gapH = (double)(nextStart - prevEnd) / 3600.0;
      return(gapH >= (double)m_p.longClosureHours);
     }

   //--- CLOSURE_WINDOW lead: a session ends within 90 minutes, or a
   //--- gap of 12h+ starts within 15 minutes (7.3.1)
   bool ClosureWindowNow(int &minutesLeft)
     {
      minutesLeft = 0;
      datetime when = 0;
      if(!NextClosure(when))
         return(false);
      const int mins = (int)((when - TimeCurrent()) / 60);
      if(mins < 0)
         return(false);
      bool hit = (mins <= m_p.noEntryBeforeClosureMin);
      //--- the long-gap variant: same boundary, 15-minute lead
      if(!hit && mins <= 15 && IsInsideLongClosure(when + 1))
         hit = true;
      if(hit)
         minutesLeft = mins;
      return(hit);
     }

   //--- 7.2.1 / 7.4.1: the news window (OPEN-11: live only, tester skips)
   bool NewsRestrictedNow()
     {
      if(MQL_TESTER)
        {
         if(!m_newsTesterLogged && m_log != NULL)
           {
            m_log.Info("news: calendar unavailable in tester - skipped (OPEN-11)");
            m_newsTesterLogged = true;
           }
         return(false);
        }
      if(TimeCurrent() - m_newsCacheAt < 15)
         return(m_newsCacheVal);
      m_newsCacheAt  = TimeCurrent();
      m_newsCacheVal = false;
      string     names[], countries[];
      ENUM_CALENDAR_IMPORTANCE imps[];
      ENUM_CALENDAR_EVENT_TYPE  types[];
      const datetime from = TimeCurrent() - 900;
      const datetime to   = TimeCurrent() + 900;
      if(CalendarValueHistory(from, to, names, countries, imps, types))
        {
         for(int i = 0; i < ArraySize(names); i++)
           {
            if(imps[i] != CALENDAR_IMPORTANCE_HIGH)
               continue;
            bool titleHit = false;
            string lower = names[i];
            StringToLower(lower);
            if(StringFind(lower, "war") >= 0 ||
               StringFind(lower, "attack") >= 0 ||
               StringFind(lower, "crash") >= 0)
               titleHit = true;
            if(countries[i] == "USD" || titleHit)
              {
               m_newsCacheVal = true;
               break;
              }
           }
        }
      return(m_newsCacheVal);
     }
  };

#endif // HUBOT_MARKETCLOCK_MQH
