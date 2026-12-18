//+------------------------------------------------------------------+
//| MQL5/Include/HuBot/Dashboard.mqh                                 |
//| Part 9: read-only chart dashboard (K2).                           |
//| The panel reads module snapshots only; it never changes a trade,  |
//| forecast, risk state, or strategy decision.                       |
//+------------------------------------------------------------------+
#ifndef HUBOT_DASHBOARD_MQH
#define HUBOT_DASHBOARD_MQH

#include <HuBot\Config.mqh>
#include <HuBot\Logger.mqh>
#include <HuBot\InstrumentProfile.mqh>
#include <HuBot\ParamLibrary.mqh>
#include <HuBot\Calibrator.mqh>
#include <HuBot\StructureEngine.mqh>
#include <HuBot\Confirmations\ConfAggregator.mqh>
#include <HuBot\Broker.mqh>
#include <HuBot\TradeManager.mqh>
#include <HuBot\RiskManager.mqh>
#include <HuBot\TradeLedger.mqh>
#include <HuBot\MarketClock.mqh>

#define HB_DASH_PREFIX       "HB_DASH_"
#define HB_DASH_ROWS         18
#define HB_DASH_MAX_PARTS    9
#define HB_DASH_SEPARATORS   5
#define HB_DASH_PAD_X        10
#define HB_DASH_PAD_Y        10
#define HB_DASH_ROW_GAP      4
#define HB_DASH_SEP_GAP      7
#define HB_DASH_SPLIT_GAP    1
#define HB_DASH_ORIGIN_X     12
#define HB_DASH_ORIGIN_Y     12
#define HB_DASH_BG           C'0,43,54'
#define HB_DASH_TEXT         C'131,148,150'
#define HB_DASH_SEPARATOR    C'46,81,90'
#define HB_DASH_GREEN        C'38,166,91'
#define HB_DASH_RED          C'229,72,77'
#define HB_DASH_FONT         "Segoe UI"
// TextGetSize can under-measure chart-label text on scaled MT5 displays.
// Apply a conservative width correction to both panel sizing and segment advances.
#define HB_DASH_WIDTH_SCALE  1.95

enum ENUM_HB_DASH_ROW
  {
   HB_DASH_HEADER = 0,
   HB_DASH_SYMBOL,
   HB_DASH_SETTINGS_TITLE,
   HB_DASH_SETTINGS_VALUE,
   HB_DASH_MARKET_TITLE,
   HB_DASH_MARKET_VALUE,
   HB_DASH_FORECAST_TITLE,
   HB_DASH_FORECAST_SIDE,
   HB_DASH_FORECAST_DETAILS,
   HB_DASH_TRADE_TITLE,
   HB_DASH_TRADE_SIDE,
   HB_DASH_TRADE_DETAILS,
   HB_DASH_TRADE_BARS,
   HB_DASH_EVENTS_TITLE,
   HB_DASH_FORECAST_EVENT,
   HB_DASH_TRADING_EVENT,
   HB_DASH_HISTORY_TITLE,
   HB_DASH_HISTORY_VALUE
  };

//+------------------------------------------------------------------+
//| CHB_Dashboard                                                     |
//+------------------------------------------------------------------+
class CHB_Dashboard
  {
private:
   CHB_InstrumentProfile *m_prof;
   CHB_ParamLibrary      *m_lib;
   CHB_Calibrator        *m_cal;
   CHB_StructureEngine   *m_struct;
   CHB_ConfAggregator    *m_conf;
   CHB_Logger            *m_log;
   CHB_TradeManager      *m_tm;
   CHB_RiskManager       *m_risk;
   CHB_IBroker           *m_broker;
   CHB_TradeLedger       *m_ledger;
   CHB_MarketClock        m_clock;

   bool                   m_allowTrading;
   bool                   m_disableRisk;
   bool                   m_initialized;
   bool                   m_haveRefreshed;
   bool                   m_forceRefreshPending;
   uint                   m_lastRefreshMs;
   int                    m_panelWidth;
   int                    m_panelHeight;
   int                    m_fontHeight10;
   int                    m_fontHeight11;

   string                 m_panelName;
   string                 m_sepName[HB_DASH_SEPARATORS];
   string                 m_labelName[HB_DASH_ROWS][HB_DASH_MAX_PARTS];
   string                 m_boldName[HB_DASH_ROWS];
   int                    m_partCount[HB_DASH_ROWS];
   string                 m_partText[HB_DASH_ROWS][HB_DASH_MAX_PARTS];
   color                  m_partColor[HB_DASH_ROWS][HB_DASH_MAX_PARTS];
   string                 m_drawnText[HB_DASH_ROWS][HB_DASH_MAX_PARTS];
   color                  m_drawnColor[HB_DASH_ROWS][HB_DASH_MAX_PARTS];
   string                 m_drawnBoldText[HB_DASH_ROWS];
   string                 m_cachedRowFull[HB_DASH_ROWS];
   int                    m_rowWidth[HB_DASH_ROWS];
   int                    m_rowHeight[HB_DASH_ROWS];
   int                    m_partWidth[HB_DASH_ROWS][HB_DASH_MAX_PARTS];
   int                    m_rowY[HB_DASH_ROWS];
   int                    m_sepY[HB_DASH_SEPARATORS];
   int                    m_labelX[HB_DASH_ROWS][HB_DASH_MAX_PARTS];
   int                    m_labelY[HB_DASH_ROWS][HB_DASH_MAX_PARTS];
   int                    m_boldX[HB_DASH_ROWS];
   int                    m_boldY[HB_DASH_ROWS];

   datetime               m_forecastEventTime;
   string                 m_forecastEventText;
   datetime               m_tradingEventTime;
   string                 m_tradingEventText;
   bool                   m_historyCached;
   datetime               m_historyDay;
   int                    m_historySignals;
   int                    m_historyWins;
   int                    m_historyLosses;
   double                 m_historyNet;
   datetime               m_latestClose;
   SHB_TradeRecord        m_latestRecord;

   int PartCount(const int row) const
     {
      if(row == HB_DASH_FORECAST_DETAILS) return(5);
      if(row == HB_DASH_TRADE_SIDE)        return(2);
      if(row == HB_DASH_TRADE_DETAILS)     return(9);
      if(row == HB_DASH_HISTORY_VALUE)     return(2);
      return(1);
     }

   int FontSize(const int row) const
     {
      if(row == HB_DASH_HEADER || row == HB_DASH_SETTINGS_TITLE
         || row == HB_DASH_MARKET_TITLE || row == HB_DASH_FORECAST_TITLE
         || row == HB_DASH_TRADE_TITLE || row == HB_DASH_EVENTS_TITLE
         || row == HB_DASH_HISTORY_TITLE)
         return(11);
      return(10);
     }

   bool IsHeader(const int row) const
     {
      return(row == HB_DASH_HEADER || row == HB_DASH_SETTINGS_TITLE
             || row == HB_DASH_MARKET_TITLE || row == HB_DASH_FORECAST_TITLE
             || row == HB_DASH_TRADE_TITLE || row == HB_DASH_EVENTS_TITLE
             || row == HB_DASH_HISTORY_TITLE);
     }

   int SeparatorAfterRow(const int row) const
     {
      if(row == HB_DASH_SYMBOL)          return(0);
      if(row == HB_DASH_SETTINGS_VALUE)  return(1);
      if(row == HB_DASH_MARKET_VALUE)    return(2);
      if(row == HB_DASH_FORECAST_DETAILS)return(3);
      if(row == HB_DASH_TRADE_BARS)      return(4);
      return(-1);
     }

   bool MeasureText(const string text, const int fontSize, int &width, int &height)
     {
      uint w = 0, h = 0;
      TextSetFont(HB_DASH_FONT, fontSize, 0, 0);
      const bool ok = TextGetSize(text, w, h);
      if(!ok)
        {
         // The call above is still made for every changed row. This fallback
         // is only defensive for terminals that report a font-measure failure.
         width  = StringLen(text) * fontSize;
         height = fontSize + 3;
        }
      else
        {
         width  = (int)w;
         height = (int)h;
        }
      width = (int)MathCeil((double)width * HB_DASH_WIDTH_SCALE);
      return(ok);
     }

   bool CreateRectLabel(const string name, const color fill, const int x,
                        const int y, const int width, const int height)
     {
      if(!ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0.0))
         return(false);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, name, OBJPROP_XSIZE, width);
      ObjectSetInteger(0, name, OBJPROP_YSIZE, height);
      ObjectSetInteger(0, name, OBJPROP_BGCOLOR, fill);
      ObjectSetInteger(0, name, OBJPROP_COLOR, fill);
      ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 0);
      return(true);
     }

   bool CreateTextLabel(const string name, const int fontSize)
     {
      if(!ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0.0))
         return(false);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 0);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 0);
      ObjectSetInteger(0, name, OBJPROP_COLOR, HB_DASH_TEXT);
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
      ObjectSetString(0, name, OBJPROP_FONT, HB_DASH_FONT);
      // Empty OBJ_LABEL text can leave MetaTrader's default "Label" visible.
      ObjectSetString(0, name, OBJPROP_TEXT, " ");
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 2);
      return(true);
     }

   bool CreateObjects()
     {
      ObjectsDeleteAll(0, HB_DASH_PREFIX);
      const string prefix = HB_DASH_PREFIX;
      m_panelName = prefix + "PANEL";
      if(!CreateRectLabel(m_panelName, HB_DASH_BG, HB_DASH_ORIGIN_X,
                          HB_DASH_ORIGIN_Y, 1, 1))
         return(false);
      for(int s = 0; s < HB_DASH_SEPARATORS; s++)
        {
         m_sepName[s] = prefix + "SEP_" + IntegerToString(s);
         if(!CreateRectLabel(m_sepName[s], HB_DASH_SEPARATOR,
                             HB_DASH_ORIGIN_X + HB_DASH_PAD_X,
                             HB_DASH_ORIGIN_Y + HB_DASH_PAD_Y,
                             1, 1))
            return(false);
        }
      for(int row = 0; row < HB_DASH_ROWS; row++)
        {
         for(int part = 0; part < m_partCount[row]; part++)
           {
            m_labelName[row][part] = prefix + "L_"
                                     + IntegerToString(row) + "_"
                                     + IntegerToString(part);
            if(!CreateTextLabel(m_labelName[row][part], FontSize(row)))
               return(false);
           }
         if(IsHeader(row))
           {
            m_boldName[row] = prefix + "B_" + IntegerToString(row);
            if(!CreateTextLabel(m_boldName[row], FontSize(row)))
               return(false);
           }
        }
      return(true);
     }

   void ClearRows()
     {
      for(int row = 0; row < HB_DASH_ROWS; row++)
         for(int part = 0; part < HB_DASH_MAX_PARTS; part++)
           {
            m_partText[row][part]  = "";
            m_partColor[row][part] = HB_DASH_TEXT;
           }
     }

   void SetPart(const int row, const int part, const string text, const color clr)
     {
      if(row < 0 || row >= HB_DASH_ROWS || part < 0
         || part >= m_partCount[row] || part >= HB_DASH_MAX_PARTS)
         return;
      m_partText[row][part]  = text;
      m_partColor[row][part] = clr;
     }

   void SetSingle(const int row, const string text)
     {
      SetPart(row, 0, text, HB_DASH_TEXT);
     }

   color DirectionColor(const int direction) const
     {
      return(direction > 0 ? HB_DASH_GREEN : HB_DASH_RED);
     }

   color ValueColor(const double value) const
     {
      if(value > 0.0000001) return(HB_DASH_GREEN);
      if(value < -0.0000001) return(HB_DASH_RED);
      return(HB_DASH_TEXT);
     }

   string CurrencyToken() const
     {
      const string ccy = AccountInfoString(ACCOUNT_CURRENCY);
      if(ccy == "USD") return("$");
      if(ccy == "EUR") return("€");
      if(ccy == "GBP") return("£");
      if(ccy == "JPY") return("¥");
      if(ccy == "CAD") return("C$");
      if(ccy == "AUD") return("A$");
      if(ccy == "NZD") return("NZ$");
      if(ccy == "BDT") return("৳");
      if(ccy == "")    return(" ");
      return(ccy + " ");
     }

   string FormatMoney(const double value) const
     {
      const string sign = (value >= 0.0 ? "+" : "-");
      return(sign + CurrencyToken() + DoubleToString(MathAbs(value), 2));
     }

   string FormatPrice(const double value) const
     {
      if(value <= 0.0)
         return("—");
      const int digits = (m_prof != NULL ? m_prof.Digits()
                                          : (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
      return(DoubleToString(value, digits));
     }

   string FormatSide(const int direction) const
     {
      return(direction > 0 ? "BUY" : "SELL");
     }

   double SignedAtPrice(const double entry, const double price,
                        const int direction, const double lots) const
     {
      if(entry <= 0.0 || price <= 0.0 || direction == 0 || lots <= 0.0)
         return(0.0);
      const double tickSize = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_SIZE);
      const double tickValue = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_VALUE);
      if(tickSize <= 0.0 || tickValue <= 0.0)
         return(0.0);
      return((price - entry) * (double)direction / tickSize * tickValue * lots);
     }

   double ScaledAtPrice(const double entry, const double price, const int direction,
                        const double lots, const double riskMoney,
                        const double initialRiskDistance) const
     {
      const double money = SignedAtPrice(entry, price, direction, lots);
      if(MathAbs(money) > 0.0000001 || riskMoney <= 0.0
         || initialRiskDistance <= 0.0 || entry <= 0.0 || price <= 0.0)
         return(money);
      const double signedDistance = (price - entry) * (double)direction;
      return((signedDistance >= 0.0 ? 1.0 : -1.0) * riskMoney
             * MathAbs(price - entry) / initialRiskDistance);
     }

   double InitialRiskDistance(const SHB_TradeState &trade) const
     {
      if(trade.plan.stopDist > 0.0)
         return(trade.plan.stopDist);
      // An adopted position may only expose its current (possibly trailed)
      // stop. Reconstruct the original distance from its stored initial risk.
      if(trade.riskMoney > 0.0 && trade.lots > 0.0)
        {
         const double tickSize = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_SIZE);
         const double tickValue = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_TRADE_TICK_VALUE);
         if(tickSize > 0.0 && tickValue > 0.0)
            return(trade.riskMoney * tickSize / (tickValue * trade.lots));
        }
      if(trade.plan.entry > 0.0 && trade.plan.sl > 0.0)
         return(MathAbs(trade.plan.entry - trade.plan.sl));
      return(0.0);
     }

   bool IsMarketOpen(const datetime now)
     {
      if(m_prof == NULL)
         return(false);
      if(m_clock.IsMarketOpenNow())
         return(true);
      // A recent quote is only a fallback when the broker publishes no
      // schedule at all; it must not override a scheduled market closure.
      if(m_clock.HasSessionSchedule())
         return(false);
      MqlTick tick;
      ZeroMemory(tick);
      if(SymbolInfoTick(m_prof.Symbol(), tick) && tick.time > 0 && now >= tick.time
         && now - tick.time <= 60)
         return(true);
      return(false);
     }

   string TradingStatus(const datetime now)
     {
      if(m_risk != NULL && m_risk.DashboardPaused())
         return("PAUSED");
      if(m_allowTrading && (!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)
                            || !AccountInfoInteger(ACCOUNT_TRADE_ALLOWED)))
         return("PAUSED");
      if(m_prof != NULL && m_prof.TradeMode() == SYMBOL_TRADE_MODE_CLOSEONLY)
         return("PAUSED");
      if(m_prof != NULL && m_prof.TradeMode() == SYMBOL_TRADE_MODE_DISABLED)
         return("CLOSED");
      if(!IsMarketOpen(now))
         return("PAUSED"); // market closure prevents new trading (K2.4)
      return("OPEN");
     }

   bool ReadActiveTrade(SHB_TradeState &out)
     {
      if(m_broker == NULL)
         return(false);
      SHB_TradeState found[];
      const int count = m_broker.Trades(found);
      if(count <= 0)
         return(false);
      int best = -1;
      datetime bestTime = 0;
      for(int i = 0; i < count; i++)
        {
         const SHB_TradeState candidate = found[i];
         if(candidate.ticket == 0)
            continue;
         const datetime eventTime = (candidate.kind == HB_TK_POSITION
                                     && candidate.fillTime > 0)
                                    ? candidate.fillTime : candidate.sentTime;
         if(best < 0 || eventTime >= bestTime)
           {
            best = i;
            bestTime = eventTime;
           }
        }
      if(best < 0)
         return(false);
      const SHB_TradeState raw = found[best];  // local copy; no array refs
      out = raw;
      if(m_tm != NULL && raw.setupId >= 0)
        {
         SHB_TradeState managed;
         ZeroMemory(managed);
         if(m_tm.GetStateBySetup(raw.setupId, managed))
           {
            managed.ticket = raw.ticket;
            managed.kind = raw.kind;
            managed.direction = raw.direction;
            if(raw.lots > 0.0) managed.lots = raw.lots;
            if(raw.entryActual > 0.0) managed.entryActual = raw.entryActual;
            managed.slCurrent = raw.slCurrent;
            managed.tp = raw.tp;
            if(raw.sentTime > 0) managed.sentTime = raw.sentTime;
            if(raw.fillTime > 0) managed.fillTime = raw.fillTime;
            managed.paper = raw.paper;
            out = managed;
           }
        }
      return(true);
     }

   double LiveProfit(const SHB_TradeState &trade, const double bid, const double ask) const
     {
      if(trade.kind != HB_TK_POSITION)
         return(0.0);
      if(!trade.paper && trade.ticket > 0 && PositionSelectByTicket(trade.ticket))
        {
         // CHB_OrderExecutor sends and enumerates real trades with this exact
         // broker magic; Controller::m_magic is the separate state/lock key.
         if(PositionGetInteger(POSITION_MAGIC) == HB_MAGIC_BASE
            && PositionGetString(POSITION_SYMBOL) == m_prof.Symbol())
            return(PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP));
        }
      const double closePrice = (trade.direction > 0 ? bid : ask);
      return(ScaledAtPrice(trade.entryActual, closePrice, trade.direction,
                           trade.lots, trade.riskMoney, InitialRiskDistance(trade)));
     }

   int BarsHeld(const SHB_TradeState &trade) const
     {
      if(trade.kind != HB_TK_POSITION || trade.fillTime <= 0)
         return(0);
      const int shift = iBarShift(m_prof.Symbol(), PERIOD_M5, trade.fillTime, false);
      if(shift < 0)
         return(0);
      return(shift);                     // increments when a filled M5 bar closes
     }

   void BuildHistory(int &signals, int &wins, int &losses, double &net,
                     datetime &latestClose, SHB_TradeRecord &latestRecord,
                     const bool forceUpdate)
     {
      datetime now = TimeTradeServer();
      if(now <= 0)
         now = TimeCurrent();
      MqlDateTime dt;
      ZeroMemory(dt);
      TimeToStruct(now, dt);
      const datetime dayStart = now - dt.hour * 3600 - dt.min * 60 - dt.sec;
      if(!m_historyCached || forceUpdate || m_historyDay != dayStart)
        {
         m_historySignals = 0;
         m_historyWins = 0;
         m_historyLosses = 0;
         m_historyNet = 0.0;
         m_latestClose = 0;
         ZeroMemory(m_latestRecord);
         if(m_ledger != NULL && now > 0)
           {
            SHB_TradeRecord records[];
            const datetime eventWindowStart = now - (datetime)(30 * 86400);
            m_ledger.Closed(eventWindowStart, now, records);
            for(int i = 0; i < ArraySize(records); i++)
              {
               const SHB_TradeRecord row = records[i];  // local copy; no array refs
               if(row.closeTime >= dayStart && row.closeTime <= now)
                 {
                  m_historySignals++;
                  m_historyNet += row.profit;
                  if(row.profit > 0.0) m_historyWins++;
                  else if(row.profit < 0.0) m_historyLosses++;
                 }
               if(row.closeTime >= m_latestClose)
                 {
                  m_latestClose = row.closeTime;
                  m_latestRecord = row;
                 }
              }
           }
         m_historyDay = dayStart;
         m_historyCached = true;
        }
      signals = m_historySignals;
      wins = m_historyWins;
      losses = m_historyLosses;
      net = m_historyNet;
      latestClose = m_latestClose;
      latestRecord = m_latestRecord;
     }

   void PopulateRows(const SHB_Forecast &forecast, const bool hasForecast,
                     const bool hasTrade, const SHB_TradeState &trade,
                     const double bid, const double ask,
                     const int signals, const int wins, const int losses,
                     const double net, const SHB_TradeRecord &latestRecord,
                     const datetime latestClose)
     {
      ClearRows();
      datetime now = TimeTradeServer();
      if(now <= 0)
         now = TimeCurrent();
      const string mode = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL)
                          ? "REAL" : "DEMO";
      const string version = HB_VERSION;
      const string header = "HUBOT v" + version + " · HEDGING · " + mode
                            + " (" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))
                            + ") · " + TimeToString(now, TIME_SECONDS);
      SetSingle(HB_DASH_HEADER, header);

      const long spread = SymbolInfoInteger(m_prof.Symbol(), SYMBOL_SPREAD);
      const string symbolLine = m_prof.Symbol() + " · " + m_prof.ClassName() + " · "
                                + TradingStatus(now) + " · spread "
                                + IntegerToString((int)spread);
      SetSingle(HB_DASH_SYMBOL, symbolLine);

      const string autoText = (m_allowTrading ? "Auto-ON" : "Auto-OFF (paper)");
      const string riskText = (m_disableRisk ? "ON" : "OFF");
      SetSingle(HB_DASH_SETTINGS_TITLE, "SETTINGS");
      SetSingle(HB_DASH_SETTINGS_VALUE, autoText + " · Risk bypass-" + riskText);

      SetSingle(HB_DASH_MARKET_TITLE, "MARKET");
      double mid = 0.0;
      if(bid > 0.0 && ask > 0.0) mid = (bid + ask) * 0.5;
      else if(bid > 0.0)         mid = bid;
      else if(ask > 0.0)         mid = ask;
      string trend = "Side";
      SHB_PhaseInfo phase;
      ZeroMemory(phase);
      if(m_struct != NULL && m_struct.GetPhase(PERIOD_M30, HB_LAYER_MAIN, phase))
        {
         if(phase.phase == HB_PHASE_UPTREND) trend = "Up";
         else if(phase.phase == HB_PHASE_DOWNTREND) trend = "Down";
        }
      SHB_Params p30;
      ZeroMemory(p30);
      double erRank = -1.0;
      if(m_lib != NULL && m_prof != NULL)
        {
         p30 = m_lib.Get(m_prof.Class(), PERIOD_M30);
         if(m_cal != NULL && m_conf != NULL)
            erRank = m_cal.RankER(2, m_conf.RegimeER(2));
        }
      const string regime = (erRank >= 0.0 && erRank >= p30.chopThreshold)
                            ? "steady" : "choppy";
      string support = "—", resistance = "—";
      if(mid > 0.0 && m_struct != NULL)
        {
         SHB_Zone zone;
         ZeroMemory(zone);
         if(m_struct.GetNearestZone(mid, +1, 0.0, zone))
            support = FormatPrice(zone.upper);
         ZeroMemory(zone);
         if(m_struct.GetNearestZone(mid, -1, 0.0, zone))
            resistance = FormatPrice(zone.lower);
        }
      SetSingle(HB_DASH_MARKET_VALUE, trend + " (" + regime + ") · Support "
                + support + " · Resistance " + resistance);

      SetSingle(HB_DASH_FORECAST_TITLE, "FORECAST");
      if(hasForecast && forecast.entry > 0.0 && forecast.sl > 0.0 && forecast.tp > 0.0)
        {
         SetPart(HB_DASH_FORECAST_SIDE, 0, FormatSide(forecast.direction),
                 DirectionColor(forecast.direction));
         const double riskDistance = MathAbs(forecast.entry - forecast.sl);
         const double slMoney = ScaledAtPrice(forecast.entry, forecast.sl,
                                              forecast.direction, forecast.lots,
                                              forecast.riskMoney, riskDistance);
         const double tpMoney = ScaledAtPrice(forecast.entry, forecast.tp,
                                              forecast.direction, forecast.lots,
                                              forecast.riskMoney, riskDistance);
         const int duration = forecast.durationBars;
         SetPart(HB_DASH_FORECAST_DETAILS, 0,
                 "Entry " + FormatPrice(forecast.entry)
                 + " · Lot " + DoubleToString(forecast.lots, 2)
                 + " · SL " + FormatPrice(forecast.sl) + " (", HB_DASH_TEXT);
         SetPart(HB_DASH_FORECAST_DETAILS, 1, FormatMoney(slMoney), ValueColor(slMoney));
         SetPart(HB_DASH_FORECAST_DETAILS, 2,
                 ") · TP " + FormatPrice(forecast.tp) + " (", HB_DASH_TEXT);
         SetPart(HB_DASH_FORECAST_DETAILS, 3, FormatMoney(tpMoney), ValueColor(tpMoney));
         SetPart(HB_DASH_FORECAST_DETAILS, 4,
                 ") · ~" + IntegerToString(duration) + " bars (~"
                 + IntegerToString(duration * 5) + " min)", HB_DASH_TEXT);
        }
      else
        {
         SetSingle(HB_DASH_FORECAST_SIDE, "Waiting for a setup");
         SetSingle(HB_DASH_FORECAST_DETAILS, "—");
        }

      SetSingle(HB_DASH_TRADE_TITLE, "TRADE");
      if(hasTrade)
        {
         const string side = FormatSide(trade.direction);
         const string orderType = (trade.kind == HB_TK_PENDING ? "LIMIT" : "OPEN");
         SetPart(HB_DASH_TRADE_SIDE, 0, side, DirectionColor(trade.direction));
         SetPart(HB_DASH_TRADE_SIDE, 1, " · " + orderType, HB_DASH_TEXT);

         const double entry = trade.entryActual;
         const double sl = trade.slCurrent;
         const double tp = (trade.tp > 0.0 ? trade.tp : trade.plan.tp);
         const double riskDistance = InitialRiskDistance(trade);
         const double slMoney = (sl > 0.0)
                                ? ScaledAtPrice(entry, sl, trade.direction, trade.lots,
                                               trade.riskMoney, riskDistance) : 0.0;
         const double tpMoney = (tp > 0.0)
                                ? ScaledAtPrice(entry, tp, trade.direction, trade.lots,
                                               trade.riskMoney, riskDistance) : 0.0;
         const double exitPrice = (trade.direction > 0 ? bid : ask);
         const double profit = LiveProfit(trade, bid, ask);
         const double toTarget = (tp > 0.0 && exitPrice > 0.0)
                                 ? ScaledAtPrice(exitPrice, tp, trade.direction,
                                                trade.lots, trade.riskMoney, riskDistance)
                                 : 0.0;
         const string quoteName = (trade.direction > 0 ? "ask " : "bid ");
         const double quote = (trade.direction > 0 ? ask : bid);
         SetPart(HB_DASH_TRADE_DETAILS, 0,
                 "Entry " + FormatPrice(entry)
                 + " · Lot " + DoubleToString(trade.lots, 2)
                 + " · SL " + FormatPrice(sl) + " (", HB_DASH_TEXT);
         SetPart(HB_DASH_TRADE_DETAILS, 1, FormatMoney(slMoney), ValueColor(slMoney));
         SetPart(HB_DASH_TRADE_DETAILS, 2,
                 ") · TP " + FormatPrice(tp) + " (", HB_DASH_TEXT);
         SetPart(HB_DASH_TRADE_DETAILS, 3, FormatMoney(tpMoney), ValueColor(tpMoney));
         SetPart(HB_DASH_TRADE_DETAILS, 4, ") · P/L ", HB_DASH_TEXT);
         SetPart(HB_DASH_TRADE_DETAILS, 5, FormatMoney(profit), ValueColor(profit));
         SetPart(HB_DASH_TRADE_DETAILS, 6, " · To target ", HB_DASH_TEXT);
         SetPart(HB_DASH_TRADE_DETAILS, 7, FormatMoney(toTarget), ValueColor(toTarget));
         SetPart(HB_DASH_TRADE_DETAILS, 8,
                 " · " + quoteName + FormatPrice(quote), HB_DASH_TEXT);

         const int held = BarsHeld(trade);
         const int planned = (trade.plan.durationBars > 0)
                             ? trade.plan.durationBars : trade.plan.timeStopBars;
         const datetime timerStart = (trade.kind == HB_TK_POSITION && trade.fillTime > 0)
                                     ? trade.fillTime : trade.sentTime;
         const int elapsedMinutes = (timerStart > 0 && now > timerStart)
                                    ? (int)((now - timerStart) / 60) : 0;
         SetSingle(HB_DASH_TRADE_BARS,
                   "bars " + IntegerToString(held) + "/" + IntegerToString(planned)
                   + " · " + IntegerToString(elapsedMinutes) + "/"
                   + IntegerToString(planned * 5) + " min");
        }
      else
        {
         SetSingle(HB_DASH_TRADE_SIDE, "no open trade (auto)");
         SetSingle(HB_DASH_TRADE_DETAILS, "—");
         SetSingle(HB_DASH_TRADE_BARS, "—");
        }

      SetSingle(HB_DASH_EVENTS_TITLE, "EVENTS / ACTION");
      datetime decisionTime = 0;
      int decisionDirection = 0;
      string decisionEvent = "", decisionState = "", decisionReason = "";
      if(m_log != NULL)
         m_log.LatestDecision(decisionTime, decisionDirection, decisionEvent,
                              decisionState, decisionReason);
      datetime bestForecastTime = decisionTime;
      string bestForecastText = "";
      if(decisionTime > 0)
        {
         bestForecastText = FormatSide(decisionDirection) + " "
                            + (decisionEvent != "" ? decisionEvent : decisionState);
         if(decisionReason != "")
            bestForecastText += ": " + decisionReason;
        }
      if(m_forecastEventTime > 0 && m_forecastEventTime >= bestForecastTime)
        {
         bestForecastTime = m_forecastEventTime;
         bestForecastText = m_forecastEventText;
        }
      string forecastEventLine = "none yet";
      if(bestForecastTime > 0)
         forecastEventLine = TimeToString(bestForecastTime, TIME_MINUTES)
                             + " " + bestForecastText;
      SetSingle(HB_DASH_FORECAST_EVENT, "Forecast · " + forecastEventLine);

      datetime bestTradeTime = m_tradingEventTime;
      string bestTradeText = m_tradingEventText;
      if(hasTrade)
        {
         datetime activeTime = (trade.kind == HB_TK_POSITION && trade.fillTime > 0)
                               ? trade.fillTime : trade.sentTime;
         if(activeTime > bestTradeTime)
           {
            bestTradeTime = activeTime;
            bestTradeText = FormatSide(trade.direction)
                            + (trade.kind == HB_TK_PENDING ? " limit placed @ "
                                                           : " open @ ")
                            + FormatPrice(trade.entryActual);
           }
        }
      if(latestClose >= bestTradeTime && latestClose > 0)
        {
         bestTradeTime = latestClose;
         bestTradeText = FormatSide(latestRecord.direction) + " closed @ "
                         + FormatPrice(latestRecord.closePrice);
        }
      string tradingEventLine = "none yet";
      if(bestTradeTime > 0)
         tradingEventLine = TimeToString(bestTradeTime, TIME_MINUTES)
                            + " " + bestTradeText;
      SetSingle(HB_DASH_TRADING_EVENT, "Trading · " + tradingEventLine);

      SetSingle(HB_DASH_HISTORY_TITLE, "HISTORY");
      SetPart(HB_DASH_HISTORY_VALUE, 0,
              IntegerToString(signals) + " signals · "
              + IntegerToString(wins) + "W / " + IntegerToString(losses) + "L · ",
              HB_DASH_TEXT);
      SetPart(HB_DASH_HISTORY_VALUE, 1, FormatMoney(net), ValueColor(net));
     }

   bool CollectMeasurements(bool &rowChanged[])
     {
      bool changed = false;
      for(int row = 0; row < HB_DASH_ROWS; row++)
        {
         string full = "";
         bool partChanged = false;
         for(int part = 0; part < m_partCount[row]; part++)
           {
            full += m_partText[row][part];
            if(m_partText[row][part] != m_drawnText[row][part])
               partChanged = true;
           }
         rowChanged[row] = (full != m_cachedRowFull[row] || partChanged);
         if(!rowChanged[row])
            continue;
         changed = true;
         m_cachedRowFull[row] = full;
         int fullWidth = 0, height = 0;
         MeasureText(full, FontSize(row), fullWidth, height);
         int segmentedWidth = 0;
         int nonEmptyParts = 0;
         for(int part = 0; part < m_partCount[row]; part++)
           {
            int partWidth = 0, partHeight = 0;
            MeasureText(m_partText[row][part], FontSize(row), partWidth, partHeight);
            m_partWidth[row][part] = partWidth;
            if(StringLen(m_partText[row][part]) <= 0)
               continue;
            if(nonEmptyParts > 0)
               segmentedWidth += HB_DASH_SPLIT_GAP;
            segmentedWidth += m_partWidth[row][part];
            nonEmptyParts++;
           }
         int width = fullWidth;
         if(segmentedWidth > width)
            width = segmentedWidth;
         if(IsHeader(row))
            width += 1;                    // doubled header's one-pixel offset
         const int minHeight = (FontSize(row) == 11 ? m_fontHeight11 : m_fontHeight10);
         if(height < minHeight)
            height = minHeight;
         if(height < m_rowHeight[row])
            height = m_rowHeight[row]; // keep row spacing stable after it grows
         m_rowWidth[row] = width;
         m_rowHeight[row] = height;
        }
      return(changed);
     }

   bool RecomputeGeometry()
     {
      int maxWidth = 0;
      bool layoutChanged = false;
      for(int row = 0; row < HB_DASH_ROWS; row++)
         if(m_rowWidth[row] > maxWidth)
            maxWidth = m_rowWidth[row];
      int cursor = HB_DASH_PAD_Y;
      for(int row = 0; row < HB_DASH_ROWS; row++)
        {
         const int nextY = cursor;
         if(m_rowY[row] != nextY)
            layoutChanged = true;
         m_rowY[row] = nextY;
         cursor += m_rowHeight[row];
         const int separator = SeparatorAfterRow(row);
         if(separator >= 0)
           {
            const int nextSepY = cursor + 3;
            if(m_sepY[separator] != nextSepY)
              {
               layoutChanged = true;
               m_sepY[separator] = nextSepY;
               ObjectSetInteger(0, m_sepName[separator], OBJPROP_YDISTANCE,
                                HB_DASH_ORIGIN_Y + nextSepY);
              }
            cursor += HB_DASH_SEP_GAP;
           }
         else
            cursor += HB_DASH_ROW_GAP;
        }
      // Keep a high-water size so live clock/event strings never make the
      // panel bounce smaller after it has grown to fit a longer row.
      const int requiredWidth = maxWidth + 2 * HB_DASH_PAD_X;
      const int requiredHeight = cursor - HB_DASH_ROW_GAP + HB_DASH_PAD_Y;
      const int width = (m_panelWidth > requiredWidth ? m_panelWidth : requiredWidth);
      const int height = (m_panelHeight > requiredHeight ? m_panelHeight : requiredHeight);
      if(width != m_panelWidth || height != m_panelHeight)
        {
         m_panelWidth = width;
         m_panelHeight = height;
         ObjectSetInteger(0, m_panelName, OBJPROP_XSIZE, m_panelWidth);
         ObjectSetInteger(0, m_panelName, OBJPROP_YSIZE, m_panelHeight);
         for(int s = 0; s < HB_DASH_SEPARATORS; s++)
           {
            const int separatorWidth = (m_panelWidth - 2 * HB_DASH_PAD_X > 1)
                                       ? m_panelWidth - 2 * HB_DASH_PAD_X : 1;
            ObjectSetInteger(0, m_sepName[s], OBJPROP_XSIZE, separatorWidth);
            ObjectSetInteger(0, m_sepName[s], OBJPROP_YSIZE, 1);
           }
         layoutChanged = true;
        }
      return(layoutChanged);
     }

   bool SetPositionIfChanged(const string name, const int x, const int y,
                             int &lastX, int &lastY)
     {
      if(lastX == x && lastY == y)
         return(false);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
      lastX = x;
      lastY = y;
      return(true);
     }

   bool ApplyRows(const bool &rowChanged[], const bool layoutChanged)
     {
      bool changed = false;
      for(int row = 0; row < HB_DASH_ROWS; row++)
        {
         if(rowChanged[row] || layoutChanged)
           {
            const int baseX = HB_DASH_ORIGIN_X + HB_DASH_PAD_X;
            const int baseY = HB_DASH_ORIGIN_Y + m_rowY[row];
            int nextPartX = baseX;
            bool haveContent = false;
            for(int part = 0; part < m_partCount[row]; part++)
              {
               int x = m_labelX[row][part];
               if(rowChanged[row] || layoutChanged || x < 0)
                 {
                  if(StringLen(m_partText[row][part]) > 0 && haveContent)
                     nextPartX += HB_DASH_SPLIT_GAP;
                  x = nextPartX;
                 }
               if(SetPositionIfChanged(m_labelName[row][part], x, baseY,
                                       m_labelX[row][part], m_labelY[row][part]))
                  changed = true;
               if(StringLen(m_partText[row][part]) > 0)
                 {
                  nextPartX += m_partWidth[row][part];
                  haveContent = true;
                 }
              }
            if(IsHeader(row)
               && SetPositionIfChanged(m_boldName[row], baseX + 1, baseY + 1,
                                       m_boldX[row], m_boldY[row]))
               changed = true;
           }
         for(int part = 0; part < m_partCount[row]; part++)
           {
            if(m_drawnText[row][part] != m_partText[row][part])
              {
               const string objectText = (StringLen(m_partText[row][part]) > 0)
                                         ? m_partText[row][part] : " ";
               if(ObjectSetString(0, m_labelName[row][part], OBJPROP_TEXT,
                                  objectText))
                 {
                  m_drawnText[row][part] = m_partText[row][part];
                  changed = true;
                 }
              }
            if(m_drawnColor[row][part] != m_partColor[row][part])
              {
               if(ObjectSetInteger(0, m_labelName[row][part], OBJPROP_COLOR,
                                   m_partColor[row][part]))
                 {
                  m_drawnColor[row][part] = m_partColor[row][part];
                  changed = true;
                 }
              }
           }
         if(IsHeader(row))
           {
            const string text = m_partText[row][0];
            if(m_drawnBoldText[row] != text)
              {
               if(ObjectSetString(0, m_boldName[row], OBJPROP_TEXT, text))
                 {
                  m_drawnBoldText[row] = text;
                  changed = true;
                 }
              }
           }
        }
      return(changed);
     }

public:
   CHB_Dashboard()
     {
      m_prof = NULL; m_lib = NULL; m_cal = NULL; m_struct = NULL;
      m_conf = NULL; m_log = NULL; m_tm = NULL;
      m_risk = NULL; m_broker = NULL; m_ledger = NULL;
      m_allowTrading = false;
      m_disableRisk = false;
      m_initialized = false;
      m_haveRefreshed = false;
      m_forceRefreshPending = false;
      m_lastRefreshMs = 0;
      m_panelWidth = 0;
      m_panelHeight = 0;
      m_fontHeight10 = 13;
      m_fontHeight11 = 14;
      m_panelName = "";
      m_forecastEventTime = 0;
      m_forecastEventText = "";
      m_tradingEventTime = 0;
      m_tradingEventText = "";
      m_historyCached = false;
      m_historyDay = 0;
      m_historySignals = 0;
      m_historyWins = 0;
      m_historyLosses = 0;
      m_historyNet = 0.0;
      m_latestClose = 0;
      ZeroMemory(m_latestRecord);
      for(int row = 0; row < HB_DASH_ROWS; row++)
        {
         m_partCount[row] = PartCount(row);
         m_boldName[row] = "";
         m_drawnBoldText[row] = "";
         m_cachedRowFull[row] = "";
         m_rowWidth[row] = 0;
         m_rowHeight[row] = 0;
         m_rowY[row] = 0;
         m_boldX[row] = -1;
         m_boldY[row] = -1;
         for(int part = 0; part < HB_DASH_MAX_PARTS; part++)
           {
            m_labelName[row][part] = "";
            m_partText[row][part] = "";
            m_partColor[row][part] = HB_DASH_TEXT;
            m_drawnText[row][part] = "";
            m_drawnColor[row][part] = HB_DASH_TEXT;
            m_labelX[row][part] = -1;
            m_labelY[row][part] = -1;
            m_partWidth[row][part] = 0;
           }
        }
      for(int s = 0; s < HB_DASH_SEPARATORS; s++)
        {
         m_sepName[s] = "";
         m_sepY[s] = 0;
        }
     }

   bool Init(CHB_InstrumentProfile *prof, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_StructureEngine *structure,
             CHB_ConfAggregator *conf, CHB_Logger *log,
             CHB_TradeManager *tm, CHB_RiskManager *risk, CHB_IBroker *broker,
             CHB_TradeLedger *ledger, const bool allowTrading,
             const bool disableRisk)
     {
      m_prof = prof; m_lib = lib; m_cal = cal; m_struct = structure;
      m_conf = conf; m_log = log; m_tm = tm;
      m_risk = risk; m_broker = broker; m_ledger = ledger;
      m_allowTrading = allowTrading;
      m_disableRisk = disableRisk;
      m_initialized = false;
      m_panelWidth = 0;
      m_panelHeight = 0;
      m_fontHeight10 = 13;
      m_fontHeight11 = 14;
      m_panelName = "";
      for(int row = 0; row < HB_DASH_ROWS; row++)
        {
         m_boldName[row] = "";
         m_drawnBoldText[row] = "";
         m_cachedRowFull[row] = "";
         m_rowWidth[row] = 0;
         m_rowHeight[row] = 0;
         m_rowY[row] = 0;
         m_boldX[row] = -1;
         m_boldY[row] = -1;
         for(int part = 0; part < HB_DASH_MAX_PARTS; part++)
           {
            m_labelName[row][part] = "";
            m_partText[row][part] = "";
            m_partColor[row][part] = HB_DASH_TEXT;
            m_drawnText[row][part] = "";
            m_drawnColor[row][part] = HB_DASH_TEXT;
            m_labelX[row][part] = -1;
            m_labelY[row][part] = -1;
            m_partWidth[row][part] = 0;
           }
        }
      for(int s = 0; s < HB_DASH_SEPARATORS; s++)
        {
         m_sepName[s] = "";
         m_sepY[s] = 0;
        }
      m_forecastEventTime = 0;
      m_forecastEventText = "";
      m_tradingEventTime = 0;
      m_tradingEventText = "";
      m_historyCached = false;
      m_historyDay = 0;
      m_historySignals = 0;
      m_historyWins = 0;
      m_historyLosses = 0;
      m_historyNet = 0.0;
      m_latestClose = 0;
      ZeroMemory(m_latestRecord);
      m_haveRefreshed = false;
      m_forceRefreshPending = false;
      m_lastRefreshMs = 0;
      if(m_prof == NULL || m_lib == NULL || m_cal == NULL || m_struct == NULL
         || m_conf == NULL || m_log == NULL || m_tm == NULL
         || m_risk == NULL || m_broker == NULL || m_ledger == NULL)
         return(false);
      m_clock.Init(m_prof, m_lib, m_log);
      int w10 = 0, h10 = 0, w11 = 0, h11 = 0;
      MeasureText("Ag", 10, w10, h10);
      MeasureText("Ag", 11, w11, h11);
      if(h10 > m_fontHeight10) m_fontHeight10 = h10;
      if(h11 > m_fontHeight11) m_fontHeight11 = h11;
      if(!CreateObjects())
        {
         Shutdown();
         return(false);
        }
      m_initialized = true;
      return(true);
     }

   void SetForecastEvent(const datetime when, const string text)
     {
      datetime stamp = when;
      if(stamp <= 0)
         stamp = TimeCurrent();
      if(stamp >= m_forecastEventTime)
        {
         m_forecastEventTime = stamp;
         m_forecastEventText = text;
        }
     }

   void SetTradingEvent(const datetime when, const string text)
     {
      datetime stamp = when;
      if(stamp <= 0)
         stamp = TimeCurrent();
      if(stamp >= m_tradingEventTime)
        {
         m_tradingEventTime = stamp;
         m_tradingEventText = text;
        }
     }

   // force=true marks bar/event changes as urgent, but refreshes still obey
   // the 1 Hz ceiling; a skipped urgent refresh is carried to the next slot.
   void Refresh(const SHB_Forecast &forecast, const bool hasForecast,
                const bool force = false)
     {
      if(!m_initialized)
         return;
      const uint nowMs = GetTickCount();
      if(m_haveRefreshed && nowMs - m_lastRefreshMs < 1000)
        {
         if(force)
            m_forceRefreshPending = true;
         return;
        }
      const bool forceHistoryUpdate = (force || m_forceRefreshPending);
      m_forceRefreshPending = false;
      m_lastRefreshMs = nowMs;
      m_haveRefreshed = true;

      const double bid = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_BID);
      const double ask = SymbolInfoDouble(m_prof.Symbol(), SYMBOL_ASK);
      SHB_TradeState trade;
      ZeroMemory(trade);
      const bool hasTrade = ReadActiveTrade(trade);
      SHB_Forecast displayForecast;
      ZeroMemory(displayForecast);
      bool displayForecastReady = false;
      if(hasForecast)
        {
         displayForecast = forecast;
         displayForecastReady = true;
        }
      else if(hasTrade && trade.plan.entry > 0.0 && trade.plan.sl > 0.0
              && trade.plan.tp > 0.0)
        {
         displayForecast = trade.plan;
         displayForecastReady = true;
        }

      int signals = 0, wins = 0, losses = 0;
      double net = 0.0;
      datetime latestClose = 0;
      SHB_TradeRecord latestRecord;
      ZeroMemory(latestRecord);
      BuildHistory(signals, wins, losses, net, latestClose, latestRecord,
                   forceHistoryUpdate);
      PopulateRows(displayForecast, displayForecastReady, hasTrade, trade,
                   bid, ask, signals, wins, losses, net, latestRecord, latestClose);

      bool rowChanged[HB_DASH_ROWS];
      bool anyRowChanged = CollectMeasurements(rowChanged);
      const bool layoutChanged = RecomputeGeometry(); // resize before writing longer text
      bool changed = ApplyRows(rowChanged, layoutChanged);
      if(changed || layoutChanged || anyRowChanged)
         ChartRedraw(0);
     }

   void Shutdown()
     {
      if(m_initialized || m_panelName != "")
         ObjectsDeleteAll(0, HB_DASH_PREFIX);
      m_initialized = false;
      m_panelName = "";
     }

   ~CHB_Dashboard()
     {
      Shutdown();
     }
  };

#endif // HUBOT_DASHBOARD_MQH
