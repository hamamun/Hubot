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
   bool                   m_hasSessionSchedule;

   bool   HasTradingSessions() const
     {
      if(m_prof == NULL)
         return(false);
      for(int day = 0; day < 7; day++)
        {
         const ENUM_DAY_OF_WEEK dow = (ENUM_DAY_OF_WEEK)day;
         datetime sessionFrom = 0, sessionTo = 0;
         if(SymbolInfoSessionTrade(m_prof.Symbol(), dow, 0,
                                   sessionFrom, sessionTo))
            return(true);
        }
      return(false);
     }

   //--- all session boundaries (start, end) within the requested time range
   bool   Boundaries(const datetime from, const datetime to,
                     datetime &starts[], datetime &ends[])
     {
      ArrayResize(starts, 0);
      ArrayResize(ends, 0);
      if(to <= from)
         return(false);
      MqlDateTime firstDay;
      if(!TimeToStruct(from, firstDay))
         return(false);
      const int secondsIntoDay = firstDay.hour * 3600 + firstDay.min * 60 + firstDay.sec;
      const datetime firstMidnight = from - secondsIntoDay;
      const int dayCount = (int)((to - firstMidnight + 86399) / 86400);
      for(int d = 0; d <= dayCount; d++)
        {
         const ENUM_DAY_OF_WEEK dow = (ENUM_DAY_OF_WEEK)((firstDay.day_of_week + d) % 7);
         const datetime dayStart = firstMidnight + (datetime)d * 86400;
         for(uint session = 0; session < 16; session++)
           {
            datetime sessionFrom = 0, sessionTo = 0;
            if(!SymbolInfoSessionTrade(m_prof.Symbol(), dow, session, sessionFrom, sessionTo))
               break;                      // no more sessions that day
            //--- SymbolInfoSessionTrade returns seconds from midnight in datetime slots.
            datetime st = dayStart + sessionFrom;
            datetime nx = dayStart + sessionTo;
            if(nx <= st)
               nx += 86400;                 // overnight session crosses midnight
            if(nx > from && st < to)
              {
               const int n = ArraySize(starts);
               ArrayResize(starts, n + 1);
               starts[n] = st;
               ArrayResize(ends, n + 1);
               ends[n] = nx;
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
      m_hasSessionSchedule = HasTradingSessions();
     }

   //--- Dashboard-only schedule capability; does not advance clock state.
   bool HasSessionSchedule() const
     {
      return(m_hasSessionSchedule);
     }

   //--- Part 9 read-only session check for the dashboard.
   bool IsMarketOpenNow()
     {
      if(m_prof == NULL)
         return(false);
      datetime now = TimeTradeServer();
      if(now <= 0)
         now = TimeCurrent();
      if(now <= 0)
         return(false);
      datetime starts[], ends[];
      if(!Boundaries(now - 86400, now + 86400, starts, ends))
         return(false);
      for(int i = 0; i < ArraySize(starts); i++)
         if(now >= starts[i] && now < ends[i])
            return(true);
      return(false);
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
      MqlCalendarValue values[];
      const datetime from = TimeCurrent() - 900;
      const datetime to   = TimeCurrent() + 900;
      const int valueCount = CalendarValueHistory(values, from, to, "", "");
      const int count = (valueCount < ArraySize(values) ? valueCount : ArraySize(values));
      for(int i = 0; i < count; i++)
        {
         MqlCalendarEvent event;
         if(!CalendarEventById(values[i].event_id, event) ||
            event.importance != CALENDAR_IMPORTANCE_HIGH)
            continue;
         string currency = "";
         MqlCalendarCountry country;
         if(CalendarCountryById(event.country_id, country))
            currency = country.currency;
         bool titleHit = false;
         string lower = event.name;
         StringToLower(lower);
         if(StringFind(lower, "war") >= 0 ||
            StringFind(lower, "attack") >= 0 ||
            StringFind(lower, "crash") >= 0)
            titleHit = true;
         if(currency == "USD" || titleHit)
           {
            m_newsCacheVal = true;
            break;
           }
        }
      return(m_newsCacheVal);
     }
  };

#endif // HUBOT_MARKETCLOCK_MQH
