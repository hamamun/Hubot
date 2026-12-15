# HuBot (Human-like Bot): Master Specification

**Version 0.21 | Covers: Part 1 (Technology and Architecture), Part 2 (Multi-Timeframe Map), Part 3 (Candle Language), Part 4 (Reversal Engine), Part 5 (Indicator Layer), Part 6 (Forecast Engine), Part 7 (Execution, Risk and Trade Management), Part 8 (Trail Stop and Profit Capture) and the Part 9 dashboard design (section K2) | Status: decisions locked unless marked OPEN | Build: Part 1 BUILT (0.18), Part 2 BUILT (0.19), Part 3 BUILT (0.20), Part 4 BUILT (0.21), Parts 5-10 not built**

> This document is built gradually. Each new Part is appended in the same format. Always give the AI builder the **whole document** and tell it which Part to build.

---

## A. Instructions for the AI builder (read first)

1. Build **only** what the current Part describes. Do not implement later Parts early.
2. Output **complete, compilable files**, one module at a time, with the file path as a header.
3. Use the exact class, file, enum and function names in this document. If you must deviate, say so and explain why.
4. If something is ambiguous or missing, **ask, or list your assumption**, instead of silently inventing behavior.
5. After each module, give a short **self-test checklist** (what to attach, what the Experts log should show).
6. Language is **MQL5** only. Compile with zero errors and zero warnings.
7. Never add an indicator or rule that is not in this document without proposing it first.
8. **HuBot has exactly two user inputs** (D17, D81, D82): `InpAllowTrading` and `InpDisableRiskManagement`, declared at the top of `HuBot.mq5` (section L). Never declare any other `input` variable. Every strategy threshold comes from the Parameter Library (section G), the Calibrator, or a compile-time constant in `Config.mqh`.
9. **HuBot draws no lines, boxes, arrows, zones or price-area marks on the chart.** The only on-chart element ever allowed is the dashboard panel, whose design was approved by the user in 0.16 (section K2, D91-D94); it is built in Part 9. Do not build any dashboard code before Part 9. The Experts log and the decision CSV are always on.
10. Keep the closed-bar discipline (section F.2) in every module.

---

## B. Product vision (locked)

HuBot is a single Expert Advisor that trades like an expert discretionary trader:

- **Price action is the engine.** Market structure, zones, candle language and chart history decide whether a reversal is real.
- **Indicators are the calculator and second opinion.** They may raise confidence, lower confidence, or veto. They can never create a signal on their own. Target weighting is about 70% price action and 30% indicators (calibrated by the developer in testing, never by the user).
- HuBot detects a **real reversal** (not a false one), forecasts the likely movement, and produces a trade plan: **entry, lot size, stop loss, take profit, and duration in bars**.
- It places and manages orders automatically.
- It trades **both directions** (buy and sell).
- It is **fully automatic**: it detects the instrument, picks the standard parameter set for that instrument class and timeframe, and calibrates itself from the symbol's own history. Apart from the two trading switches (section L), the user changes nothing.

**Honesty rule:** nobody can see where the market will go. HuBot's forecast is a trade plan based on structure, history and measured statistics, not a prophecy. Success is judged only by testing (expectancy, profit factor, drawdown, number of trades).

---

## C. Naming conventions (locked)

| Item | Name |
|---|---|
| Product name | **HuBot** |
| Main EA file | `HuBot.mq5` |
| Class prefix | `CHB_` (example: `CHB_Controller`) |
| Enum prefix | `ENUM_HB_` |
| Struct prefix | `SHB_` |
| Constant/define prefix | `HB_` |
| Include folder | `MQL5/Include/HuBot/` |
| Expert folder | `MQL5/Experts/HuBot/` |
| Files folder | `MQL5/Files/HuBot/` |

There are exactly two `Inp` input variables (see D17, D81, D82): `InpAllowTrading` and `InpDisableRiskManagement`. No other input variable may ever be declared.

---

## D. Decisions log (locked)

| # | Topic | Decision |
|---|---|---|
| D1 | Platform | MT5, MQL5, Expert Advisor on one chart |
| D2 | Timeframes | M5, M15, M30, always all three, regardless of the chart's timeframe |
| D3 | TF roles | M30 = context/map, M15 = setup, M5 = trigger/entry |
| D4 | Instruments | Any. HuBot **auto-detects** the instrument class and adapts everything |
| D5 | Sessions | **No hard session filter** ("any session"). Session is tracked as a *feature*; liquidity is judged by spread and relative volume |
| D6 | Direction | Buy and sell from day one |
| D7 | Decision timing | Signals and entries evaluated **only on closed bars** (no repainting) |
| D8 | Risk protection | Always active, also on ticks/timer, not only on bar close |
| D9 | Indicators | **The complete confirmation set of 7 indicators is active from the first release** (section F.3). It is not introduced one by one |
| D10 | Indicator rules | Must not repaint, must carry distinct information, closed-bar only. Value is verified once, offline, by the developer (full-set ablation in the testing Part); the result adjusts weights in code, never by the user |
| D11 | Custom indicators | Implemented as **our own classes inside the EA** (no external .ex5 or Market indicators) |
| D12 | Development method | **Signal-only mode first** (log but don't trade; the default state of `InpAllowTrading`, D81), then compare with the user's judgment using the decision log |
| D13 | Rule modeling | The user provides screenshots of "real" vs "false" reversals to calibrate the rules |
| D14 | Account type | **Hedging accounts only.** On a netting account HuBot refuses to start and logs a clear error |
| D15 | Forecast | Trade plan from structure and measured history (section H). Minimum reward:risk gate |
| D16 | Honesty rule | No guaranteed accuracy is claimed; testing decides |
| D17 | User inputs | **Exactly two inputs, no settings dialog** (amended in v0.13): `InpAllowTrading` (default false) and `InpDisableRiskManagement` (default false). Everything else is automatic or a standard built-in value |
| D18 | Parameters | **Parameter Library** (standard set per instrument class and per timeframe, coded) + **Calibrator** (self-calibration from the symbol's own history). See section G |
| D19 | Stops and targets | **Structure-based and statistics-based, not ATR multiples.** ATR is only a measuring unit and a spike filter. See section H |
| D20 | Chart visuals | **No lines, boxes, arrows, zones or labels on the price chart.** The **Experts log and decision CSV are always on** (they cannot be switched off) |
| D21 | Risk constants | Built-in standard values in `Config.mqh` (section L). No strategy inputs. Confirmed by the user |
| D22 | Dashboard | A **display panel/dashboard is wanted**. Its content and design were finalized together with the user (0.16, D91-D94) and it is built **in Part 9**. See section K2 |
| D81 | Allow trading | `input bool InpAllowTrading` (default **false**). false = signal-only: the full chain runs on the paper broker, no order is ever sent. true = real orders are sent (demo or real account, D83). The only switch that turns trading on |
| D82 | Risk-management bypass | `input bool InpDisableRiskManagement` (default **false**). true = every risk-management **placement** block is bypassed (hard money locks, halt flag, emergency close-all, open-risk/margin/closure policy, account caution ladder including the 2-loss step and the 3-loss probation): HuBot keeps placing orders per the forecast. SYSTEM checks and open-trade management are never bypassed. See section L |
| D83 | Accounts | The build works on **demo and real accounts from the beginning**: no compile-time account allowance (`HB_ALLOW_REAL_ACCOUNT` removed) and no later on/off switch. `InpAllowTrading` is the only switch |

---

## E. Architecture

### E.1 Folder and file layout (exact names)

```
MQL5/Experts/HuBot/HuBot.mq5                    // the two inputs (section L) + event forwarding, no logic
MQL5/Include/HuBot/Config.mqh                   // compile-time constants, enums, structs (NO inputs)
MQL5/Include/HuBot/Logger.mqh
MQL5/Include/HuBot/InstrumentProfile.mqh
MQL5/Include/HuBot/ParamLibrary.mqh             // standard parameter sets: class x timeframe
MQL5/Include/HuBot/Calibrator.mqh               // self-calibration from the symbol's own history
MQL5/Include/HuBot/DataManager.mqh
MQL5/Include/HuBot/StructureEngine.mqh          // Part 2 (facade)
MQL5/Include/HuBot/Structure/SwingDetector.mqh  // Part 2
MQL5/Include/HuBot/Structure/PhaseAnalyzer.mqh  // Part 2
MQL5/Include/HuBot/Structure/ZoneBuilder.mqh    // Part 2
MQL5/Include/HuBot/Structure/ZoneMemory.mqh     // Part 2
MQL5/Include/HuBot/CandleReader.mqh             // Part 3 (facade)
MQL5/Include/HuBot/Candles/CandleMetrics.mqh    // Part 3
MQL5/Include/HuBot/Candles/SingleCandleReader.mqh // Part 3
MQL5/Include/HuBot/Candles/StoryDetectors.mqh   // Part 3
MQL5/Include/HuBot/Candles/StoryTracker.mqh     // Part 3
MQL5/Include/HuBot/Candles/EvidenceAggregator.mqh // Part 3
MQL5/Include/HuBot/ReversalStateMachine.mqh     // Part 4 (facade)
MQL5/Include/HuBot/Reversal/SetupBook.mqh       // Part 4
MQL5/Include/HuBot/Reversal/SetupScanner.mqh    // Part 4
MQL5/Include/HuBot/Reversal/RealityChecks.mqh   // Part 4
MQL5/Include/HuBot/Reversal/CautionRules.mqh    // Part 4 (waits and caution ledger)
MQL5/Include/HuBot/Reversal/LocationAssessor.mqh // Part 4 (location quality, break risk, clutter)
MQL5/Include/HuBot/Reversal/ShadowAudit.mqh     // Part 4 (extended in Part 5 with the indicator audit)
MQL5/Include/HuBot/Reversal/ProofTracker.mqh    // Part 4
MQL5/Include/HuBot/Confirmations/
    IConfirmation.mqh                           // interface
    ConfAggregator.mqh                          // combines scores/vetoes
    Conf_Volatility.mqh   Conf_EMA.mqh        Conf_ZScore.mqh
    Conf_RSIDiv.mqh       Conf_Regime.mqh     Conf_RelVolume.mqh
    Conf_Squeeze.mqh
MQL5/Include/HuBot/AnalogStats.mqh              // historical analog statistics (Part 6)
MQL5/Include/HuBot/ForecastEngine.mqh           // Part 6 (facade)
MQL5/Include/HuBot/Forecast/StopPlanner.mqh     // Part 6
MQL5/Include/HuBot/Forecast/TargetPlanner.mqh   // Part 6
MQL5/Include/HuBot/Forecast/EntryPlanner.mqh    // Part 6
MQL5/Include/HuBot/Forecast/LotSizer.mqh        // Part 6
MQL5/Include/HuBot/Forecast/PlanAudit.mqh       // Part 6
MQL5/Include/HuBot/RiskManager.mqh
MQL5/Include/HuBot/OrderExecutor.mqh
MQL5/Include/HuBot/TradeManager.mqh              // Part 7
MQL5/Include/HuBot/TrailManager.mqh              // Part 8 (trail profiles and profit floors)
MQL5/Include/HuBot/Broker.mqh                   // Part 7 (CHB_IBroker interface)
MQL5/Include/HuBot/VirtualBroker.mqh            // Part 7 (paper trading used by signal-only mode)
MQL5/Include/HuBot/TradeLedger.mqh              // Part 7 (closed-trade records, account-wide statistics)
MQL5/Include/HuBot/MarketClock.mqh              // Part 7 (closure windows from symbol sessions, news calendar wrapper)
MQL5/Include/HuBot/StateStore.mqh               // persistence
MQL5/Include/HuBot/Controller.mqh               // orchestrates everything
MQL5/Include/HuBot/Dashboard.mqh                // Part 9: display panel (design approved in 0.16, K2; build only in Part 9)
Docs/ParameterRegister.md                       // maintained by the builder from Part 4 onward (every parameter tagged S/T/J)
```

`HuBot.mq5` only forwards `OnInit / OnTick / OnTimer / OnTradeTransaction / OnDeinit / OnTester` to `CHB_Controller`.

### E.2 Module responsibilities

| Module | Class | Responsibility |
|---|---|---|
| Controller | `CHB_Controller` | Owns all modules, runs the decision cycle |
| Logger | `CHB_Logger` | Levelled log (Experts tab + file), decision records |
| InstrumentProfile | `CHB_InstrumentProfile` | Classifies the symbol, reads broker/symbol facts |
| ParamLibrary | `CHB_ParamLibrary` | Returns the standard parameter set for (class, timeframe) |
| Calibrator | `CHB_Calibrator` | Measures the symbol's own statistics and produces calibrated thresholds |
| DataManager | `CHB_DataManager` | Candles and indicator handles for M5/M15/M30, closed-bar access |
| StructureEngine | `CHB_StructureEngine` | Swings, trend phase, zones, zone memory (Part 2) |
| CandleReader | `CHB_CandleReader` | Candle metrics and sequence reading (Part 3) |
| ReversalStateMachine | `CHB_ReversalSM` | WATCHING, CANDIDATE, CONFIRMED, INVALIDATED, EXPIRED (Part 4) |
| Confirmations | `CHB_IConfirmation` + 7 implementations | Score and veto from indicators |
| AnalogStats | `CHB_AnalogStats` | Historical reach/adverse-move/duration statistics of past reversals (Part 6) |
| ForecastEngine | `CHB_ForecastEngine` | Entry, SL, TP, lot, duration, reasons |
| RiskManager | `CHB_RiskManager` | Lot sizing, loss limits, filters, kill switch |
| OrderExecutor | `CHB_OrderExecutor` | The only code allowed to send, modify or close orders |
| TradeManager | `CHB_TradeManager` | Structure-based break-even, trailing, invalidation and time exits |
| TrailManager | `CHB_TrailManager` | Picks the trail profile (PATIENT / GUARDED / NOTRAIL) and computes the stop floors; TradeManager applies them (Part 8) |
| Broker (interface) | `CHB_IBroker` | Common interface of the real broker (`CHB_OrderExecutor`) and the paper broker (`CHB_VirtualBroker`) (Part 7) |
| VirtualBroker | `CHB_VirtualBroker` | Paper trading used by signal-only mode; sends no order (Part 7) |
| TradeLedger | `CHB_TradeLedger` | Closed-trade records and account-wide statistics (Part 7) |
| MarketClock | `CHB_MarketClock` | Market closure windows from symbol sessions; news calendar wrapper (Part 7) |
| StateStore | `CHB_StateStore` | Save and restore state, re-adopt positions |
| Dashboard | `CHB_Dashboard` | Display panel (Part 9 only). Reads state from other modules, never changes it |

**Hard rules:**
- Only `OrderExecutor` talks to `CTrade`.
- Only `DataManager` calls `CopyRates` / `CopyBuffer`.
- Only `Logger` writes logs.
- Only `ParamLibrary` and `Calibrator` supply thresholds. No module hard-codes a threshold.

---

## F. Technology rules

### F.1 Standard library
`CTrade`, `CPositionInfo`, `COrderInfo`, `CSymbolInfo`, `CDealInfo`, `CArrayObj`. All wrapped inside our own modules.

### F.2 Closed-bar discipline (critical)
- All analysis reads **shift >= 1** (the last closed bar). Shift 0 (the forming bar) is never used for signals.
- A new-bar check is done per timeframe via `iTime(_Symbol, tf, 0)` compared with the stored last time.
- A closed M5 bar triggers the main decision cycle. M15 and M30 data and structure refresh when their own bars close (each is checked on every M5 cycle).
- No indicator may repaint. Any indicator that changes a past value is rejected.

### F.3 Final indicator set (locked): 7 indicators, all active from day one

**Design principle:** each indicator answers one distinct question that a human trader asks. Two indicators that answer the same question are not both used. Price action decides; these seven confirm, weaken or veto.

| # | Class | Question it answers | Source | Output |
|---|---|---|---|---|
| 1 | `CHB_Conf_Volatility` | Is volatility normal, or is this candle abnormal (news spike)? Is the market quiet or hot compared with its own history? | built-in `iATR` + own percentile of ATR and candle range | veto (spike) + context score |
| 2 | `CHB_Conf_EMA` | Which side of the trend is price on? Is price at a dynamic support/resistance? | built-in `iMA` (EMA 20, 50; plus EMA 200 on M30) | -1..+1 |
| 3 | `CHB_Conf_ZScore` | Is price stretched far from its mean ("reversal of what")? | own: (close - EMA20) / rolling stdev | -1..+1 |
| 4 | `CHB_Conf_RSIDiv` | Is momentum weakening at the extreme (divergence)? | built-in `iRSI` + own divergence logic on confirmed swings | -1..+1 |
| 5 | `CHB_Conf_Regime` | Is the market trending cleanly or choppy? Is fading it dangerous? | own **Kaufman Efficiency Ratio** | veto (strong clean trend against the trade) + -1..+1 |
| 6 | `CHB_Conf_RelVolume` | Did participation spike on the reversal candle? Did volume dry up into the extreme? | own: tick volume / rolling average | -1..+1 |
| 7 | `CHB_Conf_Squeeze` | Is volatility compressing or expanding? Did price close back inside the outer band after an expansion? | own: Bollinger bandwidth + Bollinger/Keltner relation | -1..+1 |

**Decisions on the candidates I previously listed:**

| Candidate | Decision | Reason |
|---|---|---|
| Kaufman Efficiency Ratio | **Included** (as #5) | Replaces ADX: bounded 0..1, less lag, no handle needed |
| ADX | **Dropped** | Answers the same question as ER, with more lag |
| ATR percentile | **Included** (inside #1) | Needed to judge abnormal candles per symbol |
| Bollinger/Keltner squeeze | **Included** (as #7) | Distinct information: the compression/expansion cycle |
| KAMA / Hull MA | Rejected | Same job as EMA, adds no new information |
| Stochastic RSI / Connors RSI | Rejected | Same job as RSI divergence, noisier |
| Choppiness Index | Rejected | Same job as Efficiency Ratio |
| Linear-regression channel | Rejected | Overlaps Z-score and EMA |
| Anchored VWAP | Rejected | Tick volume on CFD/forex makes it unreliable |

**Baseline weights inside the indicator layer** (sum 100; modified per instrument class in `ParamLibrary`):
EMA 20, ZScore 20, RSIDiv 20, Regime 15, RelVolume 10, Squeeze 10, Volatility 5 (mostly veto). These are developer-calibrated constants.

**Verification (developer only, not user-facing):** during the testing Part, one full-set ablation (remove each indicator in turn) is run on historical data. If an indicator proves harmful or useless, its weight in code is reduced or set to zero. The user never has to enable or disable anything.

### F.4 Confirmation interface (exact)

**Superseded by Part 5, section 5.11.** The first version of this interface (with `Score()` and `Veto()`) was replaced by a single `Evaluate()` method that returns a score from -1 to +1 plus optional wait and caution values, because the safety philosophy of Part 4 turns vetoes into short waits and graduated caution. Build the interface from Part 5.

`CHB_ConfAggregator` holds the 7 confirmations, the weight of each (from `ParamLibrary`), and returns an `SHB_IndicatorResult` (Part 4 section 4.6, extended in Part 5): the indicator score `IND` (0 to 100), any wait, any caution, and a text breakdown for the log.

### F.5 Account type (D14)
At `OnInit` check `ACCOUNT_MARGIN_MODE`. If it is not `ACCOUNT_MARGIN_MODE_RETAIL_HEDGING`, return `INIT_FAILED` and log: "HuBot requires a hedging account." Position handling uses ticket-based logic (partial close, modify by ticket). Default policy remains one active trade plan per symbol, even though hedging would allow more.

---

## G. Parameters: Library + Calibrator (D17, D18)

**There are no strategy inputs** (the only inputs are the two trading switches of section L). HuBot gets its numbers from three levels.

### G.1 Level 1: Parameter Library (standard sets, coded)
`CHB_ParamLibrary::Get(instrumentClass, timeframe)` returns a struct `SHB_Params` with the standard values for that instrument class and timeframe. The library is a coded table, one row per (class, timeframe), with class-specific modifiers on top of a base set.

**Instrument classes (`ENUM_HB_INSTRUMENT_CLASS`):** `FOREX_MAJOR, FOREX_MINOR, FOREX_EXOTIC, METAL, INDEX, ENERGY, CRYPTO, STOCK, OTHER`

**Baseline set for Part 1 (per timeframe; later Parts add their own parameters to the same table):**

| Parameter | M5 | M15 | M30 |
|---|---|---|---|
| EMA fast / slow | 20 / 50 | 20 / 50 | 20 / 50 (+ EMA 200) |
| RSI period | 14 | 14 | 14 |
| RSI divergence look-back (bars) | 40 | 40 | 30 |
| Efficiency Ratio period | 10 | 10 | 10 |
| Z-score look-back (bars) | 50 | 50 | 50 |
| Relative-volume average period | 20 | 20 | 20 |
| Bollinger period / deviation | 20 / 2.0 | 20 / 2.0 | 20 / 2.0 |
| Keltner period / multiplier | 20 / 1.5 | 20 / 1.5 | 20 / 1.5 |
| ATR period (measuring unit only) | 14 | 14 | 14 |
| "Climax candle" percentile (of the symbol's own candle ranges) | 97 | 97 | 97 |
| "News-spike veto" percentile | 99.5 | 99.5 | 99.5 |
| Calibration window (bars) | 10000 | 5000 | 3000 |

These are baseline values. The developer refines them during testing (per class and timeframe) and they stay coded.

**Class modifiers (baseline, coded):**

| Class | Behavior differences |
|---|---|
| FOREX_MAJOR / MINOR | Weekend closure rule; RelVolume weight x0.8 (tick volume is a weak proxy) |
| FOREX_EXOTIC | Wider-spread tolerance in percentile terms; reduced trading when spread is above its own 80th percentile; RelVolume weight x0.8 |
| METAL | Standard weights; stronger Volatility veto (spikes are common) |
| INDEX | Gap awareness at the cash open; RelVolume weight x1.2; weekend rule |
| ENERGY | Gap and inventory-news awareness; standard weights |
| CRYPTO | No weekend closure; Regime and ZScore weight x1.1; wider spike tolerance |
| STOCK | Gap awareness; RelVolume weight x1.2 |
| OTHER | Conservative set (higher confidence required) and a logged warning |

### G.2 Level 2: Calibrator (self-calibration from the symbol's own history)
This is the "automated tuning" that fits HuBot. It is **statistics, not optimization**, so the risk of curve-fitting is low.

At `OnInit` (and on a schedule, see below) `CHB_Calibrator` measures from the last N closed bars of each timeframe (window from the library):
- candle range distribution (percentiles)
- body and wick ratio distributions
- ATR distribution (percentiles)
- spread distribution (percentiles), read from the bars' spread field
- tick-volume distribution
- swing amplitude distribution (Part 2 adds this)
- zone penetration depth (how far price typically pokes beyond a level before it holds) (Part 2/6 adds this)

Thresholds are then expressed as **percentiles of the symbol's own data** (for example: "climax candle = range above the 97th percentile"). This is why one code base fits gold, an index and EURUSD without fixed pips.

**Safety rules for the Calibrator:**
1. **No look-ahead:** it only uses bars that are already closed at the current (real or simulated) time. This applies in the Strategy Tester too.
2. **Clamp to the library:** a calibrated value may move at most within 0.5x to 2.0x of the library's value for that class and timeframe. History cannot produce absurd settings.
3. **Smooth changes:** per recalibration a value may change by at most 15% from its previous value.
4. **Schedule:** at start, then once per day at the first M30 bar after the daily rollover. Never in the middle of an open trade's management.
5. **Log:** every calibration writes the old value, new value and reason to the log.

### G.3 Level 3: Outcome-based adaptation (OPEN, after the testing Part)
Recommended for a later phase: HuBot tracks its own closed-trade statistics per setup type and slowly adjusts confidence (not strategy rules) within a tight band (for example +/-20% around the library weight), only after at least 200 closed trades of that type, and never while in signal-only mode. Not built in Part 1.

### G.4 Offline tuning (developer only)
The MT5 Strategy Tester optimizer and walk-forward testing are used **by the developer** to refine the Library values per class and timeframe. The results are coded into `ParamLibrary`. The user never optimizes anything.

---

## H. Stops, targets and duration: human technique (D19, locked principles)

**Why not ATR multiples:** a fixed ATR multiple ignores where price can actually go. It places targets in empty space or beyond a strong obstacle, so they are often unreachable, and it places stops where they are statistically easy to hit. An expert trader instead asks: *where is my idea proven wrong, and where is the next place price will realistically stall?* HuBot does the same. ATR remains only a measuring unit and a spike filter.

Details are built in Part 6; the principles below are fixed now.

### H.1 Stop loss: at the invalidation point
- The stop goes **just beyond the structure that proves the reversal idea wrong** (the sweep/reversal extreme of the candidate).
- The buffer beyond that extreme is **the zone's typical penetration depth** (how far price usually wicks through this kind of level before holding, from zone memory and the Calibrator) **plus the current spread**. It is not an ATR multiple.
- If the zone has no memory yet, use the empirical wick-overshoot distribution of recent swing extremes on that timeframe.
- The stop is never tightened to make the trade look better. If the logical stop is too far for a sound reward:risk, **the trade is skipped**.
- The broker's stop level and freeze level are checked. If the stop is too close, it is pushed outward (never inward) only if the trade still passes the reward:risk gate; otherwise the trade is skipped.
- A sanity cap uses the symbol's own history: the stop distance must not exceed a percentile of that symbol's typical swing amplitude on the setup timeframe (value from the Calibrator).

### H.2 Take profit: at the next realistic obstacle
- **One take profit per trade** = the nearest meaningful obstacle ahead of entry that gives acceptable reward (opposing zone, prior swing, range boundary, a retracement of the prior leg), **placed just before it**, by the typical approach gap (price often turns before touching a zone). There is no second target, no runner and no partial close.
- **Reachability check from history (analog statistics):** HuBot's own detector is replayed on past bars (closed-bar only) to collect, for similar setups on this symbol, how far price actually travelled after the reversal (maximum favorable excursion), how far it went against the trade (maximum adverse excursion), and how many bars it took. The take profit is capped at a distance that a large majority of those past setups reached (baseline: the level reached by about 65% of analogs; the quantile is a library constant refined in testing).
- **Cold start:** until at least 30 analogs exist for a setup type, HuBot blends with the library prior and requires higher confidence.
- **Path clarity:** a strong obstacle sitting close in front of entry means the trade is skipped, as a human would.

### H.3 Reward:risk and expected value
- Gate: reward:risk to the take profit of at least 1.2, and positive expected value from the analog hit-rates (baseline constants, refined in testing).
- No fixed global RR is forced onto the market. The target comes from the chart; the gate only decides whether the trade is worth taking.

### H.4 Duration (bars)
- Duration = the analog distribution of bars needed to reach the take profit (take the 75th percentile as the expected duration).
- It becomes the **time stop**: if the trade has made no structural progress by that bar count, the forecast was wrong and the trade is closed or tightened.

### H.5 Management like a human
- **Break-even:** the stop moves to entry (plus spread) when price makes a confirmed structure step in favor (a new swing beyond entry), not at a fixed "+1R".
- **Trailing** behind confirmed M5/M15 swing points.
- **Invalidation exit:** if price closes back beyond the structure that justified the trade, close early.

### H.6 Lot size
Risk-based: `Lot = (Equity x RiskPct) / (stop distance in ticks x tick value)`, normalized to the broker's min, max and step. `RiskPct` is a built-in constant (section L).

### H.7 Spread filter (replaces any ATR-based spread limit)
A trade is allowed only if the current spread is **both** below the symbol's own spread percentile limit (from the Calibrator) **and** a small fraction of the planned stop distance (baseline: at most 12%).

---

## I. Instrument auto-detection (D4, D5)

### I.1 Detection method
Read at `OnInit`: `SYMBOL_TRADE_CALC_MODE`, `SYMBOL_PATH`, `SYMBOL_CURRENCY_BASE / PROFIT`, digits, contract size, tick size and value, volume min/max/step, stops level, freeze level, filling modes, trade mode, session times.

Classify by calc mode first, then path and name heuristics (XAU/XAG = metal, a known index list, BTC/ETH = crypto, a major-pairs list, and so on). If uncertain, use `OTHER` (conservative set) and log a warning. There is no manual override (no strategy inputs).

### I.2 Session handling (D5)
No session blocking. `CHB_InstrumentProfile` exposes `GetSession(time)` returning `ASIA / LONDON / NEWYORK / OVERLAP / OFF`. The server-time offset is detected automatically (live: from the difference between `TimeGMT()` and `TimeTradeServer()`; fallback: from the symbol's session times and the daily rollover). The session is stored with each decision record as a feature for later analysis. Liquidity protection comes from the spread limit and relative volume, not the clock.

---

## J. Event flow

| Event | Action |
|---|---|
| `OnInit` | Read the two inputs and log their values, check hedging account, build instrument profile, load library set, create DataManager and handles for M5/M15/M30, verify history is synchronized, run the Calibrator, init the 7 confirmations, acquire the one-instance-per-symbol lock, restore state, set a 1-second timer |
| `OnTick` | Cheap work only: update safety (daily loss, drawdown, spread, kill switch), detect new bars. If a new M5 bar closed, run the decision cycle |
| Decision cycle (per new M5 bar) | 1. Update data → 2. Structure and zones (M15/M30 only when their bar closed) → 3. Candle reading → 4. Reversal state machine → 5. Confirmations → 6. Forecast → 7. Risk check → 8. Order or manage → 9. Log |
| `OnTimer` | Pending-order expiry, connection and trading-allowed check, scheduled recalibration check, periodic state save, dashboard refresh (Part 9 only) |
| `OnTradeTransaction` | Detect fills and closes; update trade records and statistics |
| `OnDeinit` | Save state, release handles, release the instance lock |
| `OnTester` | Custom criterion (expectancy and drawdown based), defined in the testing Part |

### J.1 Data rules
- Before trading, verify that each timeframe has enough bars (at least the library's calibration window or the maximum available, never less than 1000) and that `SeriesInfoInteger(SERIES_SYNCHRONIZED)` is true. Otherwise wait and log.
- Every `CopyRates` / `CopyBuffer` call checks the returned count and handles failure.
- Heavy calculations (swing scan, zone clustering) run only on that timeframe's bar close, incrementally where possible.

### J.2 Magic number and instances
- Magic number is automatic: `HB_MAGIC_BASE + (hash of symbol name % 10000)`.
- Only one HuBot instance per symbol: a terminal global variable acts as a lock with a heartbeat. A second instance refuses to start and logs why.

---

## K. Output channels (D20)

- **Experts log and decision CSV: always on.** They cannot be disabled. The CSV is `MQL5/Files/HuBot/decisions_<symbol>.csv`, with one row per candidate event: time, TF, state, zone id, swing/zone prices, price-action score breakdown, indicator score breakdown, waits and caution factors, final confidence, forecast fields, session, spread, decision (traded or rejected plus reason). Prices and times are included so every detection can be checked against the chart by hand.
- **Not allowed on the chart:** trend lines, horizontal lines, rectangles/boxes, arrows, zone shading, text labels on the price area, and `Comment()` text.
- **Allowed on the chart:** only the dashboard panel (section K2), and only from Part 9.
- Until Part 9, HuBot shows nothing on the chart at all.
- Reserved forecast record (**this early version is extended and superseded by Part 6, section 6.10, which is the exact version to build**):

```cpp
struct SHB_Forecast
{
   int      direction;      // +1 / -1
   double   confidence;     // 0..100
   int      zoneId;
   double   entry, sl, tp, lots;
   int      durationBars;   // on the trigger TF (M5)
   datetime expiry;
   string   reasons;        // human-readable explanation
};
```

---

## K2. Dashboard panel (D22, Part 9): design FINALIZED with the user

**Status:** design approved by the user (change log 0.16, decisions D91-D94). The panel is **built in Part 9** (`MQL5/Include/HuBot/Dashboard.mqh`, `CHB_Dashboard`). It is **read-only**: it displays state and never changes any trading logic, order or risk decision.

### K2.1 Placement and rendering rules

- Top-left corner of the chart: `CORNER_LEFT_UPPER`, panel origin `(12, 12)`. Fixed in screen space - scrolling or zooming the chart does not move it, and it never covers the middle of the price area.
- Objects: one solid background rectangle, 1-px separator rectangles, and text labels. Every object: `OBJPROP_SELECTABLE=false`, `OBJPROP_HIDDEN=true`, `OBJPROP_BACK=false` (above the candles; the user cannot drag or select them). No other chart objects ever exist (D20).
- **No truncation, no overlap (hard rule, D93):** every row is measured with `TextGetSize()`; the panel width = longest row + 2 x padding; rows advance by fixed vertical steps (font height + gap). Whenever a row's text gets longer, the panel re-measures and widens **before** the text is written. Test K2-T1 proves it with the longest realistic strings.

### K2.2 Appearance (locked to the user's reference picture, D92)

| Element | Value |
|---|---|
| Panel background, solid | `C'0,43,54'` (#002B36) |
| All text | `C'131,148,150'` (#839496) |
| Separator lines (1 px) | `C'46,81,90'` (#2E515A) |
| Font | `Segoe UI` - headers **size 11**, all other text **size 10** |
| Header weight | chart labels have no bold flag: headers are drawn twice, offset by 1 px |
| BUY / SELL words | BUY `C'38,166,91'`, SELL `C'229,72,77'` - **only** in the FORECAST and TRADE groups; inside the EVENTS / ACTION rows these words stay neutral |
| Profit / Loss number | profit `C'38,166,91'`, loss `C'229,72,77'` |
| Everything else | neutral text color - no other color anywhere (warnings included) |

### K2.3 Layout (exact, top to bottom)

```text
HUBOT v0.16 · HEDGING · DEMO (12345678) · 14:32:05                  [header, 11]
XAUUSD · METAL · OPEN · spread 12                                    [10]
────────────────────────────────────────────────────────────
SETTINGS                                                            [11]
Auto-ON · Risk bypass-OFF                                           [10]
────────────────────────────────────────────────────────────
MARKET                                                              [11]
Up (steady) · Support 2,632 · Resistance 2,652                      [10]
────────────────────────────────────────────────────────────
FORECAST                                                            [11]
BUY                                                                 [10] colored
Entry 2,640.50 · Lot 0.32 · SL 2,637.50 (-$68.40) · TP 2,651.80 (+$118.20) · ~22 bars (~110 min)   [10]
────────────────────────────────────────────────────────────
TRADE                                                               [11]
BUY · LIMIT                                                         [10] colored
Entry 2,640.10 · Lot 0.32 · SL 2,637.50 (-$68.40) · TP 2,651.80 (+$118.20) · P/L +$42.10 · To target +$36.10 · ask 2,645.40   [10] P/L colored; ask/bid always last
bars 7/22 · 35/110 min                                              [10]
────────────────────────────────────────────────────────────
EVENTS / ACTION                                                     [11]
Forecast · 14:05 BUY · skipped: target too close                    [10] neutral
Trading · 14:12 BUY limit filled @ 2,640.10                         [10] neutral
────────────────────────────────────────────────────────────
HISTORY                                                             [11]
5 signals · 2W / 1L · +$96.40                                       [10] net follows profit/loss colors
```

### K2.4 Group rules (what each line shows, and its states)

1. **Header (11):** `HUBOT v{version} · HEDGING · {DEMO|REAL} ({account number}) · {server time}`. The clock comes from `TimeTradeServer()` and ticks every second; DEMO/REAL from `AccountInfoInteger(ACCOUNT_TRADE_MODE)`.
2. **Symbol line (10):** `{symbol} · {instrument class} · {OPEN|CLOSED|PAUSED} · spread {n}`. The spread updates every second; PAUSED shows when HuBot is paused (safety halt, halt flag, market closed).
3. **SETTINGS (11 + one 10):** `Auto-{ON|OFF (paper)} · Risk bypass-{OFF|ON}` - straight from the two inputs `InpAllowTrading` / `InpDisableRiskManagement`.
4. **MARKET (11 + one 10):** `{Up|Down|Side} ({steady|choppy}) · Support {price} · Resistance {price}` - the M30 trend phase and Efficiency-Ratio rank (Part 2), support/resistance = nearest key zones below/above price (Part 2). No level yet - `—`.
5. **FORECAST (11, exactly two rows):**
   - row 1: `BUY` or `SELL` (colored); no forecast - `Waiting for a setup` (neutral).
   - row 2: `Entry {p} · Lot {l} · SL {p} ({money}) · TP {p} ({money}) · ~{N} bars (~{N} min)`; no forecast - `—`.
6. **TRADE (11, exactly three rows) - HuBot's own positions only** (magic-number filtered; manual trades are never displayed):
   - row 1: `{BUY|SELL} · {LIMIT|OPEN}` (direction colored) - `LIMIT` until the order fills, then `OPEN`; no trade - `no open trade (auto)`.
   - row 2: `Entry {p} · Lot {l} · SL {p} ({money}) · TP {p} ({money}) · P/L {money} · To target {money} · {ask|bid} {price}` - **ask for a BUY, bid for a SELL, always the last item, live every second**; P/L colored by sign; no trade - `—`.
   - row 3: `bars {x}/{N} · {x}/{N} min` - bars update on every M5 close, minutes every second; no trade - `—`.
7. **EVENTS / ACTION (11, exactly two rows)** - the one most important / latest line each, newest first, **fully neutral text**:
   - row 1 (forecast): `Forecast · {HH:MM} {latest important forecast decision}`.
   - row 2 (trading): `Trading · {HH:MM} {latest important trade event}`.
   - nothing yet - `none yet`. Source: decision CSV + trade records (last entries).
8. **HISTORY (11 + one 10):** `{N} signals · {W}W / {L}L · {net}` - today's tally from `TradeLedger`; the net number is a profit/loss value and follows the profit/loss colors.

Money values use the account currency (`AccountCurrency()`), prices use `_Digits`, and both bars and minutes are always shown.

### K2.5 Refresh and resources (D94)

- `OnTimer` at **1 Hz**: clock, spread, ask/bid, P/L, minutes, history net.
- On each **new bar (M5 close)**: bars `x/x`, market trend/levels, forecast rows if changed.
- On **events** (fill, decision, state change): the two EVENTS / ACTION rows and the forecast/trade rows.
- Text is written **only when it changed** (guarded `SetString`) - no flicker; the panel re-measures only when a row got longer.
- The object count is constant for the EA's lifetime (created once in `Init`, updated in place) - no leaks.
- The dashboard never calls any risk, order or state-changing function (read-only proof: test K2-T5).

### K2.6 Deliverables and acceptance tests (Part 9)

**Deliverables:** `MQL5/Include/HuBot/Dashboard.mqh` (`CHB_Dashboard`: `Init`, `Refresh`, `Shutdown`, measurement helper), wired into `CHB_Controller` and the `OnTimer` refresh. **No new inputs** - the EA keeps exactly the two inputs of section L.

**Tests:**
- **K2-T1 - fits, always:** with the longest realistic strings (5-digit symbols, 8-digit prices, large money values, 7-digit account numbers) every row satisfies `TextGetSize() <= panel width - 2 x padding` and the vertical steps never overlap.
- **K2-T2 - chart stays clean:** the object list is exactly panel + separators + labels; every object is non-selectable; no `Comment()`, no lines, arrows or zones.
- **K2-T3 - color rule:** only the FORECAST/TRADE direction words and profit/loss numbers differ from the base text color; the EVENTS / ACTION rows are fully neutral.
- **K2-T4 - manual trades hidden:** positions carrying a foreign magic number never appear in the TRADE group.
- **K2-T5 - read-only:** with the dashboard on versus off, the hash of RiskManager / TradeState / PlanAudit state is identical after 1000 refreshes.
- **K2-T6 - light:** object count constant and refresh rate <= 1 Hz across a 24-hour run; no memory growth.
- **K2-T7 - states:** DEMO/REAL and account number correct; PAUSED appears on halt; `Risk bypass-ON` appears; empty states render for no forecast / no trade / no events.
- **K2-T8 - live values:** spread, ask/bid, P/L and clock tick at 1 Hz; bars `x/x` increments on each M5 close.

---

## L. The two inputs and the compile-time constants in `Config.mqh`

**HuBot has exactly two inputs (D17, D81, D82).** They are declared at the top of `HuBot.mq5` and passed to `CHB_Controller::Init` at startup. No other `input` variable may exist anywhere in the code. Everything else remains a compile-time constant in `Config.mqh` or comes from section G.

```cpp
// --- The ONLY two inputs in the entire EA (D17, D81, D82) ---
input bool InpAllowTrading = false;           // Allow trading: false = signal-only (paper broker, no order is ever sent); true = real orders are sent (demo or real account)
input bool InpDisableRiskManagement = false;  // Do not allow risk management to block: true = bypass ALL risk blocks (locks, halt flag, caution ladder / 3-loss probation) and keep placing orders per the forecast

// --- Compile-time constants in Config.mqh (no inputs) ---
#define HB_LOG_LEVEL           HB_LOG_INFO

// Built-in standard risk values (baseline). Philosophy (Part 4, section 4.7): few HARD locks, short waits,
// and graduated caution for everything about trade quality. Numbers are J-tagged baselines, finalized in Part 7.
#define HB_RISK_PER_TRADE_PCT  0.5    // % of equity risked per trade at risk multiplier 1.0 (confidence may scale up to HB_RISK_MAX_PCT)
#define HB_RISK_MAX_PCT        1.0

// HARD LOCKS (money and system safety only; each has a defined end except the drawdown lock)
#define HB_MAX_DAILY_LOSS_PCT  3.0    // no new orders until the next server day
#define HB_MAX_DRAWDOWN_PCT    10.0   // halt until manually reset (the only lock without an automatic end)
#define HB_EMERGENCY_DRAWDOWN_PCT 15.0 // close all HuBot positions and halt (Part 7)
#define HB_MAX_OPEN_RISK_PCT   1.5    // total open risk across positions, % of equity
#define HB_MAX_MARGIN_USE_PCT  50.0   // order skipped if it would use more than this share of free margin
#define HB_MAX_MINLOT_RISK_MULT 2.0   // order skipped if the minimum lot risks more than this multiple of the intended risk

// GRADUATED ACCOUNT CAUTION (never a lock): lowers risk and raises the confirm threshold
//   daily loss >= 1.5%         : risk x0.50
//   drawdown from peak >= 4%   : risk x0.75, confirm threshold +3
//   drawdown from peak >= 7%   : risk x0.50, confirm threshold +8
//   2 consecutive losses       : risk x0.75, confirm threshold +5
//   3+ consecutive losses      : "probation": risk x0.50, confirm threshold +8, until one win or 6 hours pass
#define HB_MAGIC_BASE          20260000
```

Behavior of the two inputs:
- **Analysis on/off** is the terminal's Algo Trading button and attaching/removing the EA.
- **`InpAllowTrading` (D81):** `false` (default) = signal-only: the full chain runs on the paper broker (`CHB_VirtualBroker`), producing complete trades, results and statistics, and **no order is ever sent**. `true` = real orders are sent through `CHB_OrderExecutor`.
- **Demo or real account (D83):** with `InpAllowTrading = true` the build trades on a **demo account and on a real account from the very beginning — no compile-time allowance (`HB_ALLOW_REAL_ACCOUNT` and `HB_BUILD_MODE` are removed), no later switch to enable anything.** The account type never gates execution.
- **`InpDisableRiskManagement` (D82):** `false` (default) = all risk protection behaves exactly as specified (hard locks, halt flag file, account caution ladder). `true` = HuBot **bypasses every risk-management placement block** and keeps placing orders per the forecast:
  - **bypassed:** `DAILY`, `DRAWDOWN`, `EMERGENCY` (no close-all; the halt flag is neither written nor obeyed), `OPEN_RISK`, the 50% `MARGIN` policy, `CLOSURE_WINDOW`, and the whole account caution ladder — `GetAccountCaution` returns `thresholdAdd 0` / `riskMult 1.0`, so there is no daily-loss step, no drawdown step, no 2-loss step and no 3-loss probation;
  - **never bypassed:** `SYSTEM` checks (hedging account, trading allowed, market open, history ready, valid quotes, kill switch), physical broker limits (volume min/max/step, actual free margin, stops and freeze levels — the broker can still reject an order), the Part 6 forecast gates F1 to F9 (they *are* the forecast), and the management of open trades (server SL/TP, invalidation exit, time stop, break-even, trailing);
  - every bypassed block is logged as a **WARNING** each time it would have fired, and the bypass applies only to **placing new orders** — open trades keep being managed normally.
- **Drawdown halt** (when not bypassed) is stored in the shared flag file `MQL5/Files/HuBot/halt_<account>.flag`, which every HuBot instance obeys and which survives restarts. Manual reset means deleting that file (Part 7).
- All strategy thresholds come from section G.

---

## M. Persistence and recovery

`CHB_StateStore` saves to `MQL5/Files/HuBot/<symbol>_<magic>.dat` every N minutes and on deinit:
- active candidates and their states
- zone memory
- latest calibration values
- risk counters (daily loss, consecutive losses, pause-until time, drawdown halt flag)
- active trade plans keyed by position ticket

On start it restores state and **re-adopts open positions by magic number**, recreating their trade plans (SL/TP, duration, time-stop bar). In the Strategy Tester, state loading is disabled so runs are clean.

---

## N. Logging

- Experts log and decision CSV are **always on** (D20). Only the verbosity level can differ: ERROR, WARN, INFO, DEBUG (compile-time constant, default INFO).
- Every calibration, rejected candidate, veto, forecast and order event is logged with its reason.
- Decision CSV as described in section K.

---

## O. Part 1 deliverables and acceptance tests

**Build status (0.18): BUILT.** All nine deliverables below exist in the repository's `MQL5/` tree (18 files, one module at a time with file-path headers and per-module self-test checklists, per section A). The 15 acceptance tests await the user's MT5 compile and run ("okay or not" loop). Parts 2-10 are not built.

**Deliverables (build order):**
1. `Config.mqh` (constants, enums, structs; no inputs)
2. `Logger.mqh`
3. `InstrumentProfile.mqh`
4. `ParamLibrary.mqh` (table structure for class x timeframe, baseline values from section G)
5. `DataManager.mqh` (closed-bar access, new-bar detection per TF, history checks)
6. `Calibrator.mqh` (market statistics: range, wick/body, ATR, spread, volume percentiles; clamp and smoothing rules)
7. `IConfirmation.mqh` + `ConfAggregator.mqh` + the 7 confirmation classes (Part 1 builds the classes and their indicator calculations; their use in scoring is completed in Part 5)
8. `StateStore.mqh` (skeleton save/load)
9. `Controller.mqh` and `HuBot.mq5` (declares the two inputs of section L and forwards them to the Controller)

**Acceptance tests (all must pass):**
1. Compiles with 0 errors and 0 warnings.
2. The EA's Inputs tab contains **exactly two inputs** — `InpAllowTrading` (false) and `InpDisableRiskManagement` (false) — and no other `input` variable exists anywhere in the code.
3. On a **netting** account HuBot refuses to start with the hedging message. On a hedging account it starts.
4. Attached to EURUSD M5: log shows `FOREX_MAJOR`, the library set chosen for each timeframe, account type, digits, tick value, volume limits.
5. Attached to XAUUSD M15 and a US index: `METAL` and `INDEX` are detected, with different library sets and different calibrated values in the log.
6. The Calibrator logs old value, new value and clamp result for each threshold; no calibrated value falls outside 0.5x to 2.0x of the library value.
7. Changing the chart timeframe (M5 to H1) does not change behavior: M5/M15/M30 data are still read.
8. The log prints "New M5 bar closed" exactly once per closed bar, never on every tick. M15 and M30 close messages appear at the correct times.
9. When history is not ready, HuBot waits and logs; no crash.
10. A second HuBot instance on the same symbol refuses to start.
11. Strategy Tester (every tick based on real ticks) runs without errors over a multi-month period, with no look-ahead in calibration.
12. Removing and re-attaching the EA restores state without error.
13. With `InpAllowTrading = false` no order is ever sent (paper broker). With `InpAllowTrading = true` orders are sent on both a demo and a real account with no other switch (D83).
14. **No line, box, arrow, label or `Comment()` text** appears on the chart (the dashboard does not exist until Part 9).
15. The Experts log and the decision CSV are written in every run and cannot be disabled.

---

# PART 2: The Multi-Timeframe Map (Swings, Trend Phase, Zones, Zone Memory)

**Status:** BUILT in v0.19 - compiled in MT5 (0 errors / 0 warnings) and runtime-verified (warm-up, Experts log, zones CSV, structure_events CSV) | **Builds:** `CHB_StructureEngine` and its sub-modules | **Depends on:** Part 1 (`DataManager`, `ParamLibrary`, `Calibrator`, `Logger`, `StateStore`)

**Builder rule for this Part:** build only the map. Do **not** build candle reading (Part 3), the reversal state machine (Part 4), indicator scoring (Part 5) or the forecast (Part 6). Part 2 describes the market; it never creates a trade signal and never sends an order. Only the two inputs of section L exist (no other input), and no chart drawings.

---

## 2.0 Part 2 decisions (locked)

| # | Topic | Decision |
|---|---|---|
| D23 | Swing method | Fractal pivots + a significance filter whose size comes from the **symbol's own history** (never fixed pips). A swing is confirmed only after R closed bars, so it never repaints |
| D24 | Trend phase | Defined by **market structure** (higher highs/lows, lower highs/lows, range, transition), with an **exhaustion score** laid over it. Indicators are not used in Part 2 |
| D25 | Structure events | BOS and CHoCH are detected by a **candle close** beyond a level (a wick alone is only a "sweep") |
| D26 | Zones | A zone is a **band** (wick tip to body edge), built from several sources, merged across timeframes into one master list |
| D27 | Zone memory | Each zone keeps touches, reaction strength, penetration depth and recency, and has a **0-100 score** and a **lifecycle state** (fresh, tested, weakened, broken, flipped) |
| D28 | Higher timeframe | **M30 has the last word.** Part 2 produces an `alignment` value that Part 4 must respect |
| D29 | Key levels data | Previous day/week/session levels are computed from **M30 bars**; no extra timeframe is read (keeps D2) |
| D30 | Warm-up | At start HuBot rebuilds the map by replaying history **bar by bar** with the same code as live, so live and Strategy Tester behave identically |
| D31 | Verification | Without chart drawings, Part 2 is verified through the Experts log and two CSV files (section 2.12), checked by hand against the chart |
| D54 | Location self-check | HuBot measures how well its own zone scores predict real reactions **on each symbol** (Location Scorecard, section 2.6.5) and downgrades a zone class that proves unreliable. It never upgrades automatically |

---

## 2.1 What Part 2 produces and who uses it

| Output | Used by |
|---|---|
| Swings and legs per timeframe (with sweep flags) | Part 3 (location of a candle), Part 4 (structure break, liquidity sweep), Part 6 (Fibonacci, measured move) |
| Trend phase, strength, exhaustion, BOS/CHoCH events | Part 4 ("is there something to reverse?" and confirmation), Part 5, Part 6 |
| Zones with score, state and penetration statistics | Part 3 (location weight), Part 4 (candidate at a zone), Part 6 (targets and stop buffer) |
| Map context and alignment | Part 4 (higher-timeframe caution and reversal class) |

---

## 2.2 Timeframe roles and hand-off (locked)

| TF | Role | Produces | Refreshes on |
|---|---|---|---|
| M30 | Main map | Main swings, phase, **major zones**, previous day/week/session levels, round numbers | M30 bar close |
| M15 | Setup | Main swings, phase, **setup zones**, range edges | M15 bar close |
| M5 | Trigger | Main **and minor** swings, trigger structure events, **minor zones** | M5 bar close |

Update order inside one decision cycle: **M30, then M15, then M5** (higher timeframe first). A timeframe is only updated when its own bar has closed.

**Hierarchy rules (enforced later in Part 4, supported here):**
1. **H1: the higher timeframe has the last word.** Alignment (section 2.7) is decided by M30 first, then adjusted by M15.
2. **H2: a reversal candidate must sit at a qualified zone**: a zone with **effective** class NORMAL or better (after the Location Scorecard, section 2.6.5), originating from M30 or M15 (or a merged zone that includes one). An M5-only zone cannot qualify a candidate alone. Part 2 provides `IsAtQualifiedZone()`.
3. **H3: targets are taken from M30 zones first, then M15, then M5** (used by Part 6).
4. **H4: stop buffers use the zone's measured penetration depth** (section 2.6), with M5 structure for precision (used by Part 6).
5. **H5: all zones live in one master list** with a `tfMask`, so a level seen on several timeframes is one zone with higher confluence.

---

## 2.3 Swing detection

### 2.3.1 Layers
- **MAIN layer:** M30, M15 and M5. Used for trend phase and zones.
- **MINOR layer:** M5 only (smaller pivots). Used for trigger structure (the small breaks that confirm a reversal in Part 4).

### 2.3.2 Step 1: raw pivots (closed bars only)
Bar `i` is a **raw pivot high** if its high is strictly greater than the highs of the `L` bars to its left and greater than or equal to the highs of the `R` bars to its right. On equal highs the earliest bar wins. Raw pivot low is the mirror. The pivot is **confirmed only when `R` bars after it have closed**, so confirmation always lags by `R` bars. This delay is accepted: it is the price of never repainting.

### 2.3.3 Step 2: significance filter and alternation
Maintain a list of **accepted swings** that alternates high, low, high, low. For each new raw pivot, compare it with the last accepted swing:
- **Same type** (high after high, or low after low): keep the more extreme one. The other is marked `SUPERSEDED` (kept in memory because its price still matters for zones and liquidity).
- **Opposite type:** accept only if the amplitude `|price - lastAcceptedPrice|` is at least `SwingMinAmplitude(tf, layer)`. Otherwise ignore it as noise.

`SwingMinAmplitude = max( P(tf, layer) of the calibrated raw-leg amplitude distribution , SwingSpreadFloorMult x median spread )`

The Calibrator builds the raw-leg distribution from consecutive alternating raw pivots over the calibration window, using the same `L` and `R`. Result: noise is removed in proportion to how the symbol actually moves.

### 2.3.4 Determinism
The engine is incremental and deterministic: results at bar `t` depend only on bars up to `t`. A swing may be superseded by a more extreme same-type pivot before an opposite swing qualifies; this is recorded, not hidden.

### 2.3.5 Sweep flag (liquidity)
For the last 20 accepted swings (library value), on every new bar check whether price traded beyond the swing:
- `swept = true` and `sweptTime` set when a later bar's high exceeds a swing high (or its low breaks a swing low).
- `sweptByClose = true` if that bar also **closed** beyond the swing (a break); `false` if only the wick went beyond and the bar closed back (a sweep).

Part 4 interprets these flags; Part 2 only records them.

### 2.3.6 Legs
A **leg** connects two consecutive accepted swings. For each leg store: direction, amplitude, bars, speed (`amplitude / bars`), and **efficiency** = `|close_end - close_start| / sum(|close_k - close_(k-1)|)` over the leg (1.0 = perfectly straight, near 0 = choppy). A leg is an **impulse** if it goes in the phase direction, otherwise a **correction**.

---

## 2.4 Trend phase

Computed per timeframe on the MAIN layer (and on the M5 MINOR layer for trigger structure).

### 2.4.1 Phase values (`ENUM_HB_PHASE`)
| Phase | Rule |
|---|---|
| `UNDEFINED` | Fewer than 4 accepted swings |
| `UPTREND` | Last two swing highs rising **and** last two swing lows rising |
| `DOWNTREND` | Last two swing highs falling **and** last two swing lows falling |
| `RANGE` | At least `RangeMinSwings` (4) swings where highs stay within a band and lows stay within a band (band width at most 0.5 x median leg amplitude) and no consistent sequence exists |
| `TRANSITION` | Anything else (mixed or expanding swings) **or** a CHoCH has just occurred and no new sequence has formed yet |

`seqCount` = number of consecutive HH/HL (or LH/LL) pairs.

### 2.4.2 Structure events (`ENUM_HB_EVENT_TYPE`)
All events require a **candle close**. Define `BreakBuffer(tf) = max( BreakMinSpreadMult x median spread , BreakLegFrac x median leg amplitude )`.
- **BOS (break of structure, continuation):** in an UPTREND a close above the last confirmed swing high by at least `BreakBuffer` (`BOS_UP`); in a DOWNTREND a close below the last swing low (`BOS_DOWN`).
- **CHoCH (change of character, first sign of reversal):** in an UPTREND a close below the **protected swing** by at least `BreakBuffer` (`CHOCH_DOWN`); in a DOWNTREND a close above it (`CHOCH_UP`).
  - The **protected swing** is, in an UPTREND, the swing low that launched the latest swing high (the last higher low); in a DOWNTREND, the swing high that launched the latest swing low (the last lower high).
- **RANGE_BREAK_UP / DOWN:** a close beyond the range band by at least `BreakBuffer`.
- A **CHoCH immediately sets the phase to `TRANSITION`**. It resolves to a new UPTREND/DOWNTREND/RANGE when a new swing sequence qualifies, or back to the old trend if a BOS in the old direction occurs.
- A wick beyond a level without a close beyond it is **not** an event (it is a sweep, section 2.3.5).

Each event is stored as `SHB_StructEvent` (time, tf, layer, type, level, close price, phase after). Events are computed for the MAIN layer on all timeframes and the MINOR layer on M5.

### 2.4.3 Trend strength (0..1)
```
strength = clamp01( wA * min(seqCount,4)/4
                  + wB * avgImpulseEfficiency(last 2 impulse legs)
                  + wC * clamp01( (meanImpulseAmp / meanCorrectionAmp - 1) / 2 ) )
```
Baseline weights `wA, wB, wC = 0.4, 0.3, 0.3` (library). `isStrong = strength >= 0.70 AND NOT isExhausted`.

### 2.4.4 Exhaustion score (0..1): "the trend is still intact but the push is weakening"
Computed only in UPTREND/DOWNTREND, from legs only (no indicators, no candle shapes: those enter in Parts 3 and 5):

| Part | Meaning | Value |
|---|---|---|
| e1 | Last impulse amplitude shrinks versus the mean of the previous two impulses | `clamp01((1 - ratio)/0.5)` |
| e2 | Last impulse speed shrinks (same method) | `clamp01((1 - ratio)/0.5)` |
| e3 | Latest swing in trend direction failed to beat the previous one | 1.0 if it did not make a new extreme (lower high in an uptrend); 0.6 if it exceeded it by less than the zone's typical penetration; else 0 |
| e4 | Pullbacks are deepening (correction/impulse ratio rising versus the previous pair) | `clamp01((ratioLast - ratioPrev)/0.3)` |

`exhaustion = 0.30 e1 + 0.25 e2 + 0.25 e3 + 0.20 e4` (library weights). `isExhausted = exhaustion >= 0.60`.

### 2.4.5 Output struct
`SHB_PhaseInfo`: phase, strength, exhaustion, isStrong, isExhausted, seqCount, protectedSwingId, last BOS/CHoCH time and price, phaseAgeBars.

---

## 2.5 Zones: sources, geometry, merging, lifecycle

### 2.5.1 Zone sources (bit mask `HB_SRC_*`)
| Source | How it is built | Timeframes |
|---|---|---|
| `SWING_CLUSTER` | Two or more accepted/superseded swings of the same side whose zones overlap or are within `ClusterTolerance` | M30, M15, M5 |
| `IMPULSE_ORIGIN` | Swing that started an impulse leg with amplitude at or above the 90th percentile of the symbol's legs, speed at or above the 75th percentile, and that caused a BOS or CHoCH. The zone is that swing's zone (the base before the move). Fresh until revisited | M30, M15 |
| `PREV_DAY` | Previous day high and low (server-time midnight boundary), from closed M30 bars | built on M30 |
| `PREV_WEEK` | Previous week high and low, from closed M30 bars | built on M30 |
| `SESSION` | High and low of the last completed Asia, London and New York sessions (via `GetSession`) | built on M30 |
| `RANGE_EDGE` | Upper and lower boundary of a detected RANGE phase | M30, M15 |
| `ROUND` | Round-number levels (section 2.5.4) | built on M30 |
| `GAP` | Edges of an opening gap larger than the 90th percentile of the symbol's gaps. **Enabled only for INDEX, STOCK, ENERGY** | M30, M15 |

### 2.5.2 Zone geometry
- **Swing zone:** from the pivot candle's **wick tip to its body edge**. For a swing high: `[max(open,close), high]`; for a swing low: `[low, min(open,close)]`. This is what a human draws.
- **Thin sources** (previous day/week, session, round, gap): a band centered on the level with thickness `t = max(ZoneThicknessRef, 3 x median spread)`.
- `ZoneThicknessRef(tf)` = the `ZoneThicknessPct` percentile (baseline 60) of the symbol's pivot-candle wick lengths on that timeframe (Calibrator).
- **Cluster rule:** two swing zones of the same side merge when the gap between them is at most `ClusterTolerance = ClusterTolFactor x ZoneThicknessRef`. A cluster containing both highs and lows (price reacted from both sides) gets `role = BOTH`.
- **Maximum width:** `ZoneMaxWidthLegFrac x median leg amplitude(tf)` (baseline 0.30). If a cluster is wider, keep the densest sub-cluster and let the remaining members form separate zones.
- **Role:** swing highs create `RESISTANCE`, swing lows create `SUPPORT`. For `BOTH`, queries treat it as support when price is above it and resistance when price is below it.

### 2.5.3 Merging across sources and timeframes
If two zones overlap by at least 50% of the narrower zone's width, merge them: bounds = the higher-timeframe zone's bounds (or the union, limited to the maximum width); `sourceMask` and `tfMask` are OR-ed; touch histories are concatenated and de-duplicated by touch time; the lowest id of the higher-timeframe zone survives. `confluence = number of distinct sources + number of distinct timeframes - 1`.

### 2.5.4 Round numbers (automatic per symbol)
`roundStep` = the largest value in `{1, 2, 5} x 10^k` that does not exceed `medianDailyRange / RoundStepDivisor` (baseline divisor 4; median daily range from closed M30 bars). Example: a typical EURUSD day of about 0.0070 gives a step of 0.001; a typical gold day of about 25 gives a step of 5. A level is **major** if it is a multiple of `10 x roundStep`. Keep the chosen step unless the median daily range changes by more than 2x (hysteresis). Only levels within the relevance range of the current price become zones.

### 2.5.5 Lifecycle (`ENUM_HB_ZONE_STATE`)
| State | Meaning | Transition rule |
|---|---|---|
| `FRESH` | Created, never validly touched | Initial state |
| `TESTED` | At least one touch with a real reaction | FRESH to TESTED on a finalized touch with `reactionScore >= ReactionMinForTested` (0.25) |
| `WEAKENED` | Reactions are fading | TESTED to WEAKENED when the last two reactions are each below 0.7 x the mean of the earlier ones, or there are 4+ touches and the latest reaction score is below 0.30 |
| `BROKEN` | Price accepted beyond the zone | A candle closes beyond the far edge by at least `BreakBuffer` and the next `BreakConfirmBars` (2) closes do not return. A close that comes back is a **failed break = sweep**, not a break |
| `FLIPPED` | Old support became resistance (or the reverse) | BROKEN to FLIPPED when, within `FlipWindowBars`, price retests the zone from the other side and holds (reaction at or above `ReactionMinForTested`). Role reverses and the score is reset to 60% of its pre-break value |
| `ARCHIVED` | No longer relevant | Score below `ArchiveFloorScore` (10) for a long time, or far from price and last touched more than 3 half-lives ago, or BROKEN without a flip for `ArchiveAfterBars`. Archived zones are kept in a compact list (max 200) for analog statistics (Part 6) |

Limits: at most `MaxZones` active zones per timeframe (M30 30, M15 30, M5 20). Only zones within `ZoneRelevanceLegs` (baseline 6) x the median M30 leg amplitude of current price are actively scored; others sleep.

---

## 2.6 Zone memory and score (D27)

### 2.6.1 What a touch is
A **touch** starts when a bar's range enters the zone after price has been outside it for at least `MinSeparationBars`, and ends when price leaves. Consecutive bars inside the zone are **one touch**, never several.

For each finalized touch store `SHB_ZoneTouch`:
- `time`, `barsInside`
- `penetrationDepth`: the maximum distance price travelled **beyond the zone's far edge** during the touch (0 if it stayed inside)
- `swept`: true if it went beyond the far edge but the bar closed back (wick-only)
- `broke`: true if it ended as a break (zone moves to BROKEN)
- `reactionAmp` and `reactionScore` (below)

### 2.6.2 Reaction strength
After the touch ends on the **same side it entered** (a rejection), measure over the next `ReactionWindowBars`:
- `ampRatio = maxFavorableMoveAwayFromZone / medianLeg(tf)`
- `speedFactor = clamp( refBars / barsToHalf , 0, 1.5 ) / 1.5` where `barsToHalf` is the number of bars price needed to move `0.5 x medianLeg` away, and `refBars` = half the median leg duration of that timeframe
- `reactionScore = clamp01( 0.7 x clamp(ampRatio/1.5, 0, 1) + 0.3 x speedFactor )`

A touch whose reaction window is not finished is `pending`: it is ignored in scoring until finalized. This guarantees no look-ahead.

### 2.6.3 Score (0..100)
```
score = 100 x clamp01( wR x Reaction + wT x Touches + wC x Recency + wF x Confluence + wTF x TFweight )
```
Baseline weights: `wR 0.35, wT 0.15, wC 0.15, wF 0.20, wTF 0.15`.

- **Reaction** = `0.5 x recencyWeightedMeanReaction + 0.5 x min(strongCount,3)/3`, where a touch is *strong* if `reactionScore >= 0.60`. A recency weight is `0.5 ^ (barsSinceTouch / halfLifeBars)`. For a FRESH zone with no touches, Reaction = the **source prior** (section 2.10).
- **Touches** = `min(validTouches, 4)/4`, multiplied by 0.5 if the zone is `WEAKENED` (many weak touches are a warning, not a strength).
- **Recency** = `0.5 ^ (barsSinceLastTouchOrCreation / halfLifeBars)`.
- **Confluence** = `min(confluence - 1, 3)/3`.
- **TFweight** = M30 1.0, M15 0.7, M5 0.4.

`scoreClass`: WEAK (< 35), NORMAL (35-59), STRONG (60-79), MAJOR (80 and above). A BROKEN zone scores 0 for its old role.

**Intended behavior (acceptance targets):**
- A zone with three strong reactions scores clearly higher than a single-touch zone.
- A recent reaction scores higher than the same reaction long ago.
- A zone whose reactions are fading scores lower than one whose reactions are steady.
- A zone seen on M30 and M15 and as a previous-day level scores higher than any one of them alone.

### 2.6.4 Statistics exported for Part 6
Per zone: `penetrationMedian` and a high percentile of `penetrationDepth` over its touches (the typical "poke through" before it holds, used for stop buffers); `reactionMean`; and the median reaction amplitude (used as an analog for target distance). If a zone has fewer than 2 touches, fall back to the timeframe-wide distribution from the Calibrator.

### 2.6.5 Location Scorecard: HuBot measures its own location accuracy (D54)

Placing a level correctly is the hardest part of reading a chart, and no scoring formula is right on every symbol. So HuBot **measures how well its own zone scores predict real reactions on this symbol** and protects itself when they do not.

- Every finalized touch (section 2.6.1) is recorded with the zone's class **at the time of the touch**, its primary source, its origin timeframe and the outcome: `HELD` (`reactionScore >= ReactionMinForTested`), `STRONG_HELD` (`>= StrongReaction`) or `BROKE`.
- For each class (WEAK, NORMAL, STRONG, MAJOR) it keeps `N`, `holdRate = HELD / N`, `strongRate` and `breakRate`. The table is built during warm-up replay, updated live, saved with the state, and logged at each daily calibration and at the end of a Strategy Tester run (so the developer can check that a higher class really gives a higher hold rate).
- **Effective class (safety-only adjustment):** for a class with `N >= ScorecardMinN`, if `holdRate < ScorecardMinHold`, every zone of that class is treated as **one class lower** (MAJOR becomes STRONG, STRONG becomes NORMAL, NORMAL becomes a *downgraded NORMAL*, which Part 4 handles as SOFT quality). The change is logged as a WARNING. Classes are **never upgraded automatically**.
- `GetEffectiveClass(zone, downgraded)` returns the class used by all later Parts; `IsAtQualifiedZone()` uses it.
- **What it shows and what it does not:** it measures whether price *reacted* at zones of each class, not whether a trade made money. Profitability is measured in Part 10.

---

## 2.7 Multi-timeframe context and alignment (D28)

`GetContext(direction)` returns `SHB_MapContext` for a prospective trade (`+1` buy, `-1` sell). Alignment is evaluated for a **BUY** below; a **SELL** is the exact mirror. Rules are checked in order from the top:

| # | M30 situation | Alignment | Reversal class |
|---|---|---|---|
| 1 | M30 UPTREND | `SUPPORTS` | `WITH_TREND` (pullback end) |
| 2 | M30 RANGE, price within 0.25 x median M30 leg of the lower range edge | `SUPPORTS` | `RANGE_FADE` |
| 2b | M30 RANGE elsewhere | `NEUTRAL` | `RANGE_FADE` |
| 3 | M30 DOWNTREND **and** `isExhausted` **and** price in/near a M30 or M15 support zone of class NORMAL or better | `SUPPORTS` | `COUNTER_TREND` |
| 4 | M30 DOWNTREND **and** `isStrong` **and** price **not** in a M30 zone of class STRONG or better | `AGAINST_STRONG` | `COUNTER_TREND` |
| 5 | M30 DOWNTREND otherwise | `AGAINST` | `COUNTER_TREND` |
| 6 | M30 TRANSITION: last M30 event is `CHOCH_UP` / `CHOCH_DOWN` / none | `SUPPORTS` / `AGAINST` / `NEUTRAL` | `TRANSITION` |
| 7 | M30 UNDEFINED | `NEUTRAL` | `UNKNOWN` |

**M15 adjustment:** if M15 supports the direction (UPTREND, or a recent `CHOCH_UP` for a buy), move the alignment **one step up**; if M15 is strongly against, move it **one step down**. Step order: `AGAINST_STRONG < AGAINST < NEUTRAL < SUPPORTS`. M15 can never lift `AGAINST_STRONG` above `AGAINST`.

Also returned: phase and strength of each timeframe, `inZoneId` (-1 if none), the nearest support and resistance zones with score and distance (in price and in units of the median M15 leg), `atQualifiedZone`.

---

## 2.8 Data structures (exact)

```cpp
enum ENUM_HB_LAYER          { HB_LAYER_MAIN = 0, HB_LAYER_MINOR = 1 };
enum ENUM_HB_SWING_TYPE     { HB_SWING_HIGH = 1, HB_SWING_LOW = -1 };
enum ENUM_HB_SWING_STATUS   { HB_SWING_CONFIRMED = 0, HB_SWING_SUPERSEDED = 1 };
enum ENUM_HB_PHASE          { HB_PHASE_UNDEFINED = 0, HB_PHASE_UPTREND, HB_PHASE_DOWNTREND,
                              HB_PHASE_RANGE, HB_PHASE_TRANSITION };
enum ENUM_HB_EVENT_TYPE     { HB_EVT_BOS_UP, HB_EVT_BOS_DOWN, HB_EVT_CHOCH_UP, HB_EVT_CHOCH_DOWN,
                              HB_EVT_RANGE_BREAK_UP, HB_EVT_RANGE_BREAK_DOWN };
enum ENUM_HB_ZONE_STATE     { HB_ZONE_FRESH = 0, HB_ZONE_TESTED, HB_ZONE_WEAKENED,
                              HB_ZONE_BROKEN, HB_ZONE_FLIPPED, HB_ZONE_ARCHIVED };
enum ENUM_HB_ZONE_ROLE      { HB_ROLE_RESISTANCE = -1, HB_ROLE_BOTH = 0, HB_ROLE_SUPPORT = 1 };
enum ENUM_HB_ZONE_CLASS     { HB_ZCLASS_WEAK = 0, HB_ZCLASS_NORMAL, HB_ZCLASS_STRONG, HB_ZCLASS_MAJOR };
enum ENUM_HB_ALIGNMENT      { HB_ALIGN_AGAINST_STRONG = 0, HB_ALIGN_AGAINST, HB_ALIGN_NEUTRAL, HB_ALIGN_SUPPORTS };
enum ENUM_HB_REVERSAL_CLASS { HB_RCLASS_WITH_TREND = 0, HB_RCLASS_COUNTER_TREND,
                              HB_RCLASS_RANGE_FADE, HB_RCLASS_TRANSITION, HB_RCLASS_UNKNOWN };

#define HB_SRC_SWING_CLUSTER   1
#define HB_SRC_IMPULSE_ORIGIN  2
#define HB_SRC_PREV_DAY        4
#define HB_SRC_PREV_WEEK       8
#define HB_SRC_SESSION         16
#define HB_SRC_RANGE_EDGE      32
#define HB_SRC_ROUND           64
#define HB_SRC_GAP             128

struct SHB_Swing
{
   int      id;
   ENUM_TIMEFRAMES tf;
   ENUM_HB_LAYER   layer;
   ENUM_HB_SWING_TYPE   type;
   ENUM_HB_SWING_STATUS status;
   datetime time;             // time of the pivot bar
   datetime confirmedTime;    // when R bars after it had closed
   double   price;            // high for HIGH, low for LOW
   double   bodyEdge;         // max(open,close) for HIGH, min(open,close) for LOW
   double   amplitudeFromPrev;
   int      barsFromPrev;
   bool     swept;
   bool     sweptByClose;
   datetime sweptTime;
};

struct SHB_Leg
{
   int      startSwingId, endSwingId;
   int      direction;        // +1 up, -1 down
   double   amplitude;
   int      bars;
   double   speed;            // amplitude / bars
   double   efficiency;       // 0..1
   bool     isImpulse;
};

struct SHB_StructEvent
{
   datetime time;
   ENUM_TIMEFRAMES tf;
   ENUM_HB_LAYER   layer;
   ENUM_HB_EVENT_TYPE type;
   double   level;            // the broken level
   double   closePrice;
   ENUM_HB_PHASE phaseAfter;
};

struct SHB_PhaseInfo
{
   ENUM_HB_PHASE phase;
   double   strength;         // 0..1
   double   exhaustion;       // 0..1
   bool     isStrong, isExhausted;
   int      seqCount;
   int      protectedSwingId;
   datetime lastBosTime, lastChochTime;
   double   lastBosPrice, lastChochPrice;
   int      phaseAgeBars;
};

struct SHB_ZoneTouch
{
   datetime time;
   int      barsInside;
   double   penetrationDepth;
   bool     swept, broke, pending;
   double   reactionAmp;      // price distance
   double   reactionScore;    // 0..1
};

struct SHB_Zone
{
   int      id;
   ENUM_TIMEFRAMES tfOrigin;
   int      tfMask;           // bit per timeframe (M5, M15, M30)
   int      sourceMask;       // HB_SRC_* bits
   ENUM_HB_ZONE_ROLE  role;
   double   lower, upper;
   ENUM_HB_ZONE_STATE state;
   datetime createdTime, lastTouchTime;
   SHB_ZoneTouch touches[8]; // last 8 touches
   int      touchCount;       // total ever
   double   reactionMean;
   double   penetrationMedian;
   double   penetrationHigh;  // high percentile
   int      confluence;
   double   score;            // 0..100
   ENUM_HB_ZONE_CLASS scoreClass;
   bool     flipped;
};

struct SHB_LocationStat
{
   ENUM_HB_ZONE_CLASS cls;
   int    n;                 // finalized touches recorded
   double holdRate, strongRate, breakRate;
   bool   downgraded;        // zones of this class are currently treated one class lower
};

struct SHB_MapContext
{
   ENUM_HB_PHASE phase[3];    // index 0 = M30, 1 = M15, 2 = M5
   double   strength[3];
   bool     exhausted[3];
   ENUM_HB_ALIGNMENT      alignment;       // for the requested direction
   ENUM_HB_REVERSAL_CLASS reversalClass;
   int      inZoneId;         // -1 if none
   bool     atQualifiedZone;
   int      nearestSupportId, nearestResistanceId;
   double   nearestSupportScore, nearestResistanceScore;  // 2.7: returned "with score"
   double   distToSupport, distToResistance;      // price distance
   double   distToSupportLegs, distToResistanceLegs; // in median M15 legs
};
```

---

## 2.9 `CHB_StructureEngine` public interface (exact)

```cpp
class CHB_StructureEngine
{
public:
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *profile,
             CHB_ParamLibrary *lib, CHB_Calibrator *cal, CHB_Logger *log);
   bool WarmUp();                                          // bar-by-bar replay, closed bars only
   void OnNewBar(const ENUM_TIMEFRAMES tf);                // call in order M30, M15, M5

   bool GetPhase(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer, SHB_PhaseInfo &out);
   int  GetSwings(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer, SHB_Swing &out[],
                  const int maxCount, const bool includeSuperseded = false);
   bool GetLastSwing(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer,
                     const ENUM_HB_SWING_TYPE type, const int nth, SHB_Swing &out);
   int  GetLegs(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer, SHB_Leg &out[], const int maxCount);
   bool GetLastEvent(const ENUM_TIMEFRAMES tf, const ENUM_HB_LAYER layer,
                     const ENUM_HB_EVENT_TYPE type, SHB_StructEvent &out);

   int  GetZones(const double fromPrice, const double toPrice, const double minScore, SHB_Zone &out[]);
   bool GetZoneById(const int id, SHB_Zone &out);
   bool GetZoneAtPrice(const double price, const double tolerance, SHB_Zone &out);
   bool GetNearestZone(const double price, const int roleWanted, const double minScore, SHB_Zone &out);
   bool GetNextObstacle(const double entry, const int direction, const double minScore, SHB_Zone &out);
   bool IsAtQualifiedZone(const double price);                  // uses the effective class
   bool GetLocationStats(const ENUM_HB_ZONE_CLASS cls, SHB_LocationStat &out);
   ENUM_HB_ZONE_CLASS GetEffectiveClass(const SHB_Zone &z, bool &downgraded);

   SHB_MapContext GetContext(const int direction);        // +1 buy, -1 sell

   bool SaveState(const int fileHandle);
   bool LoadState(const int fileHandle, bool &foundFile); // foundFile = a state file really existed
};
```

Sub-modules (each its own file, owned by the engine): `CHB_SwingDetector`, `CHB_PhaseAnalyzer`, `CHB_ZoneBuilder`, `CHB_ZoneMemory`.

**Order inside `OnNewBar(tf)`:** swings and legs, then sweep flags, then phase and events, then zone sources (only when a new swing was confirmed or a key level changed), then touch update and zone states, then scores, then log.

---

## 2.10 Calibrator and ParamLibrary additions

### 2.10.1 New Calibrator statistics (per timeframe, from the calibration window)
- Raw-leg amplitude distribution (percentiles), median leg amplitude, median leg duration (bars), median leg speed
- Pivot-candle wick-length distribution (gives `ZoneThicknessRef`)
- Median spread (for floors and buffers)
- Median daily range (from closed M30 bars) for the round-number step
- Opening-gap distribution (for the GAP source, only for INDEX/STOCK/ENERGY)
- Zone penetration distribution, filled progressively from real touches. Until enough touches exist, fall back to the 75th percentile of pivot-candle wick overshoot

The same clamp (0.5x to 2.0x of library) and smoothing (15% per step) rules from Part 1 apply.

### 2.10.2 New ParamLibrary entries (baseline; refined by the developer per class and timeframe in testing)

| Parameter | M5 | M15 | M30 |
|---|---|---|---|
| Pivot left / right bars (MAIN) | 4 / 3 | 3 / 3 | 3 / 3 |
| Pivot left / right bars (MINOR) | 2 / 2 | n/a | n/a |
| Swing amplitude percentile (MAIN / MINOR) | 40 / 20 | 40 | 40 |
| SwingSpreadFloorMult | 5 | 5 | 5 |
| BreakMinSpreadMult / BreakLegFrac | 3 / 0.05 | 3 / 0.05 | 3 / 0.05 |
| BreakConfirmBars | 2 | 2 | 2 |
| Strong-trend threshold | 0.70 | 0.70 | 0.70 |
| Exhaustion threshold | 0.60 | 0.60 | 0.60 |
| RangeMinSwings | 4 | 4 | 4 |
| ZoneThicknessPct | 60 | 60 | 60 |
| ClusterTolFactor | 1.0 | 1.0 | 1.0 |
| ZoneMaxWidthLegFrac | 0.30 | 0.30 | 0.30 |
| MinSeparationBars | 5 | 4 | 3 |
| ReactionWindowBars | 12 | 10 | 8 |
| ReactionMinForTested / StrongReaction | 0.25 / 0.60 | 0.25 / 0.60 | 0.25 / 0.60 |
| RecencyHalfLifeBars | 600 | 400 | 400 |
| FlipWindowBars | 60 | 50 | 40 |
| MaxZones | 20 | 30 | 30 |
| Warm-up bars | 4000 | 2500 | 1500 |
| Impulse-origin amplitude / speed percentile | n/a | 90 / 75 | 90 / 75 |
| TF weight in score | 0.4 | 0.7 | 1.0 |
| Sweep look-back (swings) | 20 | 20 | 20 |

Global (not per timeframe): score weights (0.35, 0.15, 0.15, 0.20, 0.15), trend-strength weights (0.4, 0.3, 0.3), exhaustion weights (0.30, 0.25, 0.25, 0.20), score class cut-offs (35 / 60 / 80), `ZoneRelevanceLegs` 6, `ArchiveFloorScore` 10, `RoundStepDivisor` 4, archive list size 200.

**Source priors for a FRESH zone's Reaction component:** `IMPULSE_ORIGIN 0.50`, `PREV_WEEK 0.60`, `PREV_DAY 0.50`, `SWING_CLUSTER 0.40`, `RANGE_EDGE 0.40`, `SESSION 0.35`, `GAP 0.35`, `ROUND 0.30`.

**Class rules:** `GAP` zones are enabled only for INDEX, STOCK and ENERGY. All other values are the same for every class in this baseline; the developer may add class modifiers after testing.

**Location Scorecard values (global, J):** `ScorecardMinN` 30, `ScorecardMinHold` 0.45.

---

## 2.11 Warm-up, performance and persistence

- **Warm-up (D30):** at `OnInit`, after the Calibrator, `WarmUp()` replays the last N closed bars of each timeframe (N from the library) through the **same `OnNewBar` logic**, in time order, M30 then M15 then M5 interleaved by time. The result must be identical to what live bar-by-bar operation would have produced. No future data is ever visible to the replay.
- **Performance:** per new bar the work is incremental. Zone clustering runs only when a new swing is confirmed or a key level changes. Lists are pre-allocated and capped. Warm-up should finish within about 10 seconds on a normal terminal (developer-measured and logged).
- **Persistence:** `StateStore` saves zones (with touch histories and scores) and structure events. Swings, legs and phases are rebuilt by warm-up. After a restore, warm-up zones that overlap a restored zone by 80% or more are merged into it, keeping the restored memory. Zones older than the warm-up window survive only through persistence.
- **Strategy Tester:** state loading is disabled; warm-up runs from the tester's available history before the start date.

---

## 2.12 Verification output (no chart drawings, D31)

**Experts log (INFO level):** each confirmed swing (DEBUG), each phase change, each BOS/CHoCH/range-break event, each zone created, merged, state-changed or archived, with time, timeframe and prices.

**CSV files in `MQL5/Files/HuBot/`:**
- `zones_<symbol>.csv`: rewritten on every M30 bar close with all active zones: id, tfMask, sourceMask, role, lower, upper, state, score, class, touchCount, lastTouchTime, reactionMean, penetrationMedian.
- `structure_events_<symbol>.csv`: appended: time, tf, layer, event, level, close, phaseAfter.

These files, plus the Experts log, let you compare HuBot's map with your own reading of the chart. Part 9 (dashboard) will later show the same data on screen.

---

## 2.13 Part 2 deliverables and acceptance tests

**Deliverables (build order):**
1. `Config.mqh` additions: all enums, defines and structs from section 2.8
2. `Calibrator.mqh` additions (section 2.10.1)
3. `ParamLibrary.mqh` additions (section 2.10.2)
4. `Structure/SwingDetector.mqh` (raw pivots, significance, supersede, layers, sweep flags, legs)
5. `Structure/PhaseAnalyzer.mqh` (phase, strength, exhaustion, events)
6. `Structure/ZoneBuilder.mqh` (sources, geometry, clustering, merging, round numbers)
7. `Structure/ZoneMemory.mqh` (touches, reactions, states, score, statistics)
8. `StructureEngine.mqh` (facade, `GetContext`, warm-up, persistence hooks)
9. Controller integration (decision-cycle step 2), logs and the two CSV files

**Acceptance tests (all must pass):**
1. Compiles with 0 errors and 0 warnings; only the two inputs of section L; no chart objects.
2. **No repainting:** a swing is never confirmed earlier than `R` bars after its bar; running the engine bar by bar and running warm-up on the same period give identical swing, phase and zone lists.
3. **No look-ahead:** map snapshots at time `t` are identical whether the run stops at `t` or continues far beyond it.
4. Accepted swings alternate high/low; superseded swings are flagged and retained.
5. No accepted swing is smaller than `SwingMinAmplitude`; the log prints the threshold per timeframe.
6. Phase classification on at least 10 historical windows chosen by you (uptrend, downtrend, range, exhaustion, transition) matches your reading in nearly all cases; each mismatch is reviewed and either fixed or documented.
7. BOS/CHoCH fire only on a **close** beyond the level plus `BreakBuffer`; a wick-only poke produces a sweep flag and no event.
8. A CHoCH sets the phase to TRANSITION on the same bar.
9. Zones are wick-tip to body-edge bands; no zone exceeds the maximum width; overlapping zones merge; the active-zone cap is respected.
10. Several consecutive bars inside a zone count as one touch; the separation rule works.
11. Lifecycle: FRESH to TESTED on a real reaction; a confirmed close-through gives BROKEN; a held retest gives FLIPPED; a one-bar poke that closes back is a sweep, not a break.
12. Score ordering holds (three strong reactions above one touch; recent above old; steady above fading; multi-timeframe confluence above single).
13. Round-number step is sensible per symbol (for example about 0.001 on EURUSD and about 5 on XAUUSD) and does not flip-flop.
14. Previous day/week/session levels come from M30 data only; no other timeframe is read.
15. `GetContext` returns the alignments in the table of section 2.7 on constructed cases (buy and sell, all rows, with the M15 adjustment).
16. Different instruments (EURUSD, XAUUSD, an index) produce different calibrated thresholds in the log.
17. Restart test: zone memory survives removing and re-attaching the EA, with no duplicate zones.
18. Warm-up time and per-bar update time are measured and logged.
19. `zones_<symbol>.csv` and `structure_events_<symbol>.csv` are written and readable.
20. Strategy Tester (real ticks) runs multi-month without errors.
21. **Location Scorecard:** touches are recorded once, with the class at touch time; hold, strong and break rates are correct on a constructed history; a class with `N >= 30` and a hold rate below 0.45 is downgraded one class and logged as a warning; no class is ever upgraded automatically; the table survives a restart.
22. The scorecard table is logged at each daily calibration and at the end of a Strategy Tester run.

---

## 2.14 Open items for Part 2

- OPEN-7: All Part 2 numbers (percentiles, weights, thresholds) are **baselines**. They will be refined with your screenshots: charts where you mark the swings that matter, the zones you would draw, and the phase you see. **v0.19: fine as-is - baselines stand until marked screenshots arrive.**
- OPEN-3 (carried): session mapping details for the `SESSION` source. **v0.19: fine - SESSION zones build, merge and score at runtime; boundaries follow the terminal's session data.**
- OPEN-8: Whether `GAP` zones are worth keeping for INDEX/STOCK/ENERGY; decide after testing. **v0.19: still OPEN - needs those instrument classes to be testable.**
- OPEN-34 (new, v0.19): the round-number creation gate (2.5.4: relevance range around price) can propose more M30 levels than `MaxZones` allows (about 41 for gold at step 10 versus a cap of 30). The cap is respected and the lowest-scored tail rotates; decide after live testing whether to keep only major levels or tighten the creation gate.

---

# PART 3: Candle Language (Metrics, Single-Candle Reading, Sequence "Stories", Evidence)

**Status:** BUILT in v0.20 - compiled in MT5 (0 errors / 0 warnings) and runtime-verified (CANDLE warm-up done, STORY / STORY RESOLVED Experts log, candles_<symbol>.csv) | **Builds:** `CHB_CandleReader` and its sub-modules | **Depends on:** Part 1 (`DataManager`, `ParamLibrary`, `Calibrator`, `Logger`) and Part 2 (`StructureEngine`)

**Builder rule for this Part:** build only candle reading. Do **not** build the reversal state machine (Part 4), indicator scoring (Part 5), the forecast (Part 6) or any order logic. Part 3 describes what candles are saying; it never creates a trade signal. Only the two inputs of section L exist (no other input), and no chart drawings.

**Core idea (from the product vision):** a candle means nothing alone. It matters **at a location** and **in a sequence**. So Part 3 works in two layers:
1. **Reading layer (context-free):** measures candles and detects candle "stories" using only candle data (plus the swing/zone prices from Part 2 as reference levels).
2. **Evidence layer (context-weighted):** multiplies the raw story strength by a **location weight** built from Part 2 (zone quality, prior move, exhaustion, level swept). The same pin bar is strong at a proven M30 zone after an extended move and nearly worthless in the middle of a range.

---

## 3.0 Part 3 decisions (locked)

| # | Topic | Decision |
|---|---|---|
| D32 | Measurement | Every candle is measured **relative to the symbol's own history** (percentile rank) and to its recent neighbors. No fixed pips and no ATR multiples |
| D33 | Closed bars | Only closed candles (shift 1 and older) are read, on M30, M15 and M5 |
| D34 | Soft evidence | Every story has a **strength 0..1**, not a yes/no. A story is evidence, never a signal. Part 4 decides |
| D35 | Eleven story types | Rejection, sweep, fading momentum, absorption, engulfing, star, inside-bar fakeout, three-bar reversal, tweezer, climax, displacement (section 3.3) |
| D36 | Reversal of what | Reversal stories require a **prior move** in the opposite direction (section 3.3.1). No story inside chop |
| D37 | Follow-through | Each story carries a trigger price and an invalidation price and is later marked CONFIRMED, FAILED or EXPIRED, without look-ahead |
| D38 | Location weight | Location weight is built from Part 2 only (zone, prior move, exhaustion, level swept). **Alignment (M30 last word) is not applied here**; Part 4 applies it, so nothing is counted twice |
| D39 | Volume | Tick volume appears only as a descriptive metric (`volRel`). It is **not** used in any story strength; volume scoring belongs to Part 5 (no double counting) |
| D40 | Verification | Without chart drawings, Part 3 is verified through the Experts log and `candles_<symbol>.csv` (section 3.11) |

---

## 3.1 Timeframe use and order of work

- Candle reading runs on **M30, M15 and M5**, each on its own bar close, **after** `StructureEngine.OnNewBar(tf)` for that timeframe (decision-cycle step 3 in Part 1). Order: M30, then M15, then M5.
- Intended use (decided in Part 4, listed here for orientation): M30 stories describe the big picture (climax or rejection at a major zone), M15 stories describe the setup, M5 stories describe the trigger and follow-through.
- **Consecutive-bar rule:** multi-candle stories need consecutive bars. If the time gap between two consecutive candles inside a pattern exceeds `MaxBarGapPeriods` (baseline 3 timeframe periods; a weekend, holiday or session break), the pattern is not valid.

---

## 3.2 Candle metrics (the reading layer, step 1)

Computed once per closed candle per timeframe and kept in a ring buffer of the last `CandleBufferBars` (baseline 300).

| Metric | Definition |
|---|---|
| `range` | `high - low` (if 0, use the symbol's tick size to avoid division by zero) |
| `body` | `abs(close - open)` |
| `bodyRatio` | `body / range` |
| `upperWick`, `lowerWick` | `high - max(open,close)`, `min(open,close) - low` |
| `upperWickRatio`, `lowerWickRatio` | wick `/ range` (so `bodyRatio + upperWickRatio + lowerWickRatio = 1`) |
| `closePos` | `(close - low) / range` (0 = closed at the low, 1 = at the high) |
| `direction` | +1 bull (`close > open`), -1 bear, 0 if `bodyRatio < DojiBodyRatio` (baseline 0.10) |
| `rangeRank` | Percentile rank (0..1) of `range` in the symbol's own distribution for that timeframe (Calibrator) |
| `bodyRank` | Same for `body` |
| `wickRank` (dominant wick) | Percentile rank of the longer wick's absolute length in the symbol's wick-length distribution |
| `rangeRel` | `range / median(range of the previous 20 closed candles)` (local volatility) |
| `bodyRel` | `body / median(body of the previous 20 closed candles)` |
| `gapRel` | `(open - previousClose) / median range` (matters for INDEX, STOCK, ENERGY) |
| `overlapPrev` | Fraction of this candle's range that overlaps the previous candle's range |
| `closeBeyondPrevHigh/Low` | Booleans |
| `volRel` | Tick volume / median tick volume of the previous 20 candles (**descriptive only**, D39) |
| `spreadRel` | Bar spread / median spread |
| `isClimax` | `rangeRank >= ClimaxRank` (baseline 0.97, same library value as Part 1) |
| `isSpike` | `rangeRank >= SpikeRank` (baseline 0.995, same library value as Part 1). Part 3 only flags it; Part 4/5 decide what to do |

---

## 3.3 Single-candle reading (step 2)

Each candle gets a set of soft traits (strength 0..1 each). A candle can carry several traits.

Helper: `norm(x, a, b) = clamp01((x - a) / (b - a))`.

| Trait | Conditions (bullish version; bearish is the mirror) | Strength |
|---|---|---|
| `REJECT_UP` (rejection of lower prices, long lower wick, supports a **buy**) | `lowerWickRatio >= 0.55` and `closePos >= 0.60` and `bodyRatio <= 0.35` and `wickRank >= 0.50` | `0.40 norm(lowerWickRatio,0.55,0.85) + 0.25 norm(closePos,0.60,0.95) + 0.20 norm(wickRank,0.50,0.95) + 0.15 norm(rangeRel,0.8,1.5)` |
| `REJECT_DOWN` (long upper wick, supports a **sell**) | mirror: `upperWickRatio >= 0.55`, `closePos <= 0.40`, `bodyRatio <= 0.35`, `wickRank >= 0.50` | mirror formula |
| `INDECISION` | `bodyRatio <= 0.30` and both wick ratios `>= 0.25` (or doji) | `1 - norm(bodyRatio, 0.05, 0.30)` |
| `MOMENTUM_UP` | `bodyRatio >= 0.65` and `closePos >= 0.80` and `rangeRel >= 1.0` | `0.40 norm(bodyRatio,0.65,0.90) + 0.30 norm(closePos,0.80,1.0) + 0.30 norm(rangeRel,1.0,2.0)` |
| `MOMENTUM_DOWN` | mirror | mirror |
| `CLIMAX` flag | `isClimax` | carried as a flag, with `isSpike` |

Single-candle traits feed the story detectors below. Only `REJECT_*` is also promoted directly to a story (type `REJECTION`).

---

## 3.4 Candle stories (step 3, sequence reading)

### 3.4.1 Common rules
- A **story** has a `direction`: **+1 = bullish evidence (supports a buy reversal), -1 = bearish evidence (supports a sell reversal)**. All formulas below are written for the bullish version; the bearish version is the exact mirror.
- A story is created on the bar where it **completes** (closed bar). It stores a `triggerPrice` (the price a later close must beat to confirm: for bullish, the highest high of the pattern) and an `invalidationPrice` (for bullish, the lowest low of the pattern). Part 4 and Part 6 use these for confirmation, stop placement and invalidation.
- A story is created only if `strength >= MinStoryStrength` (baseline 0.35).
- **Prior move requirement (D36):** for REJECTION, ENGULFING, STAR, THREE_BAR, TWEEZER, INSIDE_FAKEOUT and CLIMAX, measure the move over the `PriorMoveBars` closed bars **before the pattern's first candle**: `priorMoveLegs = abs(close_end - close_start) / medianLeg(tf)` with its direction. The story is valid only if the prior move is **opposite** to the story direction and `priorMoveLegs >= PriorMoveMinLegs` (baseline 0.5). It is stored in the story.
- Reference levels (swings, zone edges, previous day/week levels) come from Part 2.

### 3.4.2 Story definitions (bullish version)

| Type | Conditions | Strength |
|---|---|---|
| **REJECTION** | A `REJECT_UP` candle with the prior-move rule | its `REJECT_UP` strength |
| **SWEEP** (failed breakout / stop hunt below a level) | Take a level `L` below the candle: a recent swing low (same timeframe, last 20; next higher timeframe, last 10), the lower edge of a support/both zone of class NORMAL or better, or a previous day/week low. A bar has `low < L - MinSweepPenetration` (baseline 2 x median spread) and either closes back above `L` on the same bar, or within `SweepReturnBars` (2) later bars closes above `L` without any bar closing below `L - BreakBuffer`. Penetration must not exceed `MaxSweepPenetrationLegs` (1.0) x median leg (larger means a real break, handled by Part 2). Story completes on the return bar | `0.35 norm(lowerWickRatio of the sweep bar,0.30,0.70) + 0.30 norm(backDepth,0,1) + 0.20 returnFactor + 0.15 norm(penetration, MinSweepPenetration, 1.5 x ZoneThicknessRef)` where `backDepth = (close - L) / penetration` and `returnFactor` = 1.0 same bar, 0.6 one bar later, 0.4 two bars later. The level (price, kind, id) is stored in the story |
| **FADING** (momentum fading into an extreme) | Over the last `FadingLookbackBars` (5) bars the net move is down by at least `PriorMoveMinLegs` x median leg. Using least-squares slopes per bar: `sBody` = slope of signed `bodyRel` (a candle against the approach counts negative), `sWick` = slope of the lower-wick ratio, `sProg` = slope of `progressRel` (close-to-close change in the approach direction / median range) | `0.40 norm(-sBody,0.03,0.20) + 0.30 norm(sWick,0.02,0.10) + 0.30 norm(-sProg,0.03,0.20)` |
| **ABSORPTION** (repeated pushes without progress) | Over the last `AbsorptionLookback` (8) bars take the lowest low `L*`. Band = `[L*, L* + ZoneThicknessRef]`. `tests` = bars whose low is inside the band; `wickTests` = those tests with `lowerWickRatio >= 0.30`; `progress` = how far the lowest close fell after the first test, as a fraction of the median leg. Need `tests >= 3`, `wickTests >= 2`, `progress <= 0.15`, and the latest close back above the band | `0.40 norm(tests,3,6) + 0.35 norm(wickTests,2,4) + 0.25 (1 - norm(progress,0,0.15))` |
| **ENGULFING** | Previous candle bearish with `bodyRatio >= 0.30`; latest candle bullish with `bodyRatio >= 0.55`; latest body engulfs previous body (`open <= prevClose` and `close >= prevOpen`); `body / prevBody >= 1.2` | `0.35 norm(bodyRatio,0.55,0.85) + 0.30 norm(body/prevBody,1.2,2.5) + 0.20 norm(closePos,0.70,0.95) + 0.15 norm(rangeRel,0.9,1.6)` |
| **STAR** (morning star) | C2 bearish with `bodyRatio >= 0.55`; C1 small (`bodyRatio <= 0.30`) with `low <= C2.low` or its body below C2's close; C0 bullish with `bodyRatio >= 0.50` and `close >= midpoint of C2's body` | `0.30 norm(C2.bodyRatio,0.55,0.85) + 0.20 (1 - norm(C1.bodyRatio,0.05,0.30)) + 0.30 norm((C0.close - mid2)/(C2.open - mid2),0,1) + 0.20 norm(C0.closePos,0.65,0.95)` |
| **INSIDE_FAKEOUT** | A mother candle `m`, one or more inside candles (`high <= m.high` and `low >= m.low`), then a bar with `low < m.low` that **closes back inside** `m`'s range | `0.40 norm(lowerWickRatio,0.40,0.80) + 0.30 norm(closePos,0.50,0.90) + 0.30 norm(penetration, 0.2 x ZoneThicknessRef, 1.2 x ZoneThicknessRef)` |
| **THREE_BAR** | C2 bearish; C1 has the lowest low of the three; C0 bullish and closes above `C1.high` | `0.40 (1.0 if C0.close > C2.high else 0.5) + 0.30 norm(C0.bodyRatio,0.40,0.80) + 0.30 norm(C0.closePos,0.65,0.95)` |
| **TWEEZER** (bottom) | Previous candle bearish, latest bullish, lows within `tol = max(0.25 x ZoneThicknessRef, 1.5 x median spread)` | `0.50 (1 - abs(low1 - low0)/tol) + 0.25 norm(C0.bodyRatio,0.40,0.80) + 0.25 norm(C0.closePos,0.60,0.95)` |
| **CLIMAX** (blow-off reversal; bullish = capitulation low) | Within the last 2 bars of a down leg (Part 2 leg, efficiency >= 0.60) a candle with `isClimax` that shows rejection: `lowerWickRatio >= 0.40` or `closePos >= 0.50`. A climax candle that closes at its extreme is momentum, not reversal | `0.35 norm(rangeRel,1.8,4.0) + 0.35 norm(lowerWickRatio,0.30,0.70) + 0.30 norm(closePos,0.30,0.80)`; `isSpike` is carried as a flag |
| **DISPLACEMENT** (strong move away: "the other side lost control") | Within the last `DisplaceBars` (2) bars: net up move from the first open to the last close `>= DisplacementLegFrac x median leg` (baseline 0.5), **and** the last close is above the highest high of the preceding 3 bars | `0.40 norm(netMove/medianLeg,0.5,1.5) + 0.30 norm(rangeRel,1.0,2.0) + 0.30 norm(bodyRatio,0.65,0.90)` |

### 3.4.3 Story families (to avoid double counting)
| Family | Types |
|---|---|
| `PIN` | REJECTION, TWEEZER |
| `BARPATTERN` | ENGULFING, STAR, INSIDE_FAKEOUT, THREE_BAR |
| `LIQUIDITY` | SWEEP, ABSORPTION |
| `MOMENTUM` | FADING, CLIMAX, DISPLACEMENT |

### 3.4.4 Follow-through tracking (D37)
Every story starts as `PENDING` and is resolved within `FollowWindowBars` closed bars after completion, using only bars that have closed:
- `CONFIRMED`: a bar closes beyond the `triggerPrice` (bullish: above it) by at least `BreakBuffer(tf)` (Part 2), **or** a DISPLACEMENT story in the same direction forms. Store `followStrength` (the displacement strength or the move away in median legs, capped at 1).
- `FAILED`: a bar closes beyond the `invalidationPrice` against the direction (bullish: below it) by at least `BreakBuffer(tf)`. This is the candle-level "idea is dead" signal.
- `EXPIRED`: neither happened in the window.
A resolved story never changes status again.

---

## 3.5 Evidence layer (context weighting, D38)

`GetEvidence(tf, direction)` gathers all stories on `tf` with this `direction` that completed within the last `EvidenceLookbackBars`, excluding `FAILED` ones.

### 3.5.1 Raw strength
1. Each story contributes `s = strength x typeWeight x ageFactor`, where `ageFactor = 1 - 0.5 x (barsAgo / EvidenceLookbackBars)`.
2. Within a **family**, take the maximum contribution (overlapping patterns on the same candles are not added).
3. Across families, combine with noisy-OR: `rawStrength = 1 - product(1 - familyMax)`.

Baseline `typeWeight`: REJECTION 0.80, SWEEP 1.00, FADING 0.60, ABSORPTION 0.70, ENGULFING 0.80, STAR 0.90, INSIDE_FAKEOUT 0.80, THREE_BAR 0.70, TWEEZER 0.60, CLIMAX 0.90, DISPLACEMENT 0.90.

### 3.5.2 Location weight (0..1), from Part 2 only
`locationWeight = clamp01( 0.55 zoneTerm + 0.20 priorMoveTerm + 0.15 exhaustionTerm + 0.10 sweepLevelTerm )`

| Term | Definition |
|---|---|
| `zoneTerm` | The strongest-scoring zone, with a role compatible with the direction (support or both for bullish; resistance or both for bearish), that contains or lies within `LocProximity` (baseline 1.0 x `ZoneThicknessRef(tf)`) of the story's extreme (the low for bullish, the high for bearish). Value = `zone.score / 100`; 0 if none |
| `priorMoveTerm` | `clamp01(priorMoveLegs / 1.5)` for the strongest story's prior move (there was something to reverse) |
| `exhaustionTerm` | `max( exhaustion of this timeframe's phase if its trend is the prior move direction , 0.7 x M30 exhaustion if the M30 trend is the prior move direction )`; else 0 |
| `sweepLevelTerm` | 1.0 if the strongest story swept or tested a previous day/week high-low or a swing with `amplitudeFromPrev >= median leg`; 0.5 for a smaller swing or a zone edge; 0 if no level |

### 3.5.3 Contextual strength
`contextualStrength = rawStrength x ( LocFloor + (1 - LocFloor) x locationWeight )`, `LocFloor` baseline 0.15.

**Worked example (acceptance target):** the same bullish pin bar (raw strength 0.80)
- at a MAJOR M30 support zone (score 85) after a 1.5-leg decline with M30 exhaustion 0.7: `locationWeight` about 0.55x0.85 + 0.20x1.0 + 0.15x0.49 + 0.10x0.5 = 0.79, so `contextualStrength` about 0.80 x (0.15 + 0.85x0.79) = 0.66.
- in mid-range with no zone, a 0.3-leg prior move, no exhaustion: `locationWeight` about 0.04, so `contextualStrength` about 0.80 x (0.15 + 0.85x0.04) = 0.15.

### 3.5.4 What is returned
`SHB_Evidence`: raw strength, location weight, contextual strength, the individual terms (for logs), the story count, the strongest story id and type, families present, whether any story is `CONFIRMED`, the zone id used, and a **human-readable `reasons` string** (for example: "M15 bullish rejection at zone #12 (score 74) after a 1.4-leg decline; M30 exhausted").

Both directions can have evidence at the same time. Part 3 never assumes a winner.

---

## 3.6 Data structures (exact)

```cpp
#define HB_CT_DOJI        1
#define HB_CT_REJECT_UP   2
#define HB_CT_REJECT_DOWN 4
#define HB_CT_INDECISION  8
#define HB_CT_MOMENTUM_UP 16
#define HB_CT_MOMENTUM_DN 32
#define HB_CT_CLIMAX      64
#define HB_CT_SPIKE       128

enum ENUM_HB_STORY_TYPE   { HB_ST_REJECTION = 0, HB_ST_SWEEP, HB_ST_FADING, HB_ST_ABSORPTION,
                            HB_ST_ENGULFING, HB_ST_STAR, HB_ST_INSIDE_FAKEOUT, HB_ST_THREE_BAR,
                            HB_ST_TWEEZER, HB_ST_CLIMAX, HB_ST_DISPLACEMENT };
enum ENUM_HB_STORY_FAMILY { HB_FAM_PIN = 0, HB_FAM_BARPATTERN, HB_FAM_LIQUIDITY, HB_FAM_MOMENTUM };
enum ENUM_HB_FOLLOW_STATUS{ HB_FOLLOW_PENDING = 0, HB_FOLLOW_CONFIRMED, HB_FOLLOW_FAILED, HB_FOLLOW_EXPIRED };
enum ENUM_HB_LEVEL_KIND   { HB_LVL_NONE = 0, HB_LVL_SWING, HB_LVL_ZONE_EDGE, HB_LVL_PREV_DAY, HB_LVL_PREV_WEEK };

struct SHB_Candle
{
   datetime time;  ENUM_TIMEFRAMES tf;
   double   open, high, low, close;
   long     tickVolume;  int spread;
   int      direction;                        // +1 / -1 / 0
   double   range, body, upperWick, lowerWick;
   double   bodyRatio, upperWickRatio, lowerWickRatio, closePos;
   double   rangeRank, bodyRank, wickRank;    // 0..1 percentile ranks (symbol's own history)
   double   rangeRel, bodyRel, gapRel, overlapPrev, volRel, spreadRel;
   bool     closeBeyondPrevHigh, closeBeyondPrevLow;
   bool     isClimax, isSpike;
};

struct SHB_CandleRead
{
   int      traits;                           // HB_CT_* bit mask
   double   rejectUp, rejectDown, indecision, momentumUp, momentumDown;   // strengths 0..1
};

struct SHB_Story
{
   int      id;
   ENUM_TIMEFRAMES tf;
   ENUM_HB_STORY_TYPE   type;
   ENUM_HB_STORY_FAMILY family;
   int      direction;                        // +1 bullish evidence, -1 bearish evidence
   datetime firstBarTime, completionTime;
   int      barsSpan;
   double   strength;                         // raw, 0..1
   double   triggerPrice, invalidationPrice;
   double   levelPrice;  ENUM_HB_LEVEL_KIND levelKind;  int levelRefId;
   double   priorMoveLegs;
   bool     isClimax, isSpike;
   ENUM_HB_FOLLOW_STATUS followStatus;
   datetime followTime;
   double   followStrength;
};

struct SHB_Evidence
{
   int      direction;
   ENUM_TIMEFRAMES tf;
   double   rawStrength, locationWeight, contextualStrength;
   double   zoneTerm, priorMoveTerm, exhaustionTerm, sweepLevelTerm;
   int      storyCount, strongestStoryId;
   ENUM_HB_STORY_TYPE strongestType;
   int      familyMask;                       // bit per ENUM_HB_STORY_FAMILY
   bool     followConfirmed;
   int      zoneId;                           // -1 if none
   string   reasons;
};
```

---

## 3.7 `CHB_CandleReader` public interface (exact)

```cpp
class CHB_CandleReader
{
public:
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *profile, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_StructureEngine *structure, CHB_Logger *log);
   bool WarmUp();                                          // replay the last CandleBufferBars bars, closed bars only
   void OnNewBar(const ENUM_TIMEFRAMES tf);                // after StructureEngine.OnNewBar(tf); order M30, M15, M5

   bool GetCandle(const ENUM_TIMEFRAMES tf, const int shift, SHB_Candle &out);      // shift 1 = last closed
   bool GetRead(const ENUM_TIMEFRAMES tf, const int shift, SHB_CandleRead &out);
   int  GetStories(const ENUM_TIMEFRAMES tf, const int lookbackBars, SHB_Story &out[], const int maxCount);
   bool GetStoryById(const int id, SHB_Story &out);
   SHB_Evidence GetEvidence(const ENUM_TIMEFRAMES tf, const int direction, const int lookbackBars = 0); // 0 = library default
   double PriorMove(const ENUM_TIMEFRAMES tf, const int bars, int &direction);      // signed move in median legs
};
```

Sub-modules (own files under `Candles/`): `CHB_CandleMetrics`, `CHB_SingleCandleReader`, `CHB_StoryDetectors` (the 11 detectors), `CHB_StoryTracker` (follow-through), `CHB_EvidenceAggregator` (families, noisy-OR, location weight).

**Order inside `OnNewBar(tf)`:** metrics, single-candle traits, story detectors, follow-through update of pending stories, log.

**Persistence:** none. Candle reading is rebuilt completely by `WarmUp()`; nothing is saved.

---

## 3.8 Calibrator and ParamLibrary additions

### 3.8.1 New Calibrator statistics (per timeframe, from the calibration window)
- Candle **body** size distribution and **absolute wick length** distribution (all candles, upper and lower together)
- Median tick volume
- Rank functions: `RankRange(tf, value)`, `RankBody(tf, value)`, `RankWick(tf, value)` returning 0..1
- (Candle range distribution, spread median, leg statistics and `ZoneThicknessRef` already exist from Parts 1 and 2.)

The same clamp (0.5x to 2.0x of library) and smoothing (15% per step) rules apply. Ranks use the symbol's own data, so the "climax" candle on gold and on EURUSD are each rare for that symbol.

### 3.8.2 New ParamLibrary entries (baseline; refined by the developer per class and timeframe in testing)

| Parameter | M5 | M15 | M30 |
|---|---|---|---|
| PriorMoveBars | 12 | 10 | 8 |
| FollowWindowBars | 4 | 3 | 3 |
| EvidenceLookbackBars | 6 | 5 | 4 |
| FadingLookbackBars | 5 | 5 | 5 |
| AbsorptionLookback | 8 | 8 | 6 |
| CandleBufferBars | 300 | 300 | 300 |

Global values (the same on every timeframe in this baseline):
`DojiBodyRatio 0.10`, `MinStoryStrength 0.35`, `PriorMoveMinLegs 0.5`, `MaxBarGapPeriods 3`, local median window 20 bars, `ClimaxRank 0.97`, `SpikeRank 0.995`, `MinSweepPenetration 2 x median spread`, `MaxSweepPenetrationLegs 1.0`, `SweepReturnBars 2`, `DisplaceBars 2`, `DisplacementLegFrac 0.5`, `LocFloor 0.15`, `LocProximity 1.0 x ZoneThicknessRef`, location weights (0.55, 0.20, 0.15, 0.10), type weights (section 3.5.1), and all `norm()` bounds written in sections 3.3 and 3.4.2.

---

## 3.9 Performance
Work is incremental: one new candle per timeframe per bar. Story detectors look back only a few bars. Reference-level lookups use Part 2's cached lists. No allocation inside the per-bar path (pre-allocated arrays). Warm-up replays at most `CandleBufferBars` bars per timeframe and should finish in a few seconds (developer-measured and logged).

---

## 3.10 Edge cases (must be handled)
- Zero-range candles: no division by zero; treat as doji with `range = tick size`.
- Opening gaps (INDEX, STOCK, ENERGY): `gapRel` is recorded; patterns spanning a gap larger than `MaxBarGapPeriods` are invalid.
- Missing bars or session breaks: use only consecutive bars inside a pattern.
- Very small history: if fewer than 50 closed candles exist, return empty results and log a warning.
- Contradicting stories (bullish and bearish at the same time): both are reported.

---

## 3.11 Verification output (no chart drawings, D40)

- **Experts log:** INFO for every story with `strength >= 0.5` (time, tf, type, direction, strength, trigger, invalidation, level) and for each follow-through resolution; DEBUG for every candle read.
- **`candles_<symbol>.csv`** (in `MQL5/Files/HuBot/`, appended): time, tf, event (`STORY_CREATED` or `STORY_RESOLVED`), type, direction, strength, trigger, invalidation, levelKind, levelPrice, priorMoveLegs, followStatus, followStrength, plus at M5 close any evidence with `contextualStrength >= 0.40` (raw, location weight, contextual, terms, reasons).
- At the end of a Strategy Tester run (`OnTester`), the Experts log prints a **distribution report**: count of each story type per timeframe per month, and of each follow-through status. It is for the developer's sanity check, not a pass/fail gate.

---

## 3.12 Part 3 deliverables and acceptance tests

**Deliverables (build order):**
1. `Config.mqh` additions: all enums, defines and structs from section 3.6
2. `Calibrator.mqh` additions (section 3.8.1)
3. `ParamLibrary.mqh` additions (section 3.8.2)
4. `Candles/CandleMetrics.mqh` and `Candles/SingleCandleReader.mqh`
5. `Candles/StoryDetectors.mqh` (the 11 detectors)
6. `Candles/StoryTracker.mqh` (follow-through)
7. `Candles/EvidenceAggregator.mqh` (families, noisy-OR, location weight)
8. `CandleReader.mqh` (facade) and Controller integration (decision-cycle step 3), logs and CSV

**Acceptance tests (all must pass):**
1. Compiles with 0 errors and 0 warnings; only the two inputs of section L; no chart objects.
2. **Metric correctness** on hand-built candles: `bodyRatio + upperWickRatio + lowerWickRatio = 1`; `closePos` correct; doji flagged; zero-range candle causes no error.
3. Ranks are monotonic. A candle at the symbol's 97th-percentile range gets `rangeRank` about 0.97. EURUSD, XAUUSD and an index produce different absolute thresholds in the log.
4. **Closed-bar only:** no metric uses shift 0. **No look-ahead:** results at time `t` are identical in live bar-by-bar operation, in warm-up, and when the run continues past `t`.
5. For **each of the 11 story types**: a constructed sequence that must fire (with the expected strength range) and a near-miss that must not fire.
6. **Sweep vs break:** a wick beyond a level that closes back within 2 bars gives a SWEEP; a close beyond the level that stays beyond gives none.
7. **Prior-move rule:** an engulfing, star, three-bar, tweezer, inside-fakeout, rejection or climax inside chop (prior move below `PriorMoveMinLegs`) produces no story.
8. **Follow-through:** PENDING until resolved; CONFIRMED on a close beyond the trigger or a same-direction displacement; FAILED on a close beyond the invalidation; EXPIRED otherwise; a resolved story never changes.
9. **Evidence aggregation:** overlapping patterns in the same family are not added; independent families raise the value but never exceed 1; older stories are discounted; FAILED stories are excluded.
10. **Location weighting:** the worked example of section 3.5.3 reproduces within a small tolerance; a pin bar in mid-range is at most about one third of the same pin bar at a MAJOR zone after an extended move. The log prints raw, location weight and contextual values.
11. **No double counting:** `GetEvidence` never reads the Part 2 `alignment` value; no story formula uses `volRel`.
12. **Consecutive-bar rule:** a pattern spanning a weekend or session gap larger than `MaxBarGapPeriods` is rejected.
13. Both directions can have evidence at the same time and both are returned.
14. Warm-up time and per-bar processing time are measured and logged.
15. `candles_<symbol>.csv` is written and readable; the distribution report prints at the end of a tester run.
16. Strategy Tester (real ticks) runs multi-month without errors.

---

## 3.13 Open items for Part 3

- OPEN-9: The list of 11 story types and their formulas are **baselines**. They will be refined with your screenshots: which candle patterns and stories you trust at reversals, and which you consider noise.
- OPEN-10: The `typeWeight` values, `norm()` bounds and location weights are starting values to be calibrated after signal-only testing (together with OPEN-5).

---

# PART 4: The Reversal Engine (State Machine and Real-vs-False Scoring)

**Status:** BUILT in v0.21 - code complete (deliverables 1-10), reviewed line-by-line against this section; the MT5 compile and the 25 acceptance tests of 4.17 await the user's run | previously defined in v0.7, revised in v0.8 (location robustness and graduated safety) | **Builds:** `CHB_ReversalSM` and its sub-modules | **Depends on:** Part 1 (all base modules), Part 2 (`StructureEngine`), Part 3 (`CandleReader`); calls the Part 5 aggregator through a fixed interface (stub until Part 5 exists)

**Builder rule for this Part:** build only the reversal engine. Do **not** build indicator internals (Part 5), the forecast (entry, SL, TP, lot, duration: Part 6) or order execution and trade management (Part 7). Part 4 decides **whether a real reversal exists, in which direction, and how confident HuBot is**. It never sends an order. Only the two inputs of section L exist (no other input), and no chart drawings.

**What this Part does in one sentence:** it follows each possible reversal through the stages a human trader goes through (watch, suspect, wait for proof, act, admit being wrong) and scores how "real" it is.

---

## 4.0 Part 4 decisions (locked)

| # | Topic | Decision |
|---|---|---|
| D41 | Provenance rule (applies to **every** Part) | Every numeric parameter carries a provenance tag: **S** (industry-standard convention), **T** (derived statistically from the symbol's own data) or **J** (expert-judgment baseline). J values are not claimed to be research-proven and must be validated in Part 10 before live use (section 4.1) |
| D42 | State machine | One **setup** per (direction, anchor). States: `WATCHING`, `CANDIDATE`, `CONFIRMED`, `ACTIVE`, `INVALIDATED`, `EXPIRED`, `CLOSED`. States cannot be skipped, but several transitions may occur on the same closed bar |
| D43 | Anchors | A setup is anchored to a **qualified zone** (Part 2) or to a **significant swing level**. No anchor, no setup (a candle pattern in mid-range is ignored) |
| D44 | Real vs false | Seven **reality checks** from the price action produce a **PA score (0-100)**. Four **gates** must also pass. Temporary **waits** and graduated **caution** (never an absolute lock) set how high the bar is (section 4.7) |
| D45 | Confidence | `confidence = 0.70 x PA + 0.30 x IND` (IND = indicator score 0-100 from Part 5; 50 = neutral; stub returns 50 until Part 5 exists). Price action is the engine, indicators confirm or veto |
| D46 | Proof before action | CONFIRMED requires structure proof on a **candle close** plus at least one second proof. The market must prove the idea; a pretty candle is not enough |
| D47 | Admit being wrong | A close beyond the setup's extreme (plus buffer), a broken anchor zone, or a failed retest **invalidates** the setup immediately |
| D48 | No trading on the past | Setups that reach CONFIRMED during warm-up replay are never executable. Only confirmations on live (or simulated-live) bars count |
| D49 | Conflicts | If both directions are CONFIRMED and their confidences differ by less than 10, neither proceeds on that bar; both stay CONFIRMED and are re-evaluated every bar, and the stronger one goes once it leads by 10 |
| D50 | Safety philosophy | **Few hard locks (money and system safety only, each with a defined end), short waits for temporary conditions, and graduated caution for everything about trade quality.** Caution raises the confidence bar, requires extra proof or reduces risk; it never refuses by itself (section 4.7) |
| D51 | Location is a hypothesis | Location only starts a watch. **Direction is decided by the market's proof** (structure break on a close), never by location alone. Location quality sets how high the bar is (section 4.3.4) |
| D52 | Break risk and clutter | HuBot estimates whether a level is likely to **hold or break** from how price arrives at it, and whether the map around it is cluttered (sections 4.3.5 and 4.3.6) |
| D53 | Shadow audit | Every setup held back by a wait or caution is **tracked as if it had been taken**, so testing shows which blocks protect money and which only cost opportunities (section 4.7.5) |

---

## 4.1 Parameter provenance rule (global, applies to Parts 1 to 4 and all later Parts)

**Why:** HuBot is meant to rest on standard, defensible methods, not on guesses. Some numbers are genuinely standard, some are measured from the symbol itself, and some are an expert's starting point that **only testing can prove**. The specification says which is which so nothing is mistaken for proven.

| Tag | Meaning | Examples | Status |
|---|---|---|---|
| **S** | Industry-standard convention | EMA 20/50/200, RSI 14, ATR 14, Efficiency Ratio 10, Bollinger 20/2.0, Keltner 20/1.5, Fibonacci 38.2/50/61.8, round-number levels, the standard definitions of body, wick, engulfing, star | Accepted as conventions. Their predictive value still depends on context |
| **T** | Derived from the symbol's own data | Every percentile threshold, median, leg statistic, zone thickness, penetration depth, round-number step, candle rank, calibration window handling, analog statistics (Part 6) | Statistically sound method; adapts to each symbol automatically |
| **J** | Expert-judgment baseline | Pivot widths, wick/body cut-offs in the story formulas, all score weights, thresholds (35/60/80, 45, 65), type weights, state-machine windows, the 70/30 split | **Not research-proven.** Validated only by testing |

**Honest note on evidence:** published studies on candlestick patterns are mixed. Patterns carry more information when combined with location, prior move and confirmation, which is exactly why HuBot never trades a pattern alone (Parts 2 to 4).

**Validation rule for J values (executed in Part 10):**
1. Walk-forward and out-of-sample testing on several symbols and market regimes.
2. **Robustness (plateau) test:** results must stay acceptable when a J value is changed by +/-20-30%. A parameter that only works at one exact value is rejected.
3. Full-set ablation of the indicator layer (already planned) and a component ablation of the seven reality checks.
4. J values are changed only in a developer tuning session with out-of-sample confirmation. They are never tuned live by the user (Level 3 adaptation in Part 1, section G.3, stays bounded and optional).

**Deliverable for every Part (builder):** keep `Docs/ParameterRegister.md` up to date: one row per parameter with name, class/timeframe, value, tag (S/T/J), module and purpose. Parts 1 to 3 parameters must be added to it when Part 4 is built.

---

## 4.2 Setups and the state diagram

A **setup** is HuBot's working hypothesis: "price may reverse here, in this direction." Several setups can exist at once (maximum `MaxSetupsPerDirection` = 3 per direction).

```
          WATCHING ──► CANDIDATE ──► CONFIRMED ──► ACTIVE ──► CLOSED
              │            │             │            │
              ▼            ▼             ▼            ▼
           EXPIRED    INVALIDATED/    INVALIDATED/  (trade invalidation
                       EXPIRED         EXPIRED       is handled in Part 7,
                                                     using IsStillValid)
```

| State | Meaning | Set by |
|---|---|---|
| `WATCHING` | Price is approaching a qualified anchor after an extended move | Part 4 |
| `CANDIDATE` | Reversal evidence appeared **at** the anchor | Part 4 |
| `CONFIRMED` | The market proved the reversal (structure proof plus a second proof, confidence above the effective threshold, no active wait) | Part 4 |
| `ACTIVE` | A forecast was accepted and an order/trade exists | Controller via `MarkActive` |
| `INVALIDATED` | The idea is dead (price proved it wrong) | Part 4 |
| `EXPIRED` | Nothing happened in time, or it was never tradable | Part 4 |
| `CLOSED` | The trade ended | Controller via `MarkClosed` |

Evaluation runs on every closed M5 bar (higher-timeframe data is already refreshed by then), in the order: update existing setups, then create new WATCHING setups, then resolve conflicts. Decision-cycle steps 4 (state machine) and 5 (confirmations) of Part 1 are executed **together**, because the confidence needs the indicator score.

---

## 4.3 WATCHING: anchors and creation

### 4.3.1 Anchors (what price can reverse from)
- **Zone anchor:** a Part 2 zone that is **qualified** (**effective** class NORMAL or better per Part 2 section 2.6.5, `tfMask` includes M30 or M15), whose state is FRESH, TESTED, WEAKENED or FLIPPED (not BROKEN, not ARCHIVED), with a role compatible with the direction (support or both for a buy; resistance or both for a sell).
- **Swing anchor:** a confirmed, not-superseded M30 or M15 main swing, not swept by a close, with `amplitudeFromPrev >= 1.0 x median leg` of its timeframe, that does not lie inside a zone (if it does, the zone is the anchor). A swing **low** anchors buys; a swing **high** anchors sells.
- **Pullback-band anchor (soft):** for **with-trend** reversals only (Part 2 alignment `SUPPORTS` with reversal class `WITH_TREND`). Take the latest completed M15 impulse leg in the M30 trend direction with `amplitude >= 1.0 x median M15 leg`. For a buy in an uptrend the band is `[legEnd - 0.618 x amplitude, legEnd - 0.382 x amplitude]` (mirror for a sell); the Fibonacci levels are standard (S). The band lapses when a close goes beyond the 78.6% retracement or an M15 CHoCH occurs against the trend. If the band overlaps a qualified zone, the zone is the anchor and the overlap counts as confluence. This lets HuBot find the end of a pullback when no horizontal zone is there.

### 4.3.2 Creation rule
Create a WATCHING setup for (direction, anchor) when **all** hold on a closed M5 bar:
1. Price (last close) is inside the anchor band, or within `ApproachDistance = ApproachDistanceLegs x median M15 leg` of it, **on the approach side** (above a support, below a resistance), or just beyond it by no more than the anchor's penetration allowance (section 4.4).
2. There was a **prior move into the anchor**: net move of the last `PriorMoveBars` (M15) bars is toward the anchor and at least `PriorMoveMinLegs` (Part 3) median legs.
3. No setup for the same (direction, anchor) exists, and the anchor is not in a repeat-failure wait (section 4.9). Anchors within `2 x ZoneThicknessRef` of each other **compete**: only the highest-scoring one creates a setup; the others are ignored while it exists.
4. A free slot exists (maximum 3 per direction); otherwise the new setup replaces the **lowest-scoring WATCHING** setup of that direction only if its anchor score is higher.

### 4.3.3 WATCHING lifetime
EXPIRED when price moves farther than `2 x ApproachDistance` from the anchor, or after `WatchMaxBars` M5 bars, or at a session/weekend gap larger than `MaxBarGapPeriods`, or when the anchor is BROKEN or ARCHIVED (then INVALIDATED).

### 4.3.4 Location quality (graduated, not yes/no) (D51)
Location is a **hypothesis**. It starts a watch; it never decides direction. How good the location is only changes **how high the bar is for CONFIRMED**:

| Quality | Anchor | Confirm threshold add | Extra proofs | Risk multiplier |
|---|---|---|---|---|
| `MAJOR` | zone with effective class MAJOR | -3 | 0 | 1.00 |
| `STRONG` | effective class STRONG | 0 | 0 | 1.00 |
| `NORMAL` | effective class NORMAL | +5 | +1 | 0.75 |
| `SOFT` | swing anchor, pullback band without a zone, or a zone downgraded by the Location Scorecard | +8 | +1 | 0.50 |

Zones of effective class WEAK are not eligible. A swing anchor with `amplitudeFromPrev >= 2.0 x median leg` counts as `NORMAL` instead of `SOFT`. "Extra proofs" are proofs beyond the base requirement of gate G3 (section 4.8). The values feed the caution ledger (section 4.7.3) and are stored in the setup (`locationQuality`, `riskMult`).

### 4.3.5 Break risk: will the level hold or break? (D52)
Many wrong calls come from trusting a level that is about to give way. For every anchor HuBot estimates `breakRisk` (0..1) from **how price is arriving**:

`breakRisk = clamp01( 0.55 x approachImpulse + 0.25 x weakened + 0.20 x usedUp )`

| Term | Definition |
|---|---|
| `approachImpulse` | `0.4 norm(approachEfficiency,0.5,0.9) + 0.3 norm(approachSpeedRank,0.6,0.95) + 0.3 (1 - fadingStrength)`. The approach is the latest M15 leg into the anchor; `approachSpeedRank` is the percentile rank of its speed among the symbol's legs; `fadingStrength` is the strongest Part 3 FADING story (0 if none) on M15 or M5. A fast, efficient approach with no fading is the typical picture of a level about to break |
| `weakened` | 1 if the anchor zone is WEAKENED, else 0 |
| `usedUp` | 1 if the zone had 3 or more touches in the last `UsedUpWindowBars` M15 bars, else 0 |

Effect: C1 is multiplied by `(1 - 0.5 x breakRisk)`, and `breakRisk >= 0.7` adds +5 to the confirm threshold. Higher-timeframe alignment is deliberately **not** part of this measure (it is already counted in C7 and in the caution ledger). Part 4 computes it because it needs both Part 2 and Part 3.

### 4.3.6 Map clutter: too many levels means less information
`clutter` = the number of other qualified zones (effective class NORMAL or better, any timeframe, not merged with the anchor) whose bands lie within `ClutterRangeLegs` (1.0) x the median M15 leg of the anchor's midpoint. If `clutter >= 3` the map is ambiguous at that spot and the confirm threshold gets +5. This works together with the competition rule of section 4.3.2.

---

## 4.4 WATCHING to CANDIDATE

Evaluate every closed M5 bar for each WATCHING setup. It becomes a CANDIDATE when **all** hold:

1. **At the location:** the extreme of a supporting story (low for buy, high for sell) lies within `[anchor.lower - allowedPoke , anchor.upper + LocProximity]` for a buy (mirrored for a sell), where `allowedPoke = max(zone.penetrationHigh, ZoneThicknessRef(tf))` and `LocProximity` is the Part 3 value.
2. **Evidence:** `GetEvidence(tf, direction)` from Part 3 for M15, M5 or M30 has `rawStrength >= CandidateMinRaw` (0.45) and at least one supporting story completed while at the location.
3. **Prior move:** the strongest supporting story satisfies Part 3's prior-move rule (`priorMoveLegs >= PriorMoveMinLegs`).
4. **No active WAIT condition** (section 4.7.2). Caution factors do not block a CANDIDATE; they act at confirmation, where money is committed.
5. `confidence >= CandidateThreshold` (45).

On creation record:
- `candidateExtreme`: for a buy, the lowest low among the supporting stories' invalidation prices and the lows of all bars since price first touched the anchor; for a sell, the highest high. `candidateExtremeTime` is that bar's time. **This is the stop reference for Part 6.**
- `candidateTrigger`: the highest `triggerPrice` among supporting stories (buy), lowest (sell).
- The ids of up to 8 supporting stories.

While CANDIDATE, if price makes a new extreme beyond `candidateExtreme` **without a close beyond it by `BreakBuffer(M5)`**, the extreme is extended (a wick) and `extremeExtended = true`. A close beyond invalidates (section 4.9).

---

## 4.5 Reality checks: real versus false (the price-action score)

Each check yields a value `c_i` from 0 to 1. `PA = sum(weight_i x c_i)`, giving 0 to 100. Weights are J-tagged baselines.

| # | Check | Weight | Real reversal looks like | False reversal looks like | `c_i` |
|---|---|---|---|---|---|
| C1 | **Location** | 18 | Reaction at a proven, high-score zone or an important swept level | Mid-range, weak or untested zone | `clamp01(0.75 zoneScoreNorm + 0.25 sweepLevelTerm) x (1 - 0.5 breakRisk)`; `zoneScoreNorm = anchorZone.score/100`; for a swing anchor `0.6 x norm(amplitudeFromPrev/medianLeg, 1.0, 2.5)`; for a pullback band `0.5 x norm(legAmplitude/medianLeg, 1.0, 2.5)`; `sweepLevelTerm` from Part 3 |
| C2 | **Something to reverse** | 12 | A long prior move and an exhausted trend | Fresh, strong trend; short prior move | `clamp01(0.5 priorMoveTerm + 0.5 exhaustionTerm)` (Part 3 definitions) |
| C3 | **Candle evidence** | 15 | Clear stories (rejection, sweep, engulfing...) on the setup and trigger timeframes | Weak or no candle evidence | `clamp01(0.45 rawM15 + 0.35 rawM5 + 0.20 rawM30)` using Part 3 **`rawStrength`** (never `contextualStrength`, so location is not counted twice) |
| C4 | **Structure break** | 20 | Structure actually breaks in the new direction on a close | Only a candle pattern, structure unchanged | After `candidateExtremeTime`: M5 minor-layer event = 0.5; M5 main-layer event = 0.8; M15 main-layer event = 1.0 (take the maximum). Events counted: for a buy `CHOCH_UP`, `BOS_UP`, `RANGE_BREAK_UP` (mirror for a sell) |
| C5 | **Follow-through and speed** | 12 | Fast, strong move away from the level | Slow, hesitant move | `0.5 followScore + 0.5 speedScore`. `followScore` = best `followStrength` of a CONFIRMED supporting story or of a same-direction DISPLACEMENT. `speedScore = norm(movedAwayLegs, 0.3, 1.2) x clamp01(ReactionFastBars / barsSinceExtreme)`, `movedAwayLegs` = best close away from `candidateExtreme` / median M15 leg |
| C6 | **Retest** | 8 | Broken level retested and held | Retest fails (price closes back through) | 1.0 if `retestHeld`, else 0. A failed retest is a false flag and invalidates (section 4.9) |
| C7 | **Higher-timeframe alignment** | 15 | M30 supports or at least does not oppose | Counter-trend into a strong M30 trend | Part 2 alignment: `SUPPORTS` 1.0, `NEUTRAL` 0.55, `AGAINST` 0.20, `AGAINST_STRONG` 0 (plus the caution of section 4.7.3) |

**Retest definition:** after the structure break (`confirmLevel` = the broken level from the Part 2 event), within `RetestWindowBars` M5 bars a closed M5 bar reaches back to within `RetestProximity` (1.0 x `ZoneThicknessRef(M5)`) of `confirmLevel` and **closes on the correct side** of it (above for a buy), and the next bar does not close beyond it by `BreakBuffer(M5)`. Then `retestDone = retestHeld = true`. If a bar closes back through the level by `BreakBuffer(M5)` instead, `retestDone = true`, `retestHeld = false`.

**Reality-check log:** each check is recorded as `SHB_RealityCheck` (name, result PASS/PARTIAL/FAIL/NA, points, maximum points, note) so every decision can be explained.

---

## 4.6 Confidence, tiers and the indicator interface

`confidence = 0.70 x PA + 0.30 x IND`, range 0 to 100.

**Tiers** (used later by Part 6/7 to scale risk, with a hard cap): `B` 65-74, `A` 75-84, `A+` 85 and above. Below 65 no tier.

**Indicator interface (fixed now, filled by Part 5):**

```cpp
struct SHB_IndicatorResult
{
   double score;        // 0..100, 50 = neutral, above 50 supports the direction
   int    waitMask;     // HB_WAIT_* bits (only abnormal conditions, e.g. a volatility spike)
   int    thresholdAdd; // caution: points added to the confirm threshold (0 = none)
   double riskMult;     // caution: 1.0 = none
   string reasons;      // why (for logs)
   string breakdown;    // text for logs
   double s[7];         // Part 5: the seven indicator scores (-1..+1), order of ENUM_HB_IND
   int    supportCount;  // Part 5: number of indicators with s >= +0.3
   int    opposeCount;   // Part 5: number with s <= -0.3
   int    naMask;        // Part 5: bit i set if indicator i was not applicable
};
// in CHB_ConfAggregator:
SHB_IndicatorResult Evaluate(const int direction, const SHB_Setup &setup);
```
Until Part 5 is built, the builder uses a **stub** that returns `score = 50`, no wait, no caution (`thresholdAdd = 0`, `riskMult = 1.0`), and logs "IND STUB" so it is obvious in the log.

---

## 4.7 Safety philosophy: locks, waits and graduated caution (D50)

**Principle (applies to every Part):** a human trader keeps finding opportunities. Capital is protected by a **small number of absolute locks** and by **adjusting how demanding and how large each trade is**, not by refusing whenever something looks imperfect. Every block needs a money-safety reason and a defined end.

| Level | Purpose | Behavior | Ends |
|---|---|---|---|
| **1. HARD LOCK** | Protect the account and the system | No new orders at all (open trades are still managed) | Defined per lock (4.7.1) |
| **2. WAIT** | Temporary abnormal conditions | The setup pauses and is **not** cancelled | After a fixed, short duration |
| **3. CAUTION** | Trade quality and context | The setup continues, but needs a higher confidence, extra proof and/or a smaller size | Disappears when the condition does |

### 4.7.1 Hard locks (built in Part 7; listed here so every Part respects them)
**Bypass (D82):** when `InpDisableRiskManagement = true` none of the money locks below blocks a new order; the halt flag is neither written nor obeyed and the emergency close-all does not fire. `SYSTEM` (including the kill switch) is never bypassed, and open trades keep being managed. Every bypassed block logs a WARNING when it would have fired (details in section L and 7.3.1).

| Lock | Rule | Ends |
|---|---|---|
| Daily loss | Loss of 3% of day-start equity | Next server day |
| Drawdown | 10% below peak equity | **Manual reset only** (delete `halt_<account>.flag`, see Part 7). The one lock with no automatic end, because it means HuBot is not behaving as validated |
| Open risk | Total open risk would exceed 1.5% of equity | When open risk falls |
| Margin | The order would use more than 50% of free margin | When margin frees up |
| Minimum-lot risk | The broker's minimum lot would risk more than 2x the intended risk | That trade is skipped; other setups with tighter stops can still trade |
| System | Wrong account type, trading disabled, market closed, history not ready, no valid price | When the condition clears |

### 4.7.2 Waits (temporary, never cancel a setup)
| # | Wait | Rule | Duration |
|---|---|---|---|
| W1 | `SPIKE` | A candle with `isSpike` on M5 or M15 (news-type bar) | `SpikeCooldownBars` M5 bars |
| W2 | `NEWS` | **Live only.** High-impact calendar event for the symbol's currencies within +/-`NewsWindowMinutes`. Not available in the Strategy Tester or for symbols the calendar cannot map; then skipped and logged once (OPEN-11) | The window |
| W3 | `CONFLICT` | Both directions CONFIRMED within `ConflictMargin` (section 4.10) | Until one leads by the margin, at most `ConfirmedHoldBars` |
| W4 | `REPEAT_FAIL` | Second invalidation of the same (direction, anchor) within `RepeatFailureWindowBars` | `RepeatFailureBlockBars` M5 bars for that anchor |
| W5 | `INDICATOR` | Abnormal-condition wait returned by Part 5 | At most `IndicatorWaitMaxBars` |

Every wait has a maximum duration. Afterwards the setup is re-evaluated normally or expires through its normal rules. There is no session or time-of-day wait (decision D5). Spread and trading-allowed checks belong to Parts 6 and 7.

### 4.7.3 Caution ledger (graduated, never a refusal by itself)
Each factor adds to the setup's `thresholdAdd`, `extraProofs` and `riskMult` (J baselines):

| Factor | thresholdAdd | extraProofs | riskMult |
|---|---|---|---|
| Alignment `AGAINST_STRONG` (counter-trend into a strong M30 trend) | +15 | +1, and P1 must come from an **M15 main-layer** event | 0.50 |
| Alignment `AGAINST` | +8 | 0 | 0.75 |
| Location quality `MAJOR` / `STRONG` / `NORMAL` / `SOFT` (4.3.4) | -3 / 0 / +5 / +8 | 0 / 0 / +1 / +1 | 1.00 / 1.00 / 0.75 / 0.50 |
| Break risk `>= 0.7` (4.3.5) | +5 | 0 | 1.00 |
| Map clutter `>= 3` (4.3.6) | +5 | 0 | 1.00 |
| First failure at this anchor within `FailureCooldownBars` (4.9) | +10 | 0 | 1.00 |
| Indicator caution (Part 5) | as returned | 0 | as returned |
| Account caution (losing streak, drawdown stage, daily loss: Part 7 and Part 1 section L; **bypassed entirely when `InpDisableRiskManagement = true`**, D82) | as returned | 0 | as returned |

**Combining:** `thresholdAdd = clamp(sum, -3, MaxThresholdAdd)` with `MaxThresholdAdd = 20`; `extraProofs = min(sum, 2)`; `riskMult = max(product, 0.25)`. The effective confirm threshold is `ConfirmThreshold + thresholdAdd`. A single caution factor never makes a setup unreachable (the highest single factor gives 80). Several heavy factors together (for example counter-trend into a strong trend, at a soft location, on a cluttered map) can make a setup practically unreachable. That is intended: it means almost everything about the trade is poor.

### 4.7.4 Account caution interface
`CHB_RiskManager::GetAccountCaution(SHB_Caution &out)` returns the account-level `thresholdAdd` and `riskMult` from the ladders in Part 1 section L. Until Part 7 exists, a **stub** returns 0 and 1.0. It also returns 0 and 1.0 whenever `InpDisableRiskManagement = true` (D82): the ladder is bypassed.

### 4.7.5 Shadow audit: do the blocks protect money or just cost opportunities? (D53)
Whenever a setup satisfies gates G1 to G3 and has `confidence >= ConfirmThreshold` (the base value) but is held back **only** by a wait or by caution (higher effective threshold or extra proof), HuBot records a **shadow trade**: reference entry = the close of that bar, risk reference `R = |entry - candidateExtreme|` (at least 3 x median spread), and the reasons that held it back. It tracks the next `ShadowWindowBars` closed M5 bars **without look-ahead** and labels it `WIN` if price reaches +1.5R before -1.0R, `LOSS` if -1.0R comes first, otherwise `TIMEOUT`. Shadow trades **never place orders**.

Report (Experts log at each daily calibration and at the end of a tester run, plus `shadow_<symbol>.csv`): for each wait and caution type, the count, win %, loss %, timeout % and average best excursion in R.

**Developer decision guide (J):** with at least 30 samples, a block whose shadow win rate is above 50% is **too hard** and gets relaxed (smaller add, fewer extra proofs); one below 35% is **protective** and stays or tightens. This is how "not too hard" is verified with data instead of opinion.

---

## 4.8 CANDIDATE to CONFIRMED

Evaluate every closed M5 bar. A CANDIDATE becomes CONFIRMED when **all four gates** pass:

| Gate | Requirement |
|---|---|
| **G1 Location** | The anchor is still valid (not BROKEN) and price touched it (section 4.4, condition 1) |
| **G2 Something to reverse** | Prior-move rule satisfied (stored `priorMoveLegs >= PriorMoveMinLegs`) |
| **G3 Proof** | **P1 (structure) is present AND at least `1 + extraProofs` of P2, P3, P4, P5** (`extraProofs` comes from the caution ledger, section 4.7.3; when it includes the M15 rule, P1 must come from an M15 main-layer event) |
| **G4 Score and waits** | `confidence >= ConfirmThreshold + thresholdAdd` (65 plus caution, section 4.7.3) and no active WAIT |

**Proofs** (all measured after `candidateExtremeTime`, on closed bars):

| Proof | Meaning | Test |
|---|---|---|
| **P1 Structure** (mandatory) | Market structure breaks in the new direction on a **close** | A Part 2 event in the direction (`CHOCH`, `BOS` or `RANGE_BREAK`) on M5 minor, M5 main or M15 main. `confirmLevel` = the event's level |
| **P2 Follow-through** | The candle evidence is confirmed | A supporting Part 3 story is `CONFIRMED`, or a same-direction `DISPLACEMENT` story exists on M5 or M15 |
| **P3 No new extreme** | Price fails to make a new extreme (higher low for a buy, lower high for a sell) | A confirmed M5 minor swing after `candidateExtremeTime` that is above `candidateExtreme + BreakBuffer(M5)` (buy) or below `candidateExtreme - BreakBuffer(M5)` (sell) |
| **P4 Retest held** | Broken level retested and held | Section 4.5, retest definition |
| **P5 Reaction** | Price moved away from the level quickly | `maxFavorableClose - candidateExtreme >= ReactionMinLegs x median M15 leg` within `ReactionBars` M5 bars of the extreme |

**Entry style is not decided here.** CONFIRMED carries `retestDone/retestHeld`; Part 6 chooses a market entry (retest already held) or a limit entry at the retest.

If the Part 6 forecast rejects a CONFIRMED setup (for example reward:risk too low), the setup stays CONFIRMED for at most `ConfirmedHoldBars` M5 bars (Part 6 is asked again each bar, because a retest may improve the plan), then becomes EXPIRED with the forecast's reason.

---

## 4.9 Invalidation, expiry and failure handling

**INVALIDATED (immediately, on the bar where it happens):**
- An M5 bar **closes beyond `candidateExtreme`** against the direction by at least `BreakBuffer(M5)`. A wick beyond it only extends the extreme (section 4.4).
- The anchor zone becomes BROKEN or ARCHIVED (a structure fact), or an anchor swing is taken out by a close.
- A **failed retest** (a close back through `confirmLevel` by `BreakBuffer(M5)` during the retest window).
- After CONFIRMED: a Part 2 `CHOCH` against the direction on M15 main.

**EXPIRED:**
- CANDIDATE with no CONFIRMED within `ConfirmWindowBars` M5 bars.
- CONFIRMED not executed within `ConfirmedHoldBars` M5 bars.
- Any non-ACTIVE setup at a session/weekend gap larger than `MaxBarGapPeriods`.
- The weaker setup once a conflict is decided (section 4.10).

**Failure handling (graduated):** after a first INVALIDATED, the same (direction, anchor) can be used again, but for `FailureCooldownBars` M5 bars its confirm threshold is +10 (caution). A second invalidation of the same (direction, anchor) within `RepeatFailureWindowBars` pauses that anchor for `RepeatFailureBlockBars` M5 bars (wait W4). A level that keeps failing is not trusted, but it is never banned forever.

`IsStillValid(setupId, reason)` re-evaluates the invalidation rules for an ACTIVE setup so that Part 7 can use it for the early "idea is wrong" exit.

---

## 4.10 Multiple setups, conflicts, hand-off and the replay rule

- **Both directions** can have setups at the same time.
- **Conflict rule (wait W3):** if a CONFIRMED setup exists in each direction and their confidences differ by less than `ConflictMargin` (10), neither proceeds on that bar. Both stay CONFIRMED and are re-evaluated every bar until `ConfirmedHoldBars` runs out. When one leads by the margin it proceeds and the other becomes EXPIRED (`CONFLICT_LOSER`).
- **Hand-off:** `GetBestConfirmed()` returns the best executable CONFIRMED setup after the conflict rule (the setup carries `riskMult`, `tier` and `candidateExtreme` for Parts 6 and 7). The Controller passes it to Part 6; on acceptance it calls `MarkActive(setupId, ticket)`; when the trade ends it calls `MarkClosed(setupId, resultR, reason)` (used for failure handling and statistics).
- **An opposite setup while a trade is ACTIVE** is flagged `oppositeToActive`; Part 7 decides what to do (default: ignore it).
- **Replay rule (D48):** during `WarmUp()` the engine runs in replay mode so that WATCHING/CANDIDATE setups and failure counters exist when live trading starts. Any setup reaching CONFIRMED during replay is set to EXPIRED with reason `HISTORICAL` (it is never executable), **and is registered with `AnalogStats` as a historical sample (Part 6)** so that the forecast has evidence from the first live bar. Only confirmations on bars **after** `liveStartTime` are executable.

---

## 4.11 Data structures (exact)

```cpp
enum ENUM_HB_SETUP_STATE { HB_SS_WATCHING = 0, HB_SS_CANDIDATE, HB_SS_CONFIRMED, HB_SS_ACTIVE,
                           HB_SS_INVALIDATED, HB_SS_EXPIRED, HB_SS_CLOSED };
enum ENUM_HB_ANCHOR_KIND   { HB_ANCHOR_ZONE = 0, HB_ANCHOR_SWING, HB_ANCHOR_PULLBACK };
enum ENUM_HB_LOC_QUALITY   { HB_LQ_NONE = 0, HB_LQ_SOFT, HB_LQ_NORMAL, HB_LQ_STRONG, HB_LQ_MAJOR };
enum ENUM_HB_TIER          { HB_TIER_NONE = 0, HB_TIER_B, HB_TIER_A, HB_TIER_APLUS };
enum ENUM_HB_CHECK_RESULT  { HB_CHK_NA = 0, HB_CHK_FAIL, HB_CHK_PARTIAL, HB_CHK_PASS };

// waits (temporary, never cancel a setup)
#define HB_WAIT_SPIKE         1
#define HB_WAIT_NEWS          2
#define HB_WAIT_CONFLICT      4
#define HB_WAIT_REPEAT_FAIL   8
#define HB_WAIT_INDICATOR     16

// caution factors (graduated; see the caution ledger, section 4.7.3)
#define HB_CAUTION_ALIGN_STRONG 1
#define HB_CAUTION_ALIGN        2
#define HB_CAUTION_LOCATION     4
#define HB_CAUTION_BREAKRISK    8
#define HB_CAUTION_CLUTTER      16
#define HB_CAUTION_FAILURE      32
#define HB_CAUTION_INDICATOR    64
#define HB_CAUTION_ACCOUNT      128

#define HB_PROOF_STRUCTURE   1   // P1
#define HB_PROOF_FOLLOW      2   // P2
#define HB_PROOF_HIGHERLOW   4   // P3
#define HB_PROOF_RETEST      8   // P4
#define HB_PROOF_REACTION    16  // P5

struct SHB_Caution
{
   int    thresholdAdd;
   double riskMult;
   string reasons;
};

struct SHB_RealityCheck
{
   string name;
   ENUM_HB_CHECK_RESULT result;
   double points, maxPoints;
   string note;
};

struct SHB_Setup
{
   int      id;
   int      direction;                 // +1 buy reversal, -1 sell reversal
   ENUM_HB_SETUP_STATE state;
   bool     historical;                // reached CONFIRMED during replay: never executable
   ENUM_HB_ANCHOR_KIND anchorKind;
   int      anchorId;                  // zone id or swing id
   double   anchorLower, anchorUpper, anchorScore;
   datetime createdTime, candidateTime, confirmTime, endTime, lastUpdateTime, waitUntilTime;
   double   candidateExtreme;          // stop reference for Part 6
   datetime candidateExtremeTime;
   bool     extremeExtended;
   double   candidateTrigger;
   double   confirmLevel;              // level broken by the structure proof
   bool     retestDone, retestHeld;
   int      proofMask, waitMask, cautionMask;
   double   comp[7];                   // c1..c7 (0..1)
   double   paScore, indScore, confidence;
   ENUM_HB_TIER tier;
   int      supportingStoryIds[8];
   int      supportingCount;
   ENUM_HB_ALIGNMENT      alignment;
   ENUM_HB_REVERSAL_CLASS reversalClass;
   double   priorMoveLegs;
   bool     oppositeToActive;
   ENUM_HB_LOC_QUALITY locationQuality;
   double   breakRisk;                 // 0..1
   int      clutter;
   int      thresholdAdd;              // clamped sum of caution points
   int      extraProofs;               // 0..2
   double   riskMult;                  // 0.25..1.0, applied by Parts 6 and 7
   double   confirmThresholdEff;       // ConfirmThreshold + thresholdAdd
   SHB_RealityCheck checks[12];
   int      checkCount;
   ulong    ticket;                    // set by MarkActive
   double   resultR;                   // set by MarkClosed
   string   endReason;
   string   reasons;                   // human-readable explanation
};
```

---

## 4.12 `CHB_ReversalSM` public interface (exact)

```cpp
class CHB_ReversalSM
{
public:
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *profile, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_StructureEngine *structure, CHB_CandleReader *candles,
             CHB_ConfAggregator *indicators, CHB_RiskManager *risk, CHB_Logger *log);
   bool WarmUp();                                           // replay mode (section 4.10)
   void SetLiveStart(const datetime t);                     // end of replay
   void OnNewBar(const ENUM_TIMEFRAMES tf);                 // full evaluation on M5; M15/M30 only refresh caches

   int  GetSetups(SHB_Setup &out[], const int maxCount, const bool activeOnly = true);
   bool GetSetupById(const int id, SHB_Setup &out);
   bool GetBestConfirmed(SHB_Setup &out);                   // executable, after the conflict rule
   void MarkActive(const int setupId, const ulong ticket);
   void MarkClosed(const int setupId, const double resultR, const string reason);
   bool IsStillValid(const int setupId, string &reason);

   bool SaveState(const int fileHandle);
   bool LoadState(const int fileHandle);
};
```

Sub-modules (own files under `Reversal/`): `CHB_SetupScanner` (anchors including pullback bands, WATCHING), `CHB_LocationAssessor` (location quality, break risk, clutter), `CHB_RealityChecks` (components, PA, confidence), `CHB_CautionRules` (waits W1-W5 and the caution ledger), `CHB_ProofTracker` (P1-P5, retest), `CHB_SetupBook` (list, conflicts, failure counters, persistence), `CHB_ShadowAudit` (section 4.7.5).

---

## 4.13 ParamLibrary additions (baseline, with provenance)

| Parameter | Value | Tag |
|---|---|---|
| ApproachDistanceLegs (x median M15 leg) | 0.6 | J |
| WatchMaxBars (M5 bars) | 144 | J |
| MaxSetupsPerDirection | 3 | J |
| CandidateMinRaw | 0.45 | J |
| CandidateThreshold / ConfirmThreshold | 45 / 65 | J |
| Tier cut-offs (A / A+) | 75 / 85 | J |
| Blend: price action / indicators | 70 / 30 | J (from product vision) |
| Reality-check weights C1..C7 | 18, 12, 15, 20, 12, 8, 15 | J |
| Alignment mapping (SUPPORTS, NEUTRAL, AGAINST, AGAINST_STRONG) | 1.0, 0.55, 0.20, 0 | J |
| Evidence blend (M15, M5, M30) | 0.45, 0.35, 0.20 | J |
| Structure score (M5 minor, M5 main, M15 main) | 0.5, 0.8, 1.0 | J |
| ConfirmWindowBars (M5) | 36 | J |
| ConfirmedHoldBars (M5) | 12 | J |
| ReactionMinLegs / ReactionBars / ReactionFastBars | 0.5 / 12 / 6 | J |
| RetestWindowBars (M5) | 24 | J |
| RetestProximity | 1.0 x ZoneThicknessRef(M5) | T |
| FailureCooldownBars (M5) | 24 | J |
| SpikeCooldownBars (M5) | 3 | J |
| NewsWindowMinutes (live only) | 15 | J |
| ConflictMargin | 10 | J |
| RepeatFailureWindowBars / RepeatFailureBlockBars (M5) | 144 / 36 | J |
| MaxThresholdAdd | 20 | J |
| IndicatorWaitMaxBars (M5) | 6 | J |
| Location quality table (4.3.4) and caution ledger (4.7.3) | as listed | J |
| Break-risk weights (approach, weakened, used-up) | 0.55, 0.25, 0.20 | J |
| UsedUpWindowBars (M15 bars) | 24 | J |
| ClutterRangeLegs | 1.0 | J |
| Pullback band / lapse level (Fibonacci) | 0.382-0.618 / 0.786 | S |
| ShadowWindowBars (M5) / shadow win-loss levels | 48 / +1.5R, -1.0R | J |
| BreakBuffer, ZoneThicknessRef, median legs, penetration allowance | from Parts 2 and 3 | T |

All of these are the same on every instrument class in this baseline; the developer may add class modifiers after testing.

---

## 4.14 Persistence and performance

- **Persistence:** `StateStore` saves WATCHING, CANDIDATE, CONFIRMED and ACTIVE setups, the failure counters per anchor and the Part 2 Location Scorecard. After a restore, every saved setup is re-checked against the bars closed since the save: invalidation and expiry rules are applied first. A restored CONFIRMED setup stays executable only if it is still within `ConfirmedHoldBars`.
- **Performance:** at most 6 setups plus a handful of anchors are processed per M5 bar. Anchor scanning uses Part 2's cached lists.

---

## 4.15 Verification output (no chart drawings)

- **Experts log:** every state change with time, direction, anchor, confidence and the reason string. Example: `BUY CONFIRMED conf 67 (PA 70, IND 60 STUB): M15 sweep of support zone #12 (score 74); M30 downtrend exhausted; M5 CHoCH at 1.0862; follow-through confirmed; retest pending`.
- **`decisions_<symbol>.csv`** (the file defined in Part 1): one row per state change: time, setupId, direction, event, state, anchor kind/id/band, c1..c7, PA, IND, s1..s7 (indicator scores), confidence, tier, proofMask, waitMask, cautionMask, thresholdAdd, riskMult, locationQuality, breakRisk, alignment, reversal class, session, spread, reason.
- **`shadow_<symbol>.csv`** (appended): one row per resolved shadow trade with the reasons that held it back and its outcome (section 4.7.5).
- At the end of a Strategy Tester run (`OnTester`) a **funnel report** is logged: setups per final state, WATCHING to CANDIDATE to CONFIRMED conversion rates, average confidence by tier, waits and caution factors by type, and the shadow-audit summary. It is for tuning, not a pass/fail gate.

---

## 4.16 Worked examples (acceptance targets)

**Example A (strong BUY).** At candidate time: C1 0.80, C2 0.60, C3 0.70, C4 0, C5 0.10, C6 0, C7 1.0 (SUPPORTS):
`PA = 18x0.80 + 12x0.60 + 15x0.70 + 20x0 + 12x0.10 + 8x0 + 15x1.0 = 14.4 + 7.2 + 10.5 + 0 + 1.2 + 0 + 15 = 48.3`. With IND 60: `confidence = 0.7x48.3 + 0.3x60 = 51.8`, which is at or above 45, so it becomes **CANDIDATE**.
Later, an M5 main-layer CHoCH (C4 = 0.8) and a confirmed story (C5 = 0.60): `PA = 14.4 + 7.2 + 10.5 + 16 + 7.2 + 0 + 15 = 70.3`, `confidence = 0.7x70.3 + 0.3x60 = 67.2`, which is at or above 65, with P1 and P2 present, no active wait and no caution factor, so it becomes **CONFIRMED** (tier B).

**Example B (mediocre).** C1 0.40, C2 0.30, C3 0.50, C4 0.5, C5 0.30, C6 0, C7 0.55 (NEUTRAL), IND 50:
`PA = 7.2 + 3.6 + 7.5 + 10 + 3.6 + 0 + 8.25 = 40.2`, `confidence = 0.7x40.2 + 0.3x50 = 43.1`, which is below 45, so it **never becomes CANDIDATE**.

**Example C (false reversal).** A perfect engulfing candle in the middle of a range (no qualified anchor): **no setup is created**, regardless of the candle's strength.

**Example D (counter-trend into a strong M30 trend: hard but not impossible).** Alignment `AGAINST_STRONG` gives C7 = 0 and caution `thresholdAdd +15`, `extraProofs +1` (P1 from an M15 main-layer event), `riskMult 0.50`. Take an exceptional setup at a MAJOR anchor (location quality MAJOR adds -3, so the total add is +12): C1 to C6 all 1.0, C7 0: `PA = 18 + 12 + 15 + 20 + 12 + 8 + 0 = 85`; with IND 80, `confidence = 0.7x85 + 0.3x80 = 83.5`. Effective threshold = 65 + 12 = 77, so it **can** be CONFIRMED (tier A), at half size. The same setup with ordinary scores (Example A with C7 = 0, `PA = 55.3`, IND 60, `confidence = 56.7`) stays far below the threshold and is not taken. Under the old design both would have been refused.

---

## 4.17 Part 4 deliverables and acceptance tests

**Deliverables (build order):**
1. `Config.mqh` additions: enums, defines and structs from section 4.11
2. `ParamLibrary.mqh` additions (section 4.13) and `Docs/ParameterRegister.md` (including Parts 1 to 3 parameters)
3. `Reversal/SetupBook.mqh` (list, ids, failure counters, conflicts)
4. `Reversal/SetupScanner.mqh` (anchors, WATCHING creation and lifetime)
5. `Reversal/RealityChecks.mqh` (C1-C7, PA, confidence, tiers, check records)
6. `Reversal/CautionRules.mqh` (waits W1-W5, caution ledger, account-caution interface; the news wait works only when the calendar is available) and `Reversal/LocationAssessor.mqh` (location quality, break risk, clutter)
7. `Reversal/ProofTracker.mqh` (P1-P5, retest) and `Reversal/ShadowAudit.mqh` (section 4.7.5)
8. `ReversalStateMachine.mqh` (facade, transitions, `IsStillValid`, replay mode, persistence hooks)
9. `ConfAggregator.mqh`: the `Evaluate` interface with the **stub** (real internals in Part 5)
10. Controller integration (decision-cycle steps 4 and 5), logs, CSV rows, funnel report

**Acceptance tests (all must pass):**
1. Compiles with 0 errors and 0 warnings; only the two inputs of section L; no chart objects.
2. **Legal transitions only:** table-driven tests of every allowed and forbidden transition. A setup cannot jump from WATCHING to CONFIRMED without passing CANDIDATE, although both may occur on the same bar and both are logged.
3. **Anchor rule:** a perfect candle pattern with no qualified anchor creates no setup (Example C).
4. **Worked examples A and B** reproduce the scores in section 4.16 within rounding.
5. **Gates:** a setup with a high PA but no structure proof (P1) stays CANDIDATE until EXPIRED; a setup with P1 but no second proof does not confirm; a setup with all proofs but confidence below 65 does not confirm.
6. **Waits and caution:** each wait pauses a setup without cancelling it and has a maximum duration (W1 spike, W2 news, W3 conflict, W4 repeat failure, W5 indicator via a fake aggregator); each caution factor changes `thresholdAdd`, `extraProofs` and `riskMult` exactly as in section 4.7.3; no single caution factor makes a setup unreachable. The news wait is skipped with a single log line in the Strategy Tester. A zone broken by a close invalidates the setup (a structure fact, not a block).
7. **Invalidation:** a close beyond `candidateExtreme` by `BreakBuffer(M5)` invalidates on that bar; a wick-only poke extends the extreme and does not invalidate; a BROKEN anchor invalidates; a failed retest invalidates; a CHoCH against on M15 invalidates a CONFIRMED setup.
8. **Expiry and failure handling:** each expiry rule works; after a first invalidation the anchor works again with +10 on the confirm threshold during `FailureCooldownBars`; a second invalidation within `RepeatFailureWindowBars` pauses that anchor for `RepeatFailureBlockBars`, after which it works again.
9. **Retest:** held and failed retests are detected exactly per the definition and feed C6 and P4.
10. **Conflict rule:** two confirmed opposite setups within the margin both wait and stay CONFIRMED; when one leads by the margin it proceeds and the other expires; if the hold time runs out both expire.
11. **Slot rule:** at most 3 setups per direction; a better anchor replaces the weakest WATCHING setup, never a CANDIDATE or CONFIRMED one.
12. **No trading on the past:** after warm-up, a setup that confirmed during replay is EXPIRED (`HISTORICAL`) and `GetBestConfirmed` never returns it.
13. **No look-ahead and determinism:** the same bars give the same setup history live and in replay up to the live-start time.
14. **Persistence:** restoring after a restart reproduces the setups, re-applies invalidation/expiry for the bars missed, and leaves no duplicates.
15. **Indicator interface:** with the stub, logs show `IND STUB` and IND = 50; with a fake aggregator returning other scores, waits and cautions, confidence, waits and caution values change as defined.
16. **Provenance:** `Docs/ParameterRegister.md` exists and every parameter in `ParamLibrary` (Parts 1 to 4) has a tag S, T or J.
17. `decisions_<symbol>.csv` receives one row per state change with all listed columns; the Strategy Tester run (real ticks, multi-month) ends without errors and prints the funnel report.
18. Different instruments (EURUSD, XAUUSD, an index) run without errors and produce different setup counts and calibrated thresholds in the log.
19. **Location quality classes** apply the threshold, extra-proof and risk-multiplier values of section 4.3.4; WEAK zones create no setup; zones downgraded by the Location Scorecard behave as SOFT.
20. **Break risk:** a constructed fast, efficient approach with no fading gives `breakRisk` above 0.7 and lowers C1; a decelerating approach into the same zone gives a low value.
21. **Clutter and competition:** with 3 or more nearby qualified zones the threshold rises by 5; of two anchors within `2 x ZoneThicknessRef` only the higher-scoring one creates a setup.
22. **Pullback-band anchor:** created only for with-trend reversals (alignment `SUPPORTS`, class `WITH_TREND`); band at 38.2%-61.8% of the latest qualifying M15 impulse leg; lapses beyond 78.6% or on an M15 CHoCH against the trend; if it overlaps a qualified zone, the zone becomes the anchor.
23. **Caution combination:** `thresholdAdd` is clamped to `[-3, 20]`, `extraProofs` to 2 and `riskMult` floored at 0.25; Example D reproduces.
24. **Shadow audit:** a setup held back only by a wait or caution gets a shadow record; the outcome is tracked without look-ahead; `shadow_<symbol>.csv` is written; no shadow record ever creates an order.
25. **Account caution:** with the stub no account caution is applied; with a fake risk manager returning values, `thresholdAdd` and `riskMult` change as defined.

---

## 4.18 Open items for Part 4

- OPEN-11: **News filter.** The MT5 economic calendar works live but not in the Strategy Tester, and it may not map every symbol. Backtests will therefore be slightly optimistic compared with live. Decide in Part 7 whether to keep the filter, and how to approximate it in testing (for example through the spike wait).
- OPEN-12: All Part 4 thresholds and weights (C1-C7 weights, 45/65, windows) are J-tagged baselines; they are validated in Part 10 and refined with the user's screenshots and signal-only observation.
- OPEN-13: Whether counter-trend reversals into a strong M30 trend (`AGAINST_STRONG`) stay allowed under heavy caution (current design) or are fully blocked in the first live period. Decide from the shadow audit.
- OPEN-14: Hard-lock numbers (3% daily, 10% drawdown, 1.5% open risk, 50% margin) and the account caution ladder (Part 1 section L) are J baselines; finalize in Part 7.
- OPEN-15: Location Scorecard values (`ScorecardMinN` 30, `ScorecardMinHold` 0.45) and the break-risk weights are J baselines.
- OPEN-16: The shadow-audit decision guide (above 50% win rate means a block is too hard; below 35% means it protects) is a J guideline.

---

# PART 5: The Indicator Layer (Second Opinion: Scores, Waits and Caution)

**Status:** defined in v0.9 | **Builds:** `CHB_ConfAggregator` and the seven `CHB_Conf_*` classes | **Depends on:** Part 1 (`DataManager`, `ParamLibrary`, `Calibrator`), Part 2 (`StructureEngine`), Part 3 (`CandleReader`), Part 4 (`SHB_Setup`, `SHB_IndicatorResult`, caution and wait rules)

**Builder rule for this Part:** build only the indicator layer. It replaces the **stub** that Part 4 used. Do **not** build the forecast (Part 6) or execution (Part 7). Indicators here **never create a signal**: they only score an existing setup, ask for a short wait, or ask for more caution. Only the two inputs of section L exist (no other input), and no chart drawings.

**Role in one sentence:** price action decides whether a reversal is real; the seven indicators are the calculator and the second opinion that raise or lower confidence by up to 30%, and in rare abnormal conditions ask HuBot to wait.

---

## 5.0 Part 5 decisions (locked)

| # | Topic | Decision |
|---|---|---|
| D55 | Role | Indicators are a **second opinion** worth 30% of the confidence (Part 4, D45). They cannot create a setup, confirm one, or trade on their own |
| D56 | One question each | Each of the seven indicators answers **one distinct question** (section 5.2). Information already measured by Parts 2, 3 or 4 is not measured again (overlap map, section 5.10) |
| D57 | Score scale | Every indicator returns a score from **-1 to +1** for the setup's direction (+1 = strongly supports the reversal, -1 = strongly opposes, 0 = neutral or not applicable). The aggregator turns the weighted average into `IND` 0 to 100 (50 = neutral) |
| D58 | No more vetoes | Part 1 spoke of indicator "vetoes". Under the safety philosophy of Part 4 (D50) they become **one rare wait** (extreme volatility) and **graduated caution** with caps. Indicators never lock |
| D59 | No stacking | Indicator caution is **suppressed** when Part 4 already applies caution for the same reason, and total indicator caution is capped (section 5.8) |
| D60 | Closed bars, no repainting | All values use closed bars only. A value for a past bar never changes. Own indicators are computed from candle arrays inside HuBot |
| D61 | Proof by testing | Every indicator carries a weight (J). An **indicator audit** (section 5.12) and a developer-only ablation switch show whether each one really helps; weak ones are reduced in code |

**Part 1 changes superseded here:** the `Score()` and `Veto()` methods of `CHB_IConfirmation` are replaced by one `Evaluate()` method (section 5.11), and "veto" in the Part 1 indicator table now means "wait or caution as defined in section 5.8".

---

## 5.1 Principles every indicator must follow

1. **Closed bars only** (shift 1 and older). No indicator may change a value it has already produced.
2. **Direction-aware:** `d = +1` evaluates a buy reversal, `d = -1` a sell reversal. All formulas below are written for `d = +1`; the sell version is the exact mirror.
3. **Reference points from the setup:** `ext = setup.candidateExtreme` and `extT = setup.candidateExtremeTime`. `AtExtreme(tf)` is the closed bar of timeframe `tf` that contains `extT`. If that bar has not closed yet, the term that needs it is **not applicable (NA)** until it closes.
4. **NA is neutral:** an indicator or term with no opinion returns 0 and still counts in the weight total, so missing evidence never inflates the score.
5. **Everything adapts to the symbol:** thresholds use percentile ranks from the symbol's own data (Calibrator, tag T) or ratios to median legs and spreads, never fixed pips.
6. **Each indicator reads the timeframes listed below**, evaluated when Part 4 asks (every closed M5 bar, for each setup in state CANDIDATE or CONFIRMED).

Helper functions: `clamp(x, a, b)`, `norm(x, a, b) = clamp((x - a) / (b - a), 0, 1)`.

---

## 5.2 The seven indicators: question, inputs, score

### 5.2.1 `CHB_Conf_Volatility` (index 0): "Is volatility normal, exhausted or extreme?"
- **Inputs:** ATR(14) on M15 and M5 (built-in `iATR`, S). `atrRank` = percentile rank of the latest closed ATR within the symbol's own ATR distribution for that timeframe (T). `atrPeakRatio = ATR_now / max(ATR over the last 10 closed M15 bars)`.
- **Score (same for both directions, because it describes the market, not the direction):**
  - `atrRank < 0.15` (dead market, little room to run, costs matter more): `-0.5`
  - `atrRank >= 0.85` and `atrPeakRatio <= 0.90` (volatility peaked and is falling: exhaustion): `+0.5`
  - `atrRank >= 0.85` and `atrPeakRatio > 0.97` (volatility still rising: danger of continuation): `-0.3`
  - otherwise `0`
- **Caution:** `atrRank >= 0.97` and rising: `thresholdAdd +3`, `riskMult 0.75`.
- **Wait:** `atrRank >= 0.995` on M15 or M5 (`0.99` for METAL and CRYPTO) raises `HB_WAIT_INDICATOR`, for at most `IndicatorWaitMaxBars` M5 bars.
- Single-candle spikes are handled by Part 3 (`isSpike`) and Part 4 (wait W1); this indicator describes the **volatility regime**.

### 5.2.2 `CHB_Conf_EMA` (index 1): "Is price at a dynamic support or resistance, and has the short-term turn started?"
- **Inputs:** EMA 20 and EMA 50 on M15, EMA 20 on M5, EMA 200 on M30 (built-in `iMA`, S).
- **It does not score trend direction** (Part 2 alignment already does that). It scores three things:
  - `pullbackTerm` (only when `setup.reversalClass = WITH_TREND` and the M15 EMA stack agrees with `d`: `EMA20 > EMA50` with rising EMA50 for a buy): `1 - norm(abs(ext - EMA50_M15) / medianLeg(M15), 0, 1.0)`. Otherwise 0.
  - `reclaimTerm`: 1 if, after `extT`, a closed M5 bar closes beyond EMA20(M5) in direction `d` while the bar at the extreme closed on the other side; else 0 (short-term momentum has turned).
  - `ema200Term`: `1 - norm(abs(ext - EMA200_M30) / medianLeg(M30), 0, 0.5)` (the extreme sits at a major dynamic level).
  - `againstTerm`: 1 if EMA20(M5) is sloping against `d` with `|slope|` at or above the 75th percentile of the symbol's EMA slopes (T) and there is no reclaim yet; else 0.
- **Score:** `s = clamp(0.45 pullbackTerm + 0.35 reclaimTerm + 0.20 ema200Term - 0.30 againstTerm, -1, +1)`.

### 5.2.3 `CHB_Conf_ZScore` (index 2): "Is price stretched far from its mean (reversal of what)?"
- **Inputs:** for M15 and M5: `resid = close - EMA20`, `sd` = standard deviation of `resid` over the last 50 closed bars; the stretch of the extreme: `zx = (ext - EMA20_at_bar) / sd_at_bar`, evaluated at `AtExtreme(tf)`.
- **Per timeframe:** `stretch = -zx` for a buy (`+zx` for a sell). 
  - `stretch >= 1.0`: `s_tf = norm(stretch, 1.0, 3.0)`
  - `-1.0 < stretch < 1.0`: `0`
  - `stretch <= -1.0` (price is already extended in the trade's direction: chasing): `s_tf = -norm(-stretch, 1.0, 2.5)`
- **Score:** `s = 0.6 s_M15 + 0.4 s_M5` (if one is NA, use the other).

### 5.2.4 `CHB_Conf_RSIDiv` (index 3): "Is momentum weakening at the extreme?"
- **Inputs:** RSI(14) (built-in `iRSI`, S) on M15 and M5, and the confirmed main-layer swings from Part 2. `prev` = the nearest confirmed swing low (for a buy) **before** `extT` within `RSIDivLookbackBars` (M15 40, M5 40; Part 1 table). `rd = RSI(AtExtreme) - RSI(bar of prev)`. Tolerance `tol = max(median spread, 0.1 ZoneThicknessRef)`. `RsiDivMin = 3` points (J).
- **Cases (buy):**
  - **Regular bullish divergence:** `ext < prev.price - tol` (lower low) and `rd >= RsiDivMin`: `r = 0.5 + 0.5 norm(rd, 3, 12)`. If the lows are equal (`|ext - prev.price| <= 0.5 ZoneThicknessRef`) and `rd >= RsiDivMin`: `r = 0.8 x (0.5 + 0.5 norm(rd, 3, 12))`.
  - **Hidden bullish divergence** (only for `WITH_TREND`): `ext > prev.price + tol` and `rd <= -RsiDivMin`: `r = 0.6 x (0.5 + 0.5 norm(-rd, 3, 12))`.
  - **Contradiction:** lower low **and** `rd <= -RsiDivMin` (momentum confirms the move): `r = -0.3`.
  - **Oversold bonus:** `RSI(AtExtreme) <= 30` adds `+0.2` (for a sell, `>= 70`).
  - No `prev` found: NA.
- **Score:** `s = clamp(0.6 r_M15 + 0.4 r_M5, -0.3, +1.0)`.

### 5.2.5 `CHB_Conf_Regime` (index 4): "Is the market trending cleanly or choppy, and does that favor this kind of reversal?"
- **Inputs:** Kaufman Efficiency Ratio, period 10 (S), on M30: `ER = |close_t - close_(t-10)| / sum(|close_k - close_(k-1)|)`. `erRank` = percentile rank within the symbol's own M30 ER distribution (T).
- **Score by reversal class (from Part 2):**
  - `COUNTER_TREND`: `s = 0.5 - norm(erRank, 0.3, 0.9)` (choppy market +0.5, very clean trend -0.5)
  - `RANGE_FADE`: `s = 0.5 x (1 - norm(erRank, 0.2, 0.6))`
  - `WITH_TREND`: `0`, except `-0.2` if `erRank < 0.2` (trend is doubtful)
  - `TRANSITION` / `UNKNOWN`: `0`
- **Caution:** `COUNTER_TREND` with `erRank >= 0.9`: `thresholdAdd +5`, `riskMult 0.75`, **only if** Part 4 alignment is `NEUTRAL` or `SUPPORTS` (no stacking with the alignment caution).

### 5.2.6 `CHB_Conf_RelVolume` (index 5): "Did participation behave like a real turn?"
Tick volume is a **proxy** (number of price changes) on forex and CFDs, so the weight is low. `volRel` comes from the Part 3 candle metric.
- **Terms** (evaluated on M5 and M15 around the strongest supporting story `st` of the setup):
  - `spikeTerm = norm(volRel of the story's bar, 1.3, 3.0)`, only if the story is a rejection-type story (REJECTION, SWEEP, CLIMAX, ENGULFING, STAR, THREE_BAR, INSIDE_FAKEOUT, TWEEZER)
  - `dryUpTerm = 1 - norm(mean volRel of the 3 bars before the story's first bar, 0.5, 0.9)` (the push into the level was on low participation)
  - `followTerm = norm(volRel of the bar that produced the structure proof P1, 1.0, 2.0)` (0 if the setup is not yet CONFIRMED)
  - `pressureTerm = norm(max volRel of the 3 approach bars that were momentum candles in the approach direction, 1.5, 3.0)` (heavy push into the level means it may break)
- **Score:** `s = clamp(0.40 spikeTerm + 0.25 dryUpTerm + 0.35 followTerm - 0.40 pressureTerm, -1, +1)`, averaged over M5 and M15 (NA parts ignored).
- **NA** if the symbol's tick volume is zero or missing (logged once).

### 5.2.7 `CHB_Conf_Squeeze` (index 6): "What are the volatility bands saying: stretch and snap-back, band walk, or squeeze release?"
- **Inputs (M15 and M5):** Bollinger Bands (20, 2.0, S): `%B = (close - lower) / (upper - lower)`; Keltner Channel (20, 1.5, S) built on EMA20 and ATR. Both computed by HuBot from candle arrays.
- **Terms (buy):**
  - `reentry`: within the last 5 closed bars the minimum `%B <= 0` (a close at or below the lower band) and the latest `%B >= 0.10`: 1. If the minimum is between 0 and 0.10 and the latest `%B >= 0.20`: 0.5. Otherwise 0.
  - `bandWalk`: at least 3 of the last 5 closes outside the lower band and the latest close still outside: 1 (do not fade a band walk).
  - `releaseWith` / `releaseAgainst`: a **squeeze** is "Bollinger bands inside Keltner channel". If at least 6 of the 10 bars before were in a squeeze and the squeeze ended within the last 5 bars, the **release direction** is the sign of `close - Bollinger midline` on the first bar after the squeeze. `releaseWith = 1` if it equals `d`, `releaseAgainst = 1` if it equals `-d`.
- **Score per timeframe:** `s_tf = clamp(0.6 reentry + 0.3 releaseWith - 0.4 releaseAgainst - 0.4 bandWalk, -1, +1)`; final `s = 0.5 s_M15 + 0.5 s_M5`.

---

## 5.3 Timeframes read by each indicator (summary)

| Indicator | M30 | M15 | M5 |
|---|---|---|---|
| Volatility | | ATR rank and peak | ATR rank (wait) |
| EMA | EMA 200 (dynamic level) | EMA 20/50 (pullback) | EMA 20 (reclaim, slope) |
| ZScore | | stretch at extreme | stretch at extreme |
| RSIDiv | | divergence | divergence |
| Regime | Efficiency Ratio | | |
| RelVolume | | volume around the story | volume around the story |
| Squeeze | | bands | bands |

---

## 5.4 Calibrator additions (per timeframe, symbol's own data)

Distributions needed for percentile ranks: ATR(14) on M15 and M5, Efficiency Ratio(10) on M30, absolute EMA20 slope (normalized by median range) on M5, and a rank function for each. Medians already exist (spread, tick volume, legs). The same clamp and smoothing rules apply. Ranks use closed bars only and no future data.

---

## 5.5 Class modifiers (baseline, from Part 1 section G.1)

| Class | Change |
|---|---|
| FOREX_MAJOR / MINOR / EXOTIC | `RelVolume` weight x0.8 (tick volume is a weak proxy) |
| INDEX, STOCK | `RelVolume` weight x1.2 |
| CRYPTO | `Regime` and `ZScore` weights x1.1; volatility wait at rank 0.99 |
| METAL | Volatility wait at rank 0.99 (spikes are common) |
| ENERGY, OTHER | baseline |

---

## 5.6 Aggregation into `IND`

- **Base weights (J, sum 100):** EMA 20, ZScore 20, RSIDiv 20, Regime 15, RelVolume 10, Squeeze 10, Volatility 5. After class modifiers, weights are renormalized so that `W = sum of enabled weights`.
- `IND = clamp( 50 + 50 x sum(w_i x s_i) / W , 0, 100 )`. If every indicator is NA, `IND = 50` exactly.
- **Agreement counts:** `supportCount` = number of indicators with `s >= +0.3`; `opposeCount` = number with `s <= -0.3`.
- The breakdown text for the log lists each score with its reason, for example: `IND 75.8 [Vol +0.50, EMA +0.50, Z +0.60, RSIDiv +0.70 (M15 regular, RSI 28 vs 36), Regime +0.20, RelVol +0.40, Squeeze +0.60]`.

---

## 5.7 Waits (rare)

Only one: **extreme volatility** (section 5.2.1) raises `HB_WAIT_INDICATOR`. It pauses the setup for at most `IndicatorWaitMaxBars` (6) M5 bars. Nothing else in the indicator layer can wait or lock.

---

## 5.8 Caution from indicators (graduated, capped, no stacking) (D58, D59)

| Source | thresholdAdd | riskMult | Condition |
|---|---|---|---|
| Disagreement | +5 | 1.00 | `opposeCount >= 3` |
| Regime (5.2.5) | +5 | 0.75 | counter-trend into a very clean M30 trend, **and** Part 4 alignment is `NEUTRAL` or `SUPPORTS` |
| Volatility (5.2.1) | +3 | 0.75 | `atrRank >= 0.97` and rising |

**Caps:** the total indicator `thresholdAdd` is at most `MaxIndThresholdAdd` (10) and the total `riskMult` is never below 0.60. The aggregator returns these through `SHB_IndicatorResult` (`thresholdAdd`, `riskMult`, `waitMask`), and Part 4 merges them into its caution ledger (factor "Indicator caution") without any further change.

---

## 5.9 Evaluation point and caching

- `Update(tf)` runs on that timeframe's closed bar (order M30, M15, M5), **before** the Part 4 evaluation. Each indicator keeps a ring buffer of its per-bar values for the last `IndBufferBars` (300) bars, so values can be looked up by time (for `AtExtreme`).
- `Evaluate(direction, setup, out)` is cheap (lookups and a few operations) because Part 4 calls it for each CANDIDATE and CONFIRMED setup every M5 bar.
- Built-in series (ATR, EMA, RSI) are obtained **only through `CHB_DataManager`** (Part 1 rule). Custom values (Efficiency Ratio, z-score, Bollinger, Keltner, relative volume) are computed from candle arrays. At start, buffers are filled from history; no replay is needed because indicator values depend only on past closed bars.

`CHB_DataManager` additions:
```cpp
enum ENUM_HB_BUF { HB_BUF_ATR14 = 0, HB_BUF_EMA20, HB_BUF_EMA50, HB_BUF_EMA200, HB_BUF_RSI14 };
bool GetBuffer(const ENUM_HB_BUF id, const ENUM_TIMEFRAMES tf, const int shift, const int count, double &out[]);
bool GetRates(const ENUM_TIMEFRAMES tf, const int shift, const int count, MqlRates &out[]);
```

---

## 5.10 Overlap map: what is measured where (no double counting)

| Concept | Measured in | What Part 5 does about it |
|---|---|---|
| Trend direction and higher-timeframe context | Part 2 (alignment), Part 4 (C7 and caution) | **EMA does not score trend direction** |
| Approach quality (fast, efficient push into a level) | Part 4 (`breakRisk`), Part 3 (FADING) | **Regime** uses the longer M30 market state, not the approach leg |
| Candle size spikes | Part 3 (`isSpike`), Part 4 (wait W1) | **Volatility** looks at the ATR regime, not single candles |
| Momentum weakening | Part 3 (FADING, candle-based) | **RSIDiv** is the only oscillator-based measure |
| Volume | Nowhere else (Part 3 excludes it by decision D39) | **RelVolume** is the only place |
| Leg-based exhaustion | Part 2 (`exhaustion`) | **ZScore** measures stretch from the mean, a different quantity |
| Band geometry and squeeze | Nowhere else | **Squeeze** |

---

## 5.11 Interface and data structures (exact)

```cpp
enum ENUM_HB_IND { HB_IND_VOLATILITY = 0, HB_IND_EMA, HB_IND_ZSCORE, HB_IND_RSIDIV,
                   HB_IND_REGIME, HB_IND_RELVOLUME, HB_IND_SQUEEZE, HB_IND_COUNT };

struct SHB_ConfOutput
{
   bool   applicable;     // false = NA (score 0)
   double score;          // -1..+1 for the setup's direction
   int    waitMask;       // HB_WAIT_INDICATOR only from Volatility
   int    thresholdAdd;   // caution points from this indicator
   double riskMult;       // caution risk multiplier from this indicator (1.0 = none)
   string note;           // short reason for the log
};

// supersedes the Part 1 version (Score/Veto are replaced by Evaluate)
class CHB_IConfirmation
{
public:
   virtual string Name() = 0;
   virtual bool   Init(CHB_DataManager *data, CHB_InstrumentProfile *profile,
                       CHB_ParamLibrary *lib, CHB_Calibrator *cal,
                       CHB_StructureEngine *structure, CHB_CandleReader *candles) = 0;
   virtual void   Update(const ENUM_TIMEFRAMES tf) = 0;      // on that timeframe's closed bar
   virtual bool   Evaluate(const int direction, const SHB_Setup &setup, SHB_ConfOutput &out) = 0;
   virtual string Describe() = 0;                             // raw values for the log
   virtual void   Deinit() = 0;
};

class CHB_ConfAggregator
{
public:
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *profile, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_StructureEngine *structure, CHB_CandleReader *candles);
   void Update(const ENUM_TIMEFRAMES tf);                     // updates all seven
   SHB_IndicatorResult Evaluate(const int direction, const SHB_Setup &setup);   // Part 4 interface
};
```

The Part 4 struct `SHB_IndicatorResult` is extended with `double s[7]; int supportCount; int opposeCount; int naMask;` (see section 4.6).

---

## 5.12 Indicator audit: do the indicators really help? (D61)

The shadow audit of Part 4 (section 4.7.5) is **extended**: besides held-back setups, every **CONFIRMED** setup is also tracked as a **reference trade** (same entry reference, `R`, window and win/loss levels) whether or not an order is placed. Each record stores the seven indicator scores `s1..s7` and `IND` at the time.

**Report** (Experts log at each daily calibration and at the end of a tester run, plus `indicators_audit_<symbol>.csv`): for each indicator, with its sample count: win rate when `s >= +0.3`, when `s <= -0.3` and when neutral, and the average best excursion in R.

**Developer decision guide (J):** with at least 30 samples in each of the supporting and opposing groups, an indicator is **useful** if the win rate when supporting exceeds the win rate when opposing by at least 10 percentage points. If not, its weight is reduced in code (down to 0). Small samples are noisy, so the final decision is made in Part 10 with walk-forward testing.

**Ablation switch (developer only):** compile-time constant `HB_ABLATE_MASK` (default 0). Bit `i` set disables indicator `i` (its weight becomes 0) so that complete test runs can be compared with and without it. Release builds must keep it 0.

---

## 5.13 ParamLibrary additions (baseline, with provenance)

| Parameter | Value | Tag |
|---|---|---|
| ATR period | 14 | S |
| EMA periods (M15: 20/50; M5: 20; M30: 200) | as stated | S |
| RSI period; oversold / overbought | 14; 30 / 70 | S |
| Efficiency Ratio period (M30) | 10 | S |
| Bollinger (period, deviation); Keltner (period, multiplier) | 20, 2.0; 20, 1.5 | S |
| Z-score look-back (bars) | 50 | J |
| RSIDivLookbackBars (M15, M5) | 40, 40 | J |
| RsiDivMin (points) | 3 | J |
| IndBufferBars | 300 | J |
| ATR rank levels (dead, high, caution, wait) | 0.15, 0.85, 0.97, 0.995 (0.99 METAL/CRYPTO) | J |
| ATR peak ratios | 0.90, 0.97 | J |
| EMA proximity bounds (pullback 0 to 1.0 legs; EMA200 0 to 0.5 legs); slope rank | as stated; 0.75 | J |
| Z-score bounds (1.0, 3.0, chase 2.5); M15/M5 mix | as stated; 0.6 / 0.4 | J |
| Regime bounds (0.3, 0.9; range 0.2, 0.6; low 0.2; caution 0.9) | as stated | J |
| RelVolume bounds and term weights (0.40, 0.25, 0.35, -0.40) | as stated | J |
| Squeeze thresholds (re-entry 0.10/0.20, 5-bar window, band walk 3 of 5, squeeze 6 of 10) and term weights | as stated | J |
| Indicator weights (20, 20, 20, 15, 10, 10, 5) and class modifiers | as stated | J |
| Support / oppose levels (+0.3 / -0.3) | as stated | J |
| MaxIndThresholdAdd / minimum riskMult | 10 / 0.60 | J |
| Indicator caution values (5.8) | as stated | J |
| IndicatorWaitMaxBars (M5) | 6 | J |
| Percentile ranks (all) | symbol's own distributions | T |

---

## 5.14 Worked examples (acceptance targets)

**Example A (supportive indicators).** Scores: Volatility +0.5, EMA +0.5, ZScore +0.6, RSIDiv +0.7, Regime +0.2, RelVolume +0.4, Squeeze +0.6, with weights Volatility 5, EMA 20, ZScore 20, RSIDiv 20, Regime 15, RelVolume 10, Squeeze 10:
`sum(w x s) = 5x0.5 + 20x0.5 + 20x0.6 + 20x0.7 + 15x0.2 + 10x0.4 + 10x0.6 = 2.5 + 10 + 12 + 14 + 3 + 4 + 6 = 51.5`, `W = 100`, so `IND = 50 + 50 x 0.515 = 75.75`. `supportCount = 6` (every indicator at +0.3 or above except Regime at +0.2), `opposeCount = 0`, no caution.

**Example B (mixed, with disagreement).** EMA -0.3, ZScore 0, RSIDiv NA (0), Regime -0.5, RelVolume 0, Squeeze -0.4, Volatility 0:
`sum(w x s) = -6 + 0 + 0 - 7.5 + 0 - 4 + 0 = -17.5`, `IND = 50 + 50 x (-0.175) = 41.25`. `opposeCount = 3` (EMA, Regime, Squeeze at or below -0.3), so the disagreement caution gives `thresholdAdd +5`.

**Example C (all NA).** Every indicator NA: `IND = 50` exactly, no caution, no wait.

**Example D (extreme volatility).** `atrRank = 0.996` on M15: Volatility raises `HB_WAIT_INDICATOR`; the setup pauses for up to 6 M5 bars and is then evaluated normally.

---

## 5.15 Part 5 deliverables and acceptance tests

**Deliverables (build order):**
1. `Config.mqh` additions: `ENUM_HB_IND`, `SHB_ConfOutput`, `ENUM_HB_BUF`, and the developer-only constant `HB_ABLATE_MASK` (default 0); extended `SHB_IndicatorResult`
2. `DataManager.mqh` additions (`GetBuffer`, `GetRates`)
3. `Calibrator.mqh` additions (section 5.4) and `ParamLibrary.mqh` additions (section 5.13), plus `Docs/ParameterRegister.md` update (all tagged)
4. `Confirmations/IConfirmation.mqh` (new interface)
5. `Confirmations/Conf_Volatility.mqh`, `Conf_EMA.mqh`, `Conf_ZScore.mqh`
6. `Confirmations/Conf_RSIDiv.mqh`, `Conf_Regime.mqh`, `Conf_RelVolume.mqh`, `Conf_Squeeze.mqh`
7. `Confirmations/ConfAggregator.mqh` (weights, class modifiers, `IND`, counts, waits, caution, caps)
8. `Reversal/ShadowAudit.mqh` extension: reference trades for CONFIRMED setups and the indicator report
9. Controller integration: `Update(tf)` before Part 4 evaluation; replace the stub; logs and CSV columns

**Acceptance tests (all must pass):**
1. Compiles with 0 errors and 0 warnings; only the two inputs of section L; no chart objects.
2. **No repainting:** every indicator value for a closed bar is identical when recomputed later, after warm-up, and in live bar-by-bar operation; shift 0 is never used.
3. **Correctness:** ATR, EMA and RSI from `DataManager` match reference calculations; own Efficiency Ratio, z-score, Bollinger, Keltner and relative volume match hand-calculated values on constructed data.
4. **Each indicator:** table-driven cases for a positive score, a negative score and NA, including every branch that depends on the reversal class (EMA pullback, Regime classes, RSI hidden divergence).
5. **NA handling:** with every indicator NA, `IND = 50` exactly; an indicator that becomes available later changes the score only through its weight.
6. **Aggregation:** Examples A (`IND = 75.75`) and B (`IND = 41.25` and `thresholdAdd +5`) reproduce; class modifiers change the weights as in 5.5 and weights are renormalized.
7. **Wait and caution:** extreme volatility raises the wait and it ends after `IndicatorWaitMaxBars`; the Regime caution is **suppressed** when Part 4 alignment is `AGAINST` or `AGAINST_STRONG`; caps (`thresholdAdd` at most 10, `riskMult` at least 0.60) hold.
8. **Time lookup:** values at `AtExtreme(tf)` are correct, including right after a restart and when the extreme bar of a higher timeframe has not closed yet (term is NA until it does).
9. **Volume safety:** with zero or missing tick volume `RelVolume` returns NA and logs once.
10. **Ablation:** with `HB_ABLATE_MASK` bit `i` set, indicator `i` has weight 0 and the result changes accordingly; the release build has the mask at 0.
11. **Integration with Part 4:** the stub is gone; `confidence = 0.7 PA + 0.3 IND`; Part 4 Examples A and B still reproduce when `IND` is forced to 60 and 50 by a test hook; with the real aggregator the log shows the per-indicator breakdown and no longer prints `IND STUB`.
12. **Indicator audit:** reference trades are recorded for every CONFIRMED setup with `s1..s7`; outcomes are tracked without look-ahead; `indicators_audit_<symbol>.csv` is written; no reference trade ever creates an order.
13. **Performance:** `Update` per bar and `Evaluate` per setup are timed and logged (a few milliseconds at most).
14. Different instruments (EURUSD, XAUUSD, an index) produce different calibrated ranks; no errors.
15. Strategy Tester (real ticks) runs multi-month without errors and prints the indicator report at the end.

---

## 5.16 Open items for Part 5

- OPEN-17: All indicator formulas, bounds and weights are J-tagged baselines. They are judged by the indicator audit and the ablation runs in Part 10 and refined with the user's screenshots.
- OPEN-18: Tick volume quality differs by broker and symbol. If `RelVolume` proves unreliable on many symbols, its weight goes to 0 for those classes in code.
- OPEN-19: Whether M30 should also feed `RSIDiv` and `Squeeze` (currently only M15 and M5). Decide after signal-only testing.

---

# PART 6: The Forecast Engine (Entry, Stop Loss, Take Profit, Lot Size, Duration)

**Status:** defined in v0.10, revised in v0.11 (one take profit only) | **Builds:** `CHB_ForecastEngine`, `CHB_AnalogStats` and their sub-modules | **Depends on:** Part 1 (all base modules), Part 2 (`StructureEngine`), Part 3 (`CandleReader`), Part 4 (`SHB_Setup`), Part 5 (indicator scores already inside the setup's confidence)

**Builder rule for this Part:** build only the forecast. Do **not** build order sending, order modification, trade management or the hard locks (Part 7). Part 6 turns a CONFIRMED setup into **one trade plan** and says "tradable" or "not tradable, because...". It never sends an order. Only the two inputs of section L exist (no other input), and no chart drawings.

**What this Part does in one sentence:** it does what an expert trader does after a reversal is confirmed: put the stop where the idea is proven wrong, aim at the next place price can realistically stall (checked against how far similar reversals really travelled on this symbol), judge whether the odds justify the risk, size the trade by risk, and say how long the move should take.

---

## 6.0 Part 6 decisions (locked)

| # | Topic | Decision |
|---|---|---|
| D62 | One plan from three timeframes | M30 supplies the obstacles (targets), M15 the setup and the leg measuring unit, M5 the entry and the stop reference. One plan per setup |
| D63 | Stop loss | **At the invalidation point:** just beyond `candidateExtreme` plus the zone's typical penetration depth plus the spread. Never an ATR multiple. Never tightened to improve the odds; a stop that is too far means no trade |
| D64 | Take profit | **One take profit per trade:** the nearest real obstacle that gives acceptable reward, placed just before it, with a path-clarity rule and a cap taken from how far similar reversals actually travelled on this symbol. No second target, no runner, no partial close |
| D65 | Evidence base | **Analog statistics:** for every past confirmed setup (history replay plus live), HuBot records how fast and how far price moved for and against the trade. Odds come from these records, shrunk toward a **no-edge** starting assumption when records are few |
| D66 | Entry style | **No chasing.** Market entry if price is still close to the broken level or the retest has held; otherwise a limit order at the retest |
| D67 | Duration | From the analog distribution of bars needed to reach the take profit; becomes the time stop |
| D68 | Lot size | Risk-based, scaled by confidence tier and by the setup's caution multiplier, reduced further at cold start, always below the built-in cap |
| D69 | Rejection | A plan can be rejected with a coded reason. The setup stays CONFIRMED and is asked again on the next bar (Part 4), because a retest may improve the plan |
| D70 | Honest check | Every plan is tracked to its outcome, and a **forecast calibration report** compares predicted odds with what actually happened |

---

## 6.1 Flow and outputs

`Build(setup)` runs on closed M5 bars for the best CONFIRMED setup (`GetBestConfirmed`). Steps:

1. **Reference prices:** ask, bid, spread, tick size, stops level, freeze level, `L15` (median M15 leg, the measuring unit), `ext = candidateExtreme`, `confirmLevel`.
2. **Stop price** (section 6.3). It depends only on `ext`, not on the entry.
3. **Entry candidates and choice** (section 6.5): market and/or limit.
4. **Obstacles and the single take profit** for the chosen entry (section 6.4).
5. **Odds and expected value** from the analog statistics (sections 6.2 and 6.6).
6. **Gates** (section 6.6). If any fails, return the coded reason.
7. **Duration and time stop** (section 6.7).
8. **Lot size** (section 6.8).
9. **Compose** the forecast record and the reasons text (section 6.10).

**Rejection reasons (`ENUM_HB_FORECAST_REASON`):** `OK`, `STOP_TOO_WIDE`, `STOP_TOO_TIGHT`, `SPREAD_HIGH`, `NO_TARGET`, `HARD_OBSTACLE`, `RR_LOW`, `NOT_REACHABLE`, `EV_LOW`, `LOT_MIN_RISK`, `CHASING`, `COLD_START_CONFIDENCE`, `INVALID_PLAN`.

---

## 6.2 Analog statistics (the evidence base) (D65)

### 6.2.1 What is stored per sample (`SHB_AnalogSample`)
A **sample** is created whenever a setup reaches CONFIRMED, live or in the history replay. It records the situation and then the outcome over the next `AnalogWindowBars` closed M5 bars (baseline 144, about 12 hours):

- Identity: confirm time, direction, `reversalClass`, `locationQuality`, `tier`.
- Reference: `refEntry` = the close of the confirmation bar; `extreme` = `candidateExtreme`.
- Outcome (measured in **legs**, where 1 leg = `L15`, the symbol's median M15 leg, so every symbol and period is comparable):
  - `mfeLegs` and `maeLegs`: the largest favorable and adverse move from `refEntry` inside the window.
  - **First-passage bars:** for each favorable level in the grid `FAV = {0.20, 0.35, 0.50, 0.75, 1.00, 1.50, 2.00, 3.00}` the M5 bar index at which price first reached it (`favPass[g]`), and for each adverse level in the grid `ADV = {0.10, 0.20, 0.35, 0.50, 0.75, 1.00, 1.50}` the bar at which it was first reached (`advPass[g]`); -1 if never inside the window.
- If a bar reaches both a favorable and an adverse level, the **adverse one is counted first** (conservative).
- A sample is **pending** until its window has fully closed. Pending samples are never used in a query (no look-ahead).

### 6.2.2 Where samples come from
1. **History replay at start:** during `WarmUp()` the Part 4 state machine runs in replay mode. Every setup that reaches CONFIRMED there is, as before, set to EXPIRED (`HISTORICAL`) so it can never be traded, **and is registered here as a historical sample**. Outcomes are measured on the bars that follow it in the replayed history.
2. **Live:** every setup that reaches CONFIRMED (whether or not an order is placed) is registered by the Controller.
Samples are kept in a ring of at most `AnalogMaxSamples` (2000), saved to `MQL5/Files/HuBot/analogs_<symbol>.dat`, and de-duplicated after a restart by (confirm time, direction).

### 6.2.3 The query (what the forecast asks)
`Query(setup, D, S)` answers: "how often did similar setups reach a favorable move of `D` before an adverse move of `S`, and how fast?" with `D` and `S` in legs.

- **Conservative grid rounding:** `D` is rounded **up** to the next `FAV` level and `S` **down** to the previous `ADV` level (smallest `ADV` level 0.10 if `S` is below it). If `D` exceeds 3.0 legs the plan is `NOT_REACHABLE`.
- **Empirical odds:** `pEmp` = share of finalized samples (at the chosen similarity level) whose `favPass[D]` exists and is **earlier** than `advPass[S]` (or `advPass[S]` is -1).
- **Similarity levels (back-off):** L1 = same `reversalClass` and `locationQuality`; L2 = same `reversalClass`; L3 = all samples of the symbol; L4 = none. Use the most specific level with at least `AnalogMinN` (30) finalized samples.
- **Shrinkage toward a no-edge prior:** `p = (n x pEmp + k x pPrior) / (n + k)` with `k = AnalogPriorWeight` (20) and `pPrior = S / (D + S) + PriorEdge`. `S / (D + S)` is the odds of a driftless random walk (no edge); `PriorEdge` (0.05) is the small allowance for a setup that passed all of HuBot's gates. With many samples the prior fades out by itself.
- **Reach cap (for the take profit):** from `mfeLegs` of the chosen samples: `capLegs65` = the distance that at least 65% of the samples reached. Prior when no samples: `PriorMfeCapLegs` (1.0 leg).
- **Duration:** the quantile `DurationQuantile` (0.75) of `favPass[D]` among samples that reached `D`; if fewer than 10 reached it, the fallback of section 6.7.
- **Cold start:** `coldStart = true` when the chosen level is L4 or the chosen level has fewer than `AnalogMinN` samples. Cold-start rules are in section 6.6.

Query result (`SHB_AnalogQuery`): `n`, `level`, `p`, `pEmp`, `capLegs65`, `durationBars`, `coldStart`.

---

## 6.3 Stop loss: at the invalidation point (D63)

For a buy (mirror for a sell):

`slPrice = ext - buffer`, `buffer = PenBuf + SpreadBuf`

- `PenBuf` = the anchor zone's `penetrationMedian` (the typical poke beyond this kind of level before it holds, Part 2) when the zone has at least 2 touches; otherwise the Calibrator fallback `penFallback(M5)` = the 75th percentile of the symbol's wick overshoot at swing extremes. Swing and pullback-band anchors always use the fallback.
- `SpreadBuf` = 1.0 x the current spread (for a sell, whose stop triggers on the ask, this is what protects against spread noise).
- Round the stop **outward** to the tick size.
- **Stops level:** if the distance between entry and `slPrice` is smaller than the broker's stops level, move the stop **outward** to the minimum; then the plan must still pass the gates, otherwise it is rejected.
- **Never tighten** the stop to improve reward:risk.
- `S = |entry - slPrice|` (stop distance).
- **Maximum stop:** `S <= MaxStop`, with `MaxStop` = the `StopMaxPct` (90th) percentile of the symbol's raw M15 leg amplitudes (Calibrator). Otherwise `STOP_TOO_WIDE`.
- **Minimum stop:** `S >= spread / SpreadMaxFracOfStop` (so spread is at most 12% of the stop) and at least the stops level. Otherwise `STOP_TOO_TIGHT`.

---

## 6.4 Take profit: one achievable target (D64)

### 6.4.1 Obstacles ahead of entry (buy shown; sell mirrored)
Collected from Part 2 and sorted by distance. Each has a price `obsPrice` (its near edge), a kind and a strength:

| Kind | Source | Strength |
|---|---|---|
| `ZONE` | Part 2 zones with effective class NORMAL or better (any timeframe), near edge = lower edge for a resistance | `HARD` if effective class STRONG or MAJOR, else `SOFT` |
| `PREV_DAY_WEEK` | Previous day/week high (Part 2 sources) | `HARD` |
| `SWING` | Confirmed M15/M30 main swing highs not taken out by a close, with `amplitudeFromPrev >= 1.0 x median leg` | `HARD` if amplitude `>= 2.0` legs, else `SOFT` |
| `FIB` | Fibonacci 38.2%, 50% and 61.8% retracements of the **prior leg** (the M15 leg that ended at the extreme, or from the last swing high to `ext`), standard (S) | `SOFT` |
| `MIDRANGE` | Midpoint of the M15 or M30 range band when the phase is RANGE (used for `RANGE_FADE`) | `SOFT` |

**Target price** for an obstacle: `tpPrice = obsPrice - approachGap`, where `approachGap = max(1.5 x median spread, 0.25 x ZoneThicknessRef(M15))` (price often turns before touching a level).

### 6.4.2 Take-profit selection
Walk the obstacles from nearest to farthest. For each, `D_k = tpPrice_k - entry`:
1. If `D_k < RRMin x S`: a `HARD` obstacle here means the trade cannot reach acceptable reward before a strong level, so the plan is rejected with `HARD_OBSTACLE`; a `SOFT` obstacle is skipped (price may pause there but is not expected to stop).
2. Otherwise this obstacle is the **candidate TP** (the first obstacle that offers at least `RRMin`). Stop searching.
3. If no obstacle qualifies ("open air"), the candidate is the reach cap alone (kind `CAP_ONLY`), valid only if the cap distance is at least `RRMin x S`; else `NO_TARGET`.

**Path clarity** follows from step 1: no `HARD` obstacle ever lies between entry and TP.

**Reachability cap:** `capDist = capLegs65 x L15` (the distance that about 65% of analog samples reached). If the candidate's `D` exceeds `capDist`, then `TP = entry + capDist` (flag `tpCapped = true`), valid only if `capDist >= RRMin x S`; otherwise `NOT_REACHABLE`.

### 6.4.3 One take profit only
HuBot sets **one** take profit per trade: the nearest achievable target. There is **no second target, no runner and no partial close**. The whole position is closed at the take profit, at the stop, by the time stop or by an invalidation exit (Part 7).

The take profit is rounded **inward** (toward entry) to the tick size.

---

## 6.5 Entry style: no chasing (D66)

Two candidate entries:
- **Market:** `entry = ask` (buy) or `bid` (sell) now.
- **Limit at the retest:** `entry = confirmLevel + offset` for a buy (minus for a sell), `offset = max(spread, 0.25 x ZoneThicknessRef(M5))`. Available only if the retest has not held yet, the limit price is on the correct side of the market and at least the stops level away.

`extension = direction x (current price - confirmLevel) / L15` (how far price has already run from the broken level).

| Market plan passes the gates? | `extension <= ChaseMaxLegs` (0.25) | Limit plan passes? | Choice |
|---|---|---|---|
| yes | yes | any | **MARKET** |
| yes | no | yes | **LIMIT** (do not chase) |
| yes | no | no | reject `CHASING` |
| no | any | yes | **LIMIT** |
| no | any | no | reject with the market plan's reason |

If `retestHeld` is already true, only the market plan exists (and `CHASING` applies if price has run too far).

**Limit order terms:** it expires after `LimitExpiryBars` (12) M5 bars; it is cancelled (by Part 7) if the setup is invalidated or if price reaches `cancelLevel = tp` before filling. Duration counts from the fill.

---

## 6.6 Reward:risk, odds and the gates

For the chosen entry: `RR = D / S`.

**Spread-aware odds (replaces a separate cost term).** Because a buy enters at the ask but targets and stops are hit on the bid, the odds are queried with the **chart-distance** equivalents: `D_q = (D + spread) / L15`, `S_q = (S - spread) / L15` (for a sell, the same with the roles of ask and bid exchanged by symmetry). Then `p = Query(D_q, S_q).p` and
`EV = p x RR - (1 - p) x 1` (in units of risk, R).

**Gates (all must pass, in this order):**
| Gate | Rule | Reason code |
|---|---|---|
| F1 Stop | `MinStop <= S <= MaxStop`, stops level respected | `STOP_TOO_TIGHT` / `STOP_TOO_WIDE` |
| F2 Spread | `spread <= SpreadMaxFracOfStop x S` and spread at or below the symbol's `SpreadPctLimit` percentile (Calibrator) | `SPREAD_HIGH` |
| F3 Target | TP found, no hard obstacle in the path, `RR >= RRMin` (1.2) | `NO_TARGET`, `HARD_OBSTACLE`, `RR_LOW` |
| F4 Reachability | TP within the analog cap | `NOT_REACHABLE` |
| F5 Odds | `EV >= EVMin` (0.10 R) | `EV_LOW` |
| F6 Entry | the entry rule of section 6.5 | `CHASING` |
| F7 Lot | section 6.8 | `LOT_MIN_RISK` |
| F8 Cold start | if `coldStart`: `confidence >= confirmThresholdEff + ColdStartAdd` (10) | `COLD_START_CONFIDENCE` |
| F9 Sanity | SL on the loss side, TP on the profit side, prices normalized | `INVALID_PLAN` |

**Honesty about the cold start:** with no data, the odds equal the random-walk odds plus the small `PriorEdge`, so the expected value check is close to a formality. The protection at cold start comes from the reward:risk gate, the higher confidence requirement (F8) and the **halved risk** (section 6.8). As samples accumulate, the check becomes a real test of whether the setup type pays on this symbol.

---

## 6.7 Duration and time stop (D67)

- `durationBars` (M5 bars) = the `DurationQuantile` (0.75) of the bars analog samples needed to reach `D_q` (those that reached it); if fewer than 10 did: `durationBars = ceil( DurationFallbackFactor x D / speedM5 )` with `speedM5` = median M15 leg speed / 3 (price per M5 bar) and `DurationFallbackFactor` 1.5.
- Clamp to `[MinDurationBars (6), AnalogWindowBars]`.
- **Time stop (used by Part 7):** `timeStopBars = durationBars` counted from the fill. `progressLevel = entry + 0.5 x D` (sell: minus). If, at the time stop, no closed bar has traded beyond `progressLevel`, the forecast was wrong: close or tighten.
- A pending order expires after `expiryBars = LimitExpiryBars`.

---

## 6.8 Lot size (D68)

1. `riskPct = HB_RISK_PER_TRADE_PCT x tierScale x riskMult x coldMult`, then `riskPct = min(riskPct, HB_RISK_MAX_PCT)`.
   - `tierScale`: tier B 1.0, A 1.4, A+ 2.0 (so 0.5%, 0.7%, 1.0% with all multipliers at 1).
   - `riskMult` = the setup's caution multiplier (Part 4, already including indicator and account caution; floor 0.25).
   - `coldMult` = `ColdStartRiskMult` (0.5) if `coldStart`, else 1.
2. `riskMoney = AccountEquity x riskPct / 100`.
3. `lossPerLot` = `abs(OrderCalcProfit(orderType, symbol, 1.0, entry, slPrice))` (handles contract size and cross-currency); fallback: `S / tickSize x tickValueLoss`.
4. `lots = riskMoney / lossPerLot`, rounded **down** to the volume step, clamped to the maximum volume.
5. If `lots < minLot`: allowed only if `minLot x lossPerLot <= HB_MAX_MINLOT_RISK_MULT x riskMoney`; then `lots = minLot`; otherwise `LOT_MIN_RISK`.
6. **No partial close:** the whole position has one stop and one take profit.

Exposure, margin and the other hard locks are enforced by Part 7 before any order is sent.

---

## 6.9 What Part 6 does not decide
Break-even, trailing, the early invalidation exit and the use of `timeStopBars` belong to Part 7. Part 6 only provides the numbers they need (`progressLevel`, `timeStopBars`, `candidateExtreme` through the setup).

---

## 6.10 Data structures (exact)

```cpp
enum ENUM_HB_ENTRY_TYPE { HB_ENTRY_MARKET = 0, HB_ENTRY_LIMIT };
enum ENUM_HB_OBST_KIND  { HB_OBS_ZONE = 0, HB_OBS_PREV_DAY_WEEK, HB_OBS_SWING, HB_OBS_FIB,
                          HB_OBS_MIDRANGE, HB_OBS_CAP_ONLY };
enum ENUM_HB_FORECAST_REASON { HB_FR_OK = 0, HB_FR_STOP_TOO_WIDE, HB_FR_STOP_TOO_TIGHT, HB_FR_SPREAD_HIGH,
                               HB_FR_NO_TARGET, HB_FR_HARD_OBSTACLE, HB_FR_RR_LOW, HB_FR_NOT_REACHABLE,
                               HB_FR_EV_LOW, HB_FR_LOT_MIN_RISK, HB_FR_CHASING,
                               HB_FR_COLD_START_CONFIDENCE, HB_FR_INVALID_PLAN };

struct SHB_AnalogSample
{
   datetime confirmTime;
   int      direction;
   ENUM_HB_REVERSAL_CLASS reversalClass;
   ENUM_HB_LOC_QUALITY    locationQuality;
   ENUM_HB_TIER           tier;
   double   refEntry, extreme;
   bool     historical;
   bool     pending;
   double   mfeLegs, maeLegs;
   int      favPass[8];                 // M5 bars to first reach each FAV level, -1 = never
   int      advPass[7];                 // M5 bars to first reach each ADV level, -1 = never
};

struct SHB_AnalogQuery
{
   int      n;                          // finalized samples used
   int      level;                      // 1..4 (4 = prior only)
   double   p, pEmp;                    // shrunk and empirical odds
   double   capLegs65;                  // reach cap in legs
   int      durationBars;
   bool     coldStart;
};

// Extends and supersedes the "reserved" record in section K of Part 1
struct SHB_Forecast
{
   int      setupId;
   int      direction;                  // +1 / -1
   double   confidence;                 // 0..100
   ENUM_HB_TIER tier;
   int      zoneId;                     // anchor zone id (or -1)
   ENUM_HB_ENTRY_TYPE entryType;
   double   entry;                      // market reference or limit price
   double   sl, tp;
   double   stopDist;                   // S in price
   double   penBuf, spreadBuf;
   ENUM_HB_OBST_KIND tpKind;
   bool     tpCapped;
   double   rr;
   double   p, ev;                    // spread-aware odds and expected value (R)
   int      analogN, analogLevel;
   bool     coldStart;
   double   riskPct, riskMoney, riskMult;
   double   lots;
   int      durationBars;               // on M5
   int      timeStopBars;
   double   progressLevel;
   int      expiryBars;                 // pending order lifetime (M5 bars); 0 for market
   datetime expiry;
   double   cancelLevel;                // cancel a pending order if price reaches it (tp)
   string   reasons;                    // human-readable explanation
};
```

**Reasons text example:** `BUY MARKET 1.08650: SL 1.08432 (below sweep low 1.08480, +0.00040 zone poke, +0.00008 spread); TP 1.08913 (Fibonacci 61.8% of the prior leg); RR 1.21; p(TP before SL) 0.51 from 64 analogs (level 1), EV +0.13R; about 22 M5 bars; risk 0.70% (tier A), 0.32 lots`.

---

## 6.11 Interfaces (exact)

```cpp
class CHB_AnalogStats
{
public:
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *profile, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_Logger *log);
   void RegisterConfirmed(const SHB_Setup &setup, const double refEntry, const bool historical);
   void OnNewBar(const ENUM_TIMEFRAMES tf);                   // M5: update pending samples (live and replay)
   SHB_AnalogQuery Query(const SHB_Setup &setup, const double dLegs, const double sLegs);
   int  SampleCount(const bool finalizedOnly = true);
   bool SaveState(const int fileHandle);
   bool LoadState(const int fileHandle);
};

class CHB_ForecastEngine
{
public:
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *profile, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_StructureEngine *structure, CHB_CandleReader *candles,
             CHB_AnalogStats *analogs, CHB_Logger *log);
   bool   Build(const SHB_Setup &setup, SHB_Forecast &out, ENUM_HB_FORECAST_REASON &why);
   string Explain(const SHB_Forecast &f);
};
```
Sub-modules (own files under `Forecast/`): `CHB_StopPlanner`, `CHB_TargetPlanner` (obstacles, take profit, reach cap), `CHB_EntryPlanner`, `CHB_LotSizer`, `CHB_PlanAudit` (section 6.13).

---

## 6.12 Calibrator and ParamLibrary additions

**Calibrator (per symbol, closed data only, same clamp and smoothing rules):** the 90th percentile of raw M15 leg amplitudes (`MaxStop`), the spread percentile used as the symbol's spread limit, and the wick-overshoot 75th percentile fallback `penFallback(M5)`. Median legs, spreads and `ZoneThicknessRef` already exist.

**ParamLibrary (baseline, with provenance):**

| Parameter | Value | Tag |
|---|---|---|
| Fibonacci levels | 0.382, 0.5, 0.618 | S |
| Lot rounding to the broker's step; `OrderCalcProfit` for money at risk | n/a | S |
| `L15` (measuring unit), spread median, zone thickness, penetration statistics, spread percentile | from the Calibrator and Part 2 | T |
| RRMin / EVMin | 1.2 / 0.10 R | J |
| SpreadMaxFracOfStop / SpreadPctLimit | 0.12 / 90th percentile | J |
| StopMaxPct (percentile of M15 leg amplitudes) | 90 | J |
| ApproachGap | `max(1.5 x median spread, 0.25 x ZoneThicknessRef(M15))` | J |
| Obstacle strength rules (HARD/SOFT) | as in 6.4.1 | J |
| ChaseMaxLegs / LimitExpiryBars / limit offset | 0.25 / 12 / `max(spread, 0.25 x ZoneThicknessRef(M5))` | J |
| AnalogWindowBars / AnalogMaxSamples | 144 / 2000 | J |
| FAV and ADV grids | as in 6.2.1 | J |
| AnalogMinN / AnalogPriorWeight / PriorEdge | 30 / 20 / 0.05 | J |
| Target reach share | 0.65 | J |
| PriorMfeCapLegs | 1.0 | J |
| ColdStartAdd / ColdStartRiskMult | 10 / 0.5 | J |
| DurationQuantile / DurationFallbackFactor / MinDurationBars | 0.75 / 1.5 / 6 | J |
| tierScale (B / A / A+) | 1.0 / 1.4 / 2.0 | J |

---

## 6.13 Forecast calibration (honest check) (D70)

`CHB_PlanAudit` records the **first plan with valid geometry** built for each setup (accepted or rejected): entry, `sl`, `tp`, predicted `p`, `ev` and the reason code. It then tracks the closed M5 bars of the next `AnalogWindowBars` **without look-ahead** and labels the plan `TP_FIRST`, `SL_FIRST` or `TIMEOUT` (same-bar tie counts as `SL_FIRST`). Plan records never create orders.

**Report** (Experts log at each daily calibration and at the end of a tester run, plus `forecast_audit_<symbol>.csv`): predicted-odds buckets (below 0.30, 0.30-0.40, 0.40-0.50, 0.50-0.60, above 0.60) against the observed `TP_FIRST` share, with counts; reject-reason counts; average `RR`, `p`, `EV` and duration. If predicted odds are systematically higher than observed, the developer reduces `PriorEdge` or raises `EVMin` in code (a Part 10 decision).

---

## 6.14 Worked example (acceptance target)

EURUSD-like numbers. **Setup:** BUY, tier A, caution multiplier 1.0, not cold start, `retestHeld` false, `confirmLevel = 1.08620`, current ask 1.08650, bid 1.08642 (spread 0.00008), `ext = 1.08480` (the sweep low), anchor zone `penetrationMedian = 0.00040`, `L15 = 0.0030`, `MaxStop = 0.0075`.

1. **Stop:** `buffer = 0.00040 + 0.00008 = 0.00048`; `slPrice = 1.08480 - 0.00048 = 1.08432`. Market entry at 1.08650: `S = 0.00218` (21.8 pips, 0.73 legs). Spread is 3.7% of `S` (limit 12%): F1, F2 pass.
2. **Entry:** `extension = (1.08650 - 1.08620) / 0.0030 = 0.10 <= 0.25` and the market plan passes the gates below, so **MARKET**.
3. **Obstacles** (prior leg from 1.0920 down to 1.0848, amplitude 0.0072): Fibonacci 38.2% at 1.08755 (D 0.00105, below `1.2 x S = 0.00262`, skip), 50% at 1.0884 (D 0.0019, skip), 61.8% at 1.08925, `tpPrice = 1.08925 - 0.00012 = 1.08913`, `D = 0.00263`, `RR = 1.21` (soft, first with at least 1.2): **TP = 1.08913**. The M15 swing high at 1.0905 and a strong M30 resistance zone at 1.0950 (HARD) lie beyond; no hard obstacle is in the path. That is the **only** target.
4. **Reach cap:** analog level 1, `n = 64`, `capLegs65 = 1.10` legs = 0.0033: `D = 0.00263 <= 0.0033`, not capped.
5. **Odds:** `D_q = (0.00263 + 0.00008)/0.0030 = 0.90` legs, rounded up to **1.00**; `S_q = (0.00218 - 0.00008)/0.0030 = 0.70`, rounded down to **0.50**. `pPrior = 0.50/(1.00 + 0.50) + 0.05 = 0.383`. With `pEmp = 0.55`: `p = (64 x 0.55 + 20 x 0.383)/84 = 0.510`. `EV = 0.510 x 1.21 - 0.490 = +0.127 R >= 0.10`: **passes**.
   *Variant:* if `pEmp = 0.45`, `p = 0.434` and `EV = 0.434 x 1.21 - 0.566 = -0.041 R`: rejected `EV_LOW`.
6. **Duration:** among analog samples that reached 1.0 leg, the 75th percentile is 22 bars: `durationBars = 22`, `timeStopBars = 22`, `progressLevel = 1.08650 + 0.5 x 0.00263 = 1.087815`.
7. **Lot:** equity 10,000, tier A: `riskPct = 0.5 x 1.4 x 1.0 x 1 = 0.70%`, `riskMoney = 70`. One lot loses `0.00218 x 100000 = 218` at the stop, so `lots = 70/218 = 0.321`, rounded down to **0.32**. The whole 0.32 lots close at the take profit.

---

## 6.15 Part 6 deliverables and acceptance tests

**Deliverables (build order):**
1. `Config.mqh` additions: enums and structs of section 6.10 (the extended `SHB_Forecast` replaces the Part 1 placeholder)
2. `Calibrator.mqh` and `ParamLibrary.mqh` additions (section 6.12) and `Docs/ParameterRegister.md` update
3. `AnalogStats.mqh` (samples, first-passage tracking, query, shrinkage, back-off, persistence)
4. Part 4 hook: registration of CONFIRMED setups (replay and live) with `AnalogStats`
5. `Forecast/StopPlanner.mqh`, `Forecast/TargetPlanner.mqh`, `Forecast/EntryPlanner.mqh`, `Forecast/LotSizer.mqh`
6. `Forecast/PlanAudit.mqh` and the calibration report
7. `ForecastEngine.mqh` (facade, gates, reasons) and Controller integration (decision-cycle step 6): ask for the best CONFIRMED setup every closed M5 bar; log the forecast or the reject reason

**Acceptance tests (all must pass):**
1. Compiles with 0 errors and 0 warnings; only the two inputs of section L; no chart objects; Part 6 never sends or modifies an order.
2. **Stop:** buffer composition (zone penetration or fallback, plus spread); rounded outward; never moved inward; pushed outward to the stops level and re-checked; `STOP_TOO_WIDE` and `STOP_TOO_TIGHT` fire at the limits; buys and sells mirror exactly.
3. **Obstacles:** correct kinds, HARD/SOFT classification and approach gaps on constructed charts; sorted by distance; Fibonacci levels from the correct prior leg; `MIDRANGE` only for RANGE phases.
4. **TP rule:** the first obstacle offering at least `RRMin` becomes TP; a hard obstacle closer than that rejects with `HARD_OBSTACLE`; a soft one is skipped; open air gives `CAP_ONLY` or `NO_TARGET`.
5. **Reach cap:** the take profit is capped by the analog quantile; `tpCapped` is set; `NOT_REACHABLE` when the cap is below `RRMin x S`.
6. **Analog first-passage:** on a constructed sample set the query reproduces `pEmp` by hand; grid rounding is conservative (D up, S down); a same-bar tie counts as adverse first; pending samples are never used.
7. **Shrinkage and back-off:** the formula reproduces `p = 0.510` in the worked example; the query falls back L1, L2, L3, L4 as `n` drops below 30; `coldStart` is set accordingly.
8. **Cold start:** confidence must exceed the effective threshold by `ColdStartAdd`; risk is halved; the EV check uses the no-edge prior plus `PriorEdge`.
9. **EV gate:** the worked example passes at `pEmp = 0.55` and is rejected `EV_LOW` at `pEmp = 0.45`.
10. **Entry style:** the table of section 6.5 holds for every combination; a limit price too close to the market (inside the stops level) is not used; `CHASING` fires correctly; limit expiry, `cancelLevel` and `retestHeld` handling are present in the record.
11. **Duration:** the 75th percentile from analogs; the fallback formula below 10 reached samples; clamps; `progressLevel` and `timeStopBars` correct.
12. **Lot size:** the worked example gives 0.32 lots; `OrderCalcProfit` is used with the fallback formula tested; rounding down; `HB_RISK_MAX_PCT` is never exceeded for any tier, multiplier or cold-start combination; the minimum-lot rule works; there is never a partial close.
13. **Rejections are coded** and reported; a rejected setup stays CONFIRMED and is asked again next bar (Part 4).
14. **Replay samples:** historical setups are registered as samples but never executable; samples finalize only after `AnalogWindowBars` closed bars; no duplicates after a restart; samples survive persistence.
15. **No look-ahead and determinism:** the same history gives the same samples and the same plans in live bar-by-bar operation and in replay.
16. **Plan audit and calibration report:** plans are tracked without look-ahead; `forecast_audit_<symbol>.csv` is written; the report prints predicted-odds buckets against observed results at the end of a tester run.
17. The forecast record is complete and the reasons text is generated for every accepted plan.
18. Different instruments (EURUSD, XAUUSD, an index) produce different stop, target and duration values (in price) from the same logic, with sensible values in legs; no errors.
19. Strategy Tester (real ticks) runs multi-month without errors and prints the reject-reason funnel and the calibration report.

---

## 6.16 Open items for Part 6

- OPEN-20: `approachGap` is a simple rule (1.5 x spread or a quarter zone thickness). A measured version (how far short of a zone price typically turns) can be added to the zone memory after testing.
- OPEN-21: Commission and swap are not in the expected value. If the broker charges commission, include it in the cost (the spread-aware odds already include the spread).
- OPEN-22: `RRMin` 1.2, `EVMin` 0.10 R, the 65% reach share and `PriorEdge` 0.05 are J baselines; the forecast calibration report and Part 10 testing decide whether to tighten them.
- OPEN-23: Whether analog samples should be weighted by recency (for example a half-life of 500 samples). Currently all stored samples count equally.
- OPEN-24: Whether setups held back by caution (shadow trades) should also feed the analog statistics. Currently only CONFIRMED setups do, so the statistics describe the setups HuBot would actually take.

---

# PART 7: Execution, Risk Manager and Trade Management

**Status:** defined in v0.12 | **Builds:** `CHB_OrderExecutor`, `CHB_VirtualBroker`, `CHB_RiskManager`, `CHB_TradeManager`, `CHB_TradeLedger`, `CHB_MarketClock` | **Depends on:** Parts 1 to 6 (this Part replaces the Part 4 stub for `GetAccountCaution` and consumes the Part 6 `SHB_Forecast`)

**Builder rule for this Part:** build execution, risk control and trade management only. Do **not** change the strategy rules of Parts 2 to 6. This is the only Part that may send, modify, close or cancel orders, and **only `CHB_OrderExecutor` may talk to `CTrade`**. Only the two inputs of section L exist (no other input), and no chart drawings.

**What this Part does in one sentence:** it turns an accepted plan into a protected trade (stop and take profit on the server), keeps the account safe with a few absolute locks and a graduated caution ladder, and manages the open trade the way a patient human trader would, admitting early when the idea is wrong.

---

## 7.0 Part 7 decisions (locked)

| # | Topic | Decision |
|---|---|---|
| D71 | Two brokers, one interface | `CHB_IBroker` is implemented by the **real** `CHB_OrderExecutor` and by a **paper** `CHB_VirtualBroker`. `InpAllowTrading = false` runs the full chain on the paper broker (no real order is ever sent), so signal-only mode produces complete trades, results and statistics; `InpAllowTrading = true` sends real orders (D81) |
| D72 | One path to orders | Only `CHB_OrderExecutor` sends orders. Stop loss and take profit are **always sent to the server** with the order. Every send is idempotent (no duplicate trades) and every failure is classified |
| D73 | One trade at a time | One active trade (position or pending order) per symbol. A setup in the opposite direction while a trade is active is ignored (default) |
| D74 | Locks | The hard locks of Part 4 section 4.7.1 are implemented exactly, plus an **emergency stop** at 15% drawdown that closes all HuBot positions. The drawdown halt is a shared flag file that every HuBot instance obeys. All money locks are bypassed when `InpDisableRiskManagement = true` (D82); `SYSTEM` is never bypassed |
| D75 | Caution ladder | The account caution of Part 1 section L is computed from account-wide HuBot trade history and returned to Part 4 through `GetAccountCaution`. When `InpDisableRiskManagement = true` it always returns 0 / 1.0 — the ladder (including the 3-loss probation) is bypassed (D82) |
| D76 | Management | Invalidation exit, time stop, maximum hold, break-even, structure trailing and pre-closure exit. **The stop only ever moves in the trade's favor; the take profit is never moved**. Extended by Part 8 (three trail profiles and the profit floors) |
| D77 | Closures | Gaps are avoided using the symbol's own session data: no new entry shortly before a long market closure, and flat shortly before it |
| D78 | Restart safety | Open positions and pending orders are re-adopted after any restart with their plans; locks, counters and the ledger are restored |
| D79 | Records | Every order, fill, modification and close is recorded, with execution quality (slippage, spread, latency) and an exit-reason report |
| D80 | Real accounts | **No restriction (D83):** the same build trades on demo and on real accounts from the beginning. The only switch is `InpAllowTrading` (false = paper broker, true = real orders). No compile-time allowance exists anymore |

---

## 7.1 Brokers: real and paper (D71)

### 7.1.1 Interface (exact)
```cpp
enum ENUM_HB_EXIT_REASON { HB_XR_TP = 0, HB_XR_SL, HB_XR_SL_BREAKEVEN, HB_XR_SL_TRAIL, HB_XR_INVALIDATED,
                           HB_XR_TIME_STOP, HB_XR_MAX_HOLD, HB_XR_CLOSURE, HB_XR_EMERGENCY, HB_XR_MANUAL,
                           HB_XR_CANCEL_EXPIRED, HB_XR_CANCEL_INVALIDATED, HB_XR_CANCEL_TARGET_FIRST,
                           HB_XR_CANCEL_CLOSURE, HB_XR_UNKNOWN };

enum ENUM_HB_TRADE_KIND { HB_TK_PENDING = 0, HB_TK_POSITION };

struct SHB_TradeState
{
   ulong    ticket;                  // hedging: a position keeps the ticket of the order that opened it
   ENUM_HB_TRADE_KIND kind;
   int      setupId;
   int      direction;
   SHB_Forecast plan;                // the accepted forecast (entry, sl, tp, lots, durations...)
   double   lots;
   double   entryActual;             // fill price (or the limit price while pending)
   double   slCurrent;
   double   tp;
   datetime sentTime, fillTime;
   int      barsSinceFill;           // closed M5 bars
   bool     beDone;
   double   trailLevel;              // last trailing stop set (0 = none)
   double   mfeR, maeR;              // best / worst excursion in R so far
   double   riskMoney;               // money at risk at the original stop
   datetime lastModBar;              // bar time of the last stop modification
   bool     adopted;                 // re-adopted after a restart without a saved plan
   bool     paper;                   // true if held by the paper broker
   ENUM_HB_TRAIL_PROFILE trailProfile; // Part 8: chosen at fill, locked for the trade
};

class CHB_IBroker
{
public:
   virtual bool Submit(const SHB_Forecast &f, ulong &ticket, string &error) = 0;      // market or limit per f.entryType
   virtual bool ModifySL(const ulong ticket, const double newSl, string &error) = 0;
   virtual bool ClosePosition(const ulong ticket, const ENUM_HB_EXIT_REASON why, string &error) = 0;
   virtual bool CancelPending(const ulong ticket, const ENUM_HB_EXIT_REASON why, string &error) = 0;
   virtual int  Trades(SHB_TradeState &out[]) = 0;                                      // all HuBot trades on this symbol
   virtual void OnNewBar() = 0;                                                         // M5 close hook
};
```

### 7.1.2 Which broker is used
- `InpAllowTrading = true`: `CHB_OrderExecutor` — on a **demo or a real account alike, from the start, with no other allowance or later switch** (D83).
- `InpAllowTrading = false` (default): `CHB_VirtualBroker`, and the log states clearly "PAPER TRADING (no orders are sent)".
- The Strategy Tester uses `CHB_OrderExecutor` when `InpAllowTrading = true` (the tester simulates the broker), otherwise the paper broker.

### 7.1.3 Paper broker rules (`CHB_VirtualBroker`)
Paper trading follows the same rules, in a conservative way, so signal-only results mean something:
- **Market order:** filled at the plan's entry price at once.
- **Limit order:** filled when a closed M5 bar's low reaches the limit (buy) or its high reaches it (sell); a pending order is counted as filled only from that bar on.
- **Exits** are evaluated on each closed M5 bar using the bar's high and low and the recorded spread: a buy's stop triggers if `low <= sl`, its take profit if `high >= tp`; a sell's stop triggers if `high + spread >= sl`, its take profit if `low + spread <= tp`. **If both stop and target are touched in the same bar, the stop counts first.**
- Money results use `OrderCalcProfit` with the fill and exit prices. Swap and commission are ignored (documented).
- **Virtual account:** starts from the real equity at the first start, adds closed paper results and the floating result at each bar close. The hard locks and the caution ladder use this virtual equity in paper mode, so they behave exactly as in live trading.
- Everything else (management, records, reports) runs through the same code as the real broker.

---

## 7.2 Order execution (`CHB_OrderExecutor`) (D72)

### 7.2.1 Flow
`Controller` (every closed M5 bar): manage existing trades first; then, if no trade is active on the symbol and no hard lock applies (no money lock at all when `InpDisableRiskManagement = true`, D82), take `GetBestConfirmed()`, ask Part 6 for a forecast, and if tradable call `Submit`. On success call `ReversalSM.MarkActive(setupId, ticket)`.

### 7.2.2 Pre-flight checks (all must pass, in this order)

**Bypass (D82):** when `InpDisableRiskManagement = true`, check 3, the 50%-of-free-margin policy of check 6 and check 9 (`CLOSURE_WINDOW`) are skipped. The physical parts of checks 2, 6 and 8 (hedging account, trading allowed, market open, quotes, volume limits, actual free margin, stops and freeze levels) always apply — the broker can still reject an order.

| # | Check | Failure result |
|---|---|---|
| 1 | Mode and broker choice (section 7.1.2) | paper broker used |
| 2 | Account is hedging (Part 1), terminal and account trading allowed, symbol trade mode allows the direction, market open, quotes valid | `SYSTEM` lock, no order |
| 3 | **Hard locks** (section 7.3.1), including the halt flag file | no order |
| 4 | No existing HuBot position or pending order on this symbol; no order already sent for this `setupId` (comment lookup) | no order |
| 5 | Forecast fresh: built on the current bar and still tradable with the current ask/bid | ask Part 6 again next bar |
| 6 | Volume valid (min, max, step) and margin check (`OrderCalcMargin`, at most 50% of free margin) | no order |
| 7 | Spread now still within the Part 6 limits (at most 12% of the stop distance and within the symbol's spread percentile limit) | wait for the next bar |
| 8 | Stops level and freeze level respected for SL, TP and a limit price | adjust outward per Part 6 or skip |
| 9 | Closure window (section 7.5): no new entry shortly before a long closure | no order |

### 7.2.3 Sending
- `CTrade` with the HuBot **magic number**, comment `HB:<setupId>`, **SL and TP in the request**.
- **Deviation (slippage) limit:** `max( DeviationFracOfStop x stop distance , 3 x spread )` converted to points, so a fill far from the plan is refused by the broker.
- **Filling mode:** choose from `SYMBOL_FILLING_MODE`: FOK if allowed, else IOC, else RETURN (avoids partial fills where the broker allows). Pending orders use the mode the symbol supports.
- **Limit order:** `BUY_LIMIT` / `SELL_LIMIT` at the plan price. Server-side expiry (`ORDER_TIME_SPECIFIED`, now + `expiryBars` x 5 minutes) when the symbol supports it; **HuBot always also cancels expired orders itself** (timer), so it works on every broker.
- After the order is accepted, read back the ticket; after a fill, **verify that SL and TP exist on the position**. If either is missing, set them immediately; if that fails, close the position at once (a position without a stop is never kept).

### 7.2.4 Errors and retries
| Class | Return codes (examples) | Action |
|---|---|---|
| Transient | requote, price changed, price off, timeout, connection lost, too many requests | Up to `MaxRetries` (3) with growing waits (250, 500, 1000 ms). Before **each** retry: re-check for an existing order/position with the comment `HB:<setupId>` (a timeout may have succeeded); refresh prices; if price moved more than the deviation limit, abort and ask Part 6 again next bar |
| Stops | invalid stops | Recompute with the stops level once; retry once; else skip |
| Fill mode | invalid fill | Switch to the next supported filling mode once |
| Permanent | no money, invalid volume, market closed, trade disabled, rejected | No retry. Log. `ExecCooldownBars` (3 M5 bars) before the same setup is tried again |

Every failure is logged with the return code and its class. **A single setup can never produce two trades.**

### 7.2.5 Modify, close, cancel
- `ModifySL`: only allowed if the new stop is **better** than the current one (higher for a buy, lower for a sell), respects the stops level and the freeze level, and has not been modified on the same bar. Otherwise it is refused (never widened). The take profit is never modified.
- `ClosePosition` and `CancelPending`: with the retry rules above; if the market is closed or the position is inside the freeze level, retry on the following bars and log.
- All modifications and closures carry an `ENUM_HB_EXIT_REASON`.

### 7.2.6 Trade events (`OnTradeTransaction`)
Detect fills (deal entry in), closes (deal entry out, with the deal reason: stop, take profit, stop-out, expert, client), and balance operations. For each close build an `SHB_TradeRecord` (section 7.6), classify the exit reason (a server stop after break-even or trailing is `SL_BREAKEVEN` or `SL_TRAIL`), compute `resultR = profit / riskMoney`, call `ReversalSM.MarkClosed(setupId, resultR, reason)` and update the ledger and the risk manager.

### 7.2.7 One trade at a time (D73)
While a HuBot trade (position or pending order) exists on the symbol, no new order is sent. A CONFIRMED setup in the opposite direction is flagged `oppositeToActive` by Part 4 and **ignored** by default. (If the active trade's own setup becomes invalid, section 7.4 closes it first.)

---

## 7.3 Risk manager (`CHB_RiskManager`) (D74, D75)

### 7.3.1 Hard locks (no new orders; open trades keep being managed)

**Bypass (D82):** when `InpDisableRiskManagement = true` none of the money locks below (`DAILY`, `DRAWDOWN`, `EMERGENCY`, `OPEN_RISK`, `MARGIN`, `CLOSURE_WINDOW`) blocks a new order: the halt flag file is neither written nor obeyed, the emergency close-all does not fire, and `CheckNewOrder` runs only the `SYSTEM` checks. Every bypassed block logs a **WARNING** at the moment it would have fired. `SYSTEM` (including the kill switch) is never bypassed, and open trades keep being managed normally.

| Lock | Rule | Ends |
|---|---|---|
| `DAILY` | Equity down 3% from the day-start equity (floating result included) | Next server day |
| `DRAWDOWN` | Equity 10% below peak equity | **Manual reset only:** delete `MQL5/Files/HuBot/halt_<account>.flag` |
| `EMERGENCY` | Equity 15% below peak equity | Same as `DRAWDOWN`, **and all HuBot positions and pending orders on the account are closed and cancelled immediately** |
| `OPEN_RISK` | Total open risk of all HuBot trades on the account plus the new trade would exceed 1.5% of equity | When open risk falls |
| `MARGIN` | The new order would use more than 50% of free margin | When margin frees up |
| `SYSTEM` | Wrong account type, trading disabled, market closed, history not ready, no valid price, kill switch | When the condition clears |
| `CLOSURE_WINDOW` | Shortly before a long closure (section 7.5) | After the closure |

The minimum-lot rule (a trade is skipped if the minimum lot risks more than 2x the intended risk) is enforced in Part 6 and checked again here.

**Peak and day-start equity** are tracked from **trading results only**: deposits and withdrawals (balance deals) adjust the peak and the day-start by the same amount, so a deposit does not create a false peak and a withdrawal does not create a false drawdown.

**Halt flag file:** `halt_<account>.flag` (reason, time, equity, peak) is written by the instance that triggers `DRAWDOWN` or `EMERGENCY`. Every HuBot instance on the terminal checks for the file at most every 10 seconds and on every start. The lock is therefore **account-wide** and survives restarts. In paper mode the same file name with a `paper_` prefix is used.

**Open risk** = for every HuBot position, `lots x loss per lot at the current stop` (zero once the stop is at or beyond break-even) plus pending orders at their stop; across all instances (magic numbers from `HB_MAGIC_BASE` to `HB_MAGIC_BASE + 9999`).

### 7.3.2 Account caution ladder (graduated, never a lock) (D75)
`GetAccountCaution(SHB_Caution &out)` returns the combined effect of every active step (J baselines, also listed in Part 1 section L). When `InpDisableRiskManagement = true` it always returns `thresholdAdd = 0` and `riskMult = 1.0`: the whole ladder — including the 2-loss step and the 3-loss probation — is bypassed (D82):

| Step | Condition | riskMult | thresholdAdd |
|---|---|---|---|
| Daily loss | day result at or below -1.5% | x0.50 | 0 |
| Drawdown 1 | drawdown from peak at or above 4% | x0.75 | +3 |
| Drawdown 2 | drawdown from peak at or above 7% | x0.50 | +8 |
| Losing streak 2 | 2 consecutive losing trades | x0.75 | +5 |
| Probation | 3 or more consecutive losing trades | x0.50 | +8 |

**Combining:** `riskMult` = product of active steps (floor 0.25); `thresholdAdd` = sum of active steps, at most `MaxAccountThresholdAdd` (12). The result goes into the Part 4 caution ledger.

**Definitions:** a trade is a **loss** if `resultR < -LossThresholdR` and a **win** if `resultR > +LossThresholdR` (`LossThresholdR` 0.25); anything in between is neutral and neither extends nor resets the streak. A win resets the streak. **Probation ends** after one win or after 6 hours since the last loss, whichever comes first. The streak is counted over HuBot's closed trades on the whole account (ledger below), so it survives restarts and covers all instances.

### 7.3.3 `CHB_TradeLedger`
Closed trades are read from the account's deal history for HuBot's magic range (and, in paper mode, from the virtual ledger). Per trade: position id, symbol, direction, open and close time, profit, **risk money at open** (stored in a terminal global variable `HB_R_<positionId>` at fill time) and `resultR`. The ledger feeds the streak, the daily result and all reports.

### 7.3.4 Kill switch
`CHB_RiskManager::KillSwitch(on)` is an internal flag set on unrecoverable errors (for example repeated failure to set a stop after a fill). It acts as a `SYSTEM` lock and is logged loudly.

---

## 7.4 Trade management (`CHB_TradeManager`) (D76)

Runs on every closed M5 bar, for every open position and pending order of the symbol, **in this order** (the first action that applies ends the bar's processing for that trade):

### 7.4.1 Pending orders
Cancel when any of these is true: it has expired (`expiryBars`); its setup is no longer valid (`IsStillValid` false); a closed bar traded through `cancelLevel` (the take profit) before the fill (the move happened without us); a long closure is near.

### 7.4.2 Open positions
1. **Invalidation exit:** if `ReversalSM.IsStillValid(setupId)` is false (a close beyond `candidateExtreme` plus the buffer, a broken anchor, a failed retest, an M15 CHoCH against), **close at market** (`INVALIDATED`). This is the "admit being wrong" rule; it usually exits before the stop is reached.
2. **Time stop:** when `barsSinceFill >= timeStopBars` and no closed M5 bar has traded beyond `progressLevel`, **close at market** (`TIME_STOP`): the forecast was wrong.
3. **Maximum hold:** when `barsSinceFill >= MaxHoldBars` (= `AnalogWindowBars`, 144), close at market (`MAX_HOLD`); beyond that the analog evidence no longer describes the trade.
4. **Pre-closure exit:** `FlatBeforeClosureMinutes` before a long closure, close at market (`CLOSURE`).
5. **Break-even:** once, when **either** (a) a confirmed Part 2 M5 minor-layer swing in the trade's favor has formed after the fill with price at least `BEMinLegs x L15` beyond the entry (a "structure step"), **or** (b) a closed bar closes beyond `progressLevel`. Move the stop to `entry + BEOffset` (sell: minus) with `BEOffset = spread + 0.10 x ZoneThicknessRef(M5)`, if the stops level allows (otherwise try next bar).
6. **Structure trailing** (only after break-even): candidates are confirmed M5 minor swing lows (for a buy) formed after the fill and confirmed M15 main swing lows above the current stop. New stop = best candidate minus `TrailBuffer`, `TrailBuffer = penFallback(M5) + spread`. Apply only if the new stop is at least `TrailMinStepLegs x L15` (0.10) better than the current one, respects the stops and freeze levels, and the last modification was on an earlier bar. (A sell mirrors.) **Part 8 turns this rule into one of several floors (floor F2) and adds the other floors and the trail profiles — see PART 8.**

The **take profit is never moved. The stop is never widened.** The server-side stop and take profit remain the final protection.

### 7.4.3 Excursion tracking
For every open trade the manager updates `mfeR` and `maeR` on each closed bar (in R, using the original risk). They go into the trade record.

---

## 7.5 Market closures (D77) (`CHB_MarketClock`)

- A **long closure** is any gap in the symbol's trading sessions (`SymbolInfoSessionTrade` for the next days) of at least `LongClosureHours` (12) hours. Forex has the weekend, stock and many index CFDs also have nightly closures, crypto has none.
- **No new entry** within `NoEntryBeforeClosureMinutes` (90) of a long closure (lock `CLOSURE_WINDOW`).
- **Flat** `FlatBeforeClosureMinutes` (10) before it (rule 4 of section 7.4.2).
- If the symbol provides no session data, the rule is skipped and logged once (OPEN-27). Server time (`TimeTradeServer`) is used throughout.
- **News** (decision for OPEN-11): the news wait of Part 4 stays **live only**. `CHB_MarketClock` wraps the MT5 economic calendar: events with high importance for the symbol's base and profit currencies (forex and metals; USD for indexes, energy and unknown cases where the calendar cannot map the symbol, in which case the wait is skipped) within +/-`NewsWindowMinutes` (15). Open positions are **not** closed for news (their stops protect them). The Strategy Tester has no calendar, so tester results are slightly optimistic; the spike wait approximates the effect.

---

## 7.6 Records and reports (D79)

```cpp
struct SHB_TradeRecord
{
   ulong    ticket;  int setupId;  int direction;
   datetime sentTime, fillTime, closeTime;
   double   planEntry, entryActual, sl0, tp, lots, closePrice;
   double   profit, riskMoney, resultR;
   ENUM_HB_EXIT_REASON exitReason;
   int      barsHeld;
   double   mfeR, maeR;
   ENUM_HB_TIER tier;  double confidence;
   ENUM_HB_REVERSAL_CLASS reversalClass;  ENUM_HB_LOC_QUALITY locationQuality;
   double   slippagePoints, spreadAtSend;  int latencyMs;   // execution quality
   ENUM_HB_TRAIL_PROFILE trailProfile;      // Part 8: profile in force when the trade was managed
   bool     paper;
};
```
- **`trades_<symbol>.csv`** (appended): one row per event (`SENT`, `REJECTED` with return code, `FILLED`, `MODIFIED` with reason break-even or trail, `CLOSED` with exit reason, R, MFE, MAE) with all record fields.
- **Execution-quality summary** (Experts log, daily): average slippage in points and in R, average spread at send, average latency, retries and rejections by code.
- **Exit-reason report** (daily and at the end of a tester run): count, average R and share of trades per exit reason, and by tier, reversal class and location quality, so J values can be judged in Part 10.

---

## 7.7 Restart safety and state (D78)

- At `OnInit`, `AdoptTrades()` finds HuBot positions and pending orders (magic number, this symbol), matches them to saved `SHB_TradeState` plans by ticket (stored by `StateStore`), and resumes management. Trades without a saved plan are **adopted as orphans** (`adopted = true`): they keep their server stop and take profit, no time stop or invalidation exit applies (no setup context), break-even and trailing still apply from the position's own entry, and a WARNING is logged.
- Saved: trade states, risk counters, day-start equity, halt status (flag file), ledger cursor, paper-broker state and virtual equity. Restored automatically; in the Strategy Tester nothing is restored.
- On every start the manager runs a full reconcile: positions and orders that the plan expects but the broker does not have are recorded as closed from deal history.

---

## 7.8 Decision-cycle integration (final form)

Per closed M5 bar: (1) update data, structure, candles, indicators, state machine (Parts 2 to 5); (2) `RiskManager.OnBar()` (equity, locks, ladder); (3) `TradeManager.OnNewBar()` for existing trades; (4) if no active trade and no lock: best confirmed setup, `ForecastEngine.Build`, `Submit`, `MarkActive`; (5) log. `OnTick` runs only the cheap safety path (equity locks, emergency stop, halt-file check every 10 s). `OnTimer` (1 s): pending-order expiry, connection and trading-allowed checks, periodic state save. `OnTradeTransaction` handles section 7.2.6.

---

## 7.9 Interfaces (exact)

```cpp
class CHB_RiskManager
{
public:
   bool Init(CHB_InstrumentProfile *profile, CHB_ParamLibrary *lib, CHB_TradeLedger *ledger, CHB_Logger *log);
   void OnTick();                       // equity locks, emergency stop, halt-file check (throttled)
   void OnBar();                        // day rollover, ladder, peak/day-start bookkeeping
   void OnTimer();
   bool IsLocked(ENUM_HB_LOCK &which, string &reason, datetime &endsAt);
   bool CheckNewOrder(const SHB_Forecast &f, string &reason);      // open risk, margin, locks
   void GetAccountCaution(SHB_Caution &out);                       // Part 4 interface
   double OpenRiskPct();
   void OnTradeClosed(const SHB_TradeRecord &r);
   void OnBalanceOperation(const double amount);
   void KillSwitch(const bool on, const string why);
   bool SaveState(const int fileHandle);
   bool LoadState(const int fileHandle);
};

enum ENUM_HB_LOCK { HB_LOCK_NONE = 0, HB_LOCK_DAILY, HB_LOCK_DRAWDOWN, HB_LOCK_EMERGENCY, HB_LOCK_OPEN_RISK,
                    HB_LOCK_MARGIN, HB_LOCK_SYSTEM, HB_LOCK_CLOSURE_WINDOW };

class CHB_TradeManager
{
public:
   bool Init(CHB_IBroker *broker, CHB_StructureEngine *structure, CHB_ReversalSM *sm,
             CHB_RiskManager *risk, CHB_MarketClock *clock, CHB_ParamLibrary *lib,
             CHB_Calibrator *cal, CHB_DataManager *data, CHB_Logger *log);
   void OnNewBar();                     // closed M5 bar
   void OnTradeEvent(const SHB_TradeRecord &r);
   bool AdoptTrades();
};
```
The two brokers, the ledger and the clock implement `CHB_IBroker`, ledger access (`CHB_TradeLedger`: `Closed(from, to, out[])`, `ConsecutiveLosses()`, `DayResultPct()`) and clock access (`CHB_MarketClock`: `NextLongClosure(&start, &end)`, `NewsWait(&until)`) respectively.

---

## 7.10 ParamLibrary and constants additions

Add to `Config.mqh`: `#define HB_EMERGENCY_DRAWDOWN_PCT 15.0`. All other values below go into `ParamLibrary` (same for every class in this baseline):

| Parameter | Value | Tag |
|---|---|---|
| MaxRetries; waits | 3; 250, 500, 1000 ms | J |
| DeviationFracOfStop; minimum deviation | 0.10; 3 x spread | J |
| ExecCooldownBars (M5) | 3 | J |
| Filling-mode preference | FOK, then IOC, then RETURN | S |
| BEMinLegs; BEOffset | 0.30; `spread + 0.10 x ZoneThicknessRef(M5)` | J |
| TrailMinStepLegs; TrailBuffer | 0.10; `penFallback(M5) + spread` | J |
| MaxHoldBars | 144 (= AnalogWindowBars) | J |
| LongClosureHours; NoEntryBeforeClosureMinutes; FlatBeforeClosureMinutes | 12; 90; 10 | J |
| LossThresholdR | 0.25 | J |
| MaxAccountThresholdAdd; probation length | 12; 6 hours | J |
| Halt-file check interval | 10 s | J |
| Lock and ladder percentages | as in sections 7.3.1 and 7.3.2 | J |
| EMERGENCY drawdown | 15% | J |

---

## 7.11 Worked examples (acceptance targets)

**A. A trade from order to exit (EURUSD-like, the Part 6 example).** BUY MARKET 0.32 lots at 1.08650, SL 1.08432, TP 1.08913, `durationBars = 22`, `progressLevel = 1.087815`, spread 0.00008, `ZoneThicknessRef(M5) = 0.00005`, `L15 = 0.0030`, `penFallback(M5) = 0.00030`.
- Bar 7: a closed M5 bar closes at 1.08790, beyond `progressLevel`: **break-even**. `BEOffset = 0.00008 + 0.1 x 0.00005 = 0.000085`; new stop 1.086585, rounded to 1.08659. Risk is now zero.
- Bar 11: a confirmed M5 minor swing low at 1.08740 appears above the stop. `TrailBuffer = 0.00030 + 0.00008 = 0.00038`; candidate stop 1.08702. It is `1.08702 - 1.08659 = 0.00043 >= 0.10 x L15 = 0.0003` better: **trail** to 1.08702.
- Bar 15: price reaches 1.08913: take profit fills. `resultR = 0.00263 / 0.00218 = +1.21`, exit `TP`; the streak is reset by a win (`resultR > 0.25`).

**B. Time stop.** The same trade but price drifts between 1.0858 and 1.0868 and no bar closes beyond 1.087815 by bar 22: **close at market** at bar 22 (`TIME_STOP`), small result near zero R.

**C. Ladder and locks** (with `InpDisableRiskManagement = false`). Equity 10,000 at day start. Equity falls to 9,850 (-1.5%): risk multiplier x0.50 for new trades. Equity 9,700 (-3.0%): `DAILY` lock, no new orders until the next server day. Three losing trades in a row (R below -0.25 each): probation, x0.50 and +8 on the confirm threshold until one win or 6 hours. A drawdown to 9,000 from a peak of 10,000: `DRAWDOWN` lock and the halt file; 8,500 from the peak: `EMERGENCY`, all HuBot positions closed.

**D. A deposit.** A 2,000 deposit during the day: peak and day-start equity are raised by 2,000, so no false peak is created and the drawdown measure is unchanged.

---

## 7.12 Part 7 deliverables and acceptance tests

**Deliverables (build order):**
1. `Config.mqh` additions: enums and structs of sections 7.1, 7.3, 7.6; `HB_EMERGENCY_DRAWDOWN_PCT`
2. `ParamLibrary.mqh` additions (section 7.10) and `Docs/ParameterRegister.md` update
3. `Broker.mqh` (`CHB_IBroker`)
4. `TradeLedger.mqh`
5. `MarketClock.mqh` (closure windows from session data; news-calendar wrapper)
6. `RiskManager.mqh` (locks, halt file, emergency stop, caution ladder, open risk, margin)
7. `OrderExecutor.mqh` (real broker: pre-flight, sending, retries, verification, events)
8. `VirtualBroker.mqh` (paper broker and virtual account)
9. `TradeManager.mqh` (pending and position management)
10. `StateStore.mqh` extension (trade states, counters, paper state); Controller integration; CSVs and reports

**Acceptance tests (all must pass):**
1. Compiles with 0 errors and 0 warnings; only the two inputs of section L; no chart objects.
2. `CTrade` and every order function appear **only** in `OrderExecutor`; no other module can send an order.
3. **Signal-only** (`InpAllowTrading = false`, the default) sends no order; the paper broker produces fills, exits, records and results; the log states "PAPER TRADING". With `InpAllowTrading = true` the same build sends orders on a demo account **and** on a real account with no other switch (D83).
4. **Pre-flight:** every check of section 7.2.2 blocks correctly (table-driven), in the stated order and with the stated result.
5. **Server-side protection:** every order carries SL and TP; a position found without them gets them immediately, or is closed if that fails.
6. **Filling mode** selection follows the symbol's flags; pending orders use a supported mode.
7. **Retries:** each return-code class behaves as in section 7.2.4; a simulated timeout followed by a successful retry never creates a second trade; permanent errors do not retry and start the cool-down.
8. **Deviation limit:** a fill beyond the limit is refused; slippage is recorded.
9. **Pending orders:** expiry (server-side and self-managed), cancel on invalidation, cancel when the take profit is traded through before the fill, cancel before a long closure.
10. **One trade at a time:** while a trade is active no second order is sent; an opposite setup is ignored and flagged.
11. **Locks:** `DAILY`, `DRAWDOWN`, `EMERGENCY`, `OPEN_RISK`, `MARGIN`, `SYSTEM` and `CLOSURE_WINDOW` trigger at their thresholds, block **only new orders**, and end as specified; the halt flag file is shared by instances, survives restarts and is cleared only by deleting it. This behavior applies when `InpDisableRiskManagement = false`; when it is true none of the money locks blocks (D82, see test 24).
12. **Emergency stop:** at 15% drawdown all HuBot positions are closed and pending orders cancelled, and the halt flag is written.
13. **Balance operations:** a deposit or withdrawal does not create a false peak or a false drawdown (Example D).
14. **Caution ladder:** the table of section 7.3.2 reproduces for every step and combination, including the floor and cap, neutral trades, the win reset and the 6-hour probation end; `GetAccountCaution` replaces the Part 4 stub and Part 4 Examples still reproduce.
15. **Management rules:** invalidation exit, time stop, maximum hold, break-even (both triggers), trailing (forward only, minimum step, stops and freeze levels, once per bar), and the guarantees that the take profit never moves and the stop never widens. Example A and Example B reproduce.
16. **Closure rule:** no entry within 90 minutes of a long closure and flat 10 minutes before it, from the symbol's own session data; skipped with one log line when no session data exist.
17. **News wait** is live only; skipped with one log line in the Strategy Tester; open positions are not closed for news.
18. **Restart:** positions and pending orders are re-adopted with their plans; an orphan is adopted with the stated limits and a warning; locks, counters, ledger and paper state are restored; no duplicate management.
19. **Trade events:** fills and closes are recorded, exit reasons classified (including server stops after break-even or trailing), `MarkClosed` is called with the correct `resultR`, and risk counters update.
20. **Records and reports:** `trades_<symbol>.csv` has all events; the execution-quality summary and the exit-reason report are produced.
21. **Paper broker rules:** spread-aware exits, stop-first in a same-bar tie, limit fills from the next bar, virtual equity feeding the locks and the ladder.
22. **Strategy Tester** (real ticks, trade mode) runs multi-month without errors. A paper-mode run of the same period gives a similar number of trades, and differences are explained by slippage and execution order.
23. **End-to-end:** a one-week signal-only run on a demo account shows the full chain (map, candles, setups, indicators, forecast, paper trade, management, records) in the logs with no errors.
24. **Risk bypass (D82):** with `InpDisableRiskManagement = true`, a losing day, a 3-loss streak, a 10% drawdown and the moments before a long closure do **not** stop the next forecast order; `GetAccountCaution` returns 0 / 1.0; the halt flag is neither written nor obeyed and the emergency close-all does not fire; each bypassed block logs a WARNING; `SYSTEM` checks still block; open-trade management (SL/TP, invalidation, time stop, break-even, trailing) behaves identically with the input true or false. With the input false every block behaves exactly as specified.
25. **Two inputs only (D17):** the Inputs tab shows exactly `InpAllowTrading` and `InpDisableRiskManagement`, both defaulting to false; toggling either changes only its documented effect and nothing else in the logs or behavior.

---

## 7.13 Open items for Part 7

- OPEN-25: Whether trailing helps at all and which profile pays (A/B/C versus no trail); decide by an ablation run in Part 10 (now carried by OPEN-31).
- OPEN-26: The time stop closes the trade. A softer alternative (tighten to break-even when in profit) can be tested in Part 10.
- OPEN-27: Session data quality per broker and symbol for the closure rule; the 12-hour definition of a long closure is a J baseline.
- OPEN-28: All Part 7 numbers (locks, ladder, emergency stop, management values) are J baselines, validated in Part 10 (this finalizes the numbers of OPEN-14 as baselines).
- OPEN-29: Calendar mapping for non-forex symbols (indexes, energy, stocks) is approximate; the news wait is live only.
- OPEN-30: Commission is not in `resultR` unless the broker reports it in the deal profit; check in Part 10 with the real account type.

---

# PART 8: Trail Stop and Profit Capture (the three trail profiles)

**Status:** defined in v0.15 | **Builds:** `CHB_TrailManager` (new) and its integration into `CHB_TradeManager` | **Depends on:** Parts 1 to 7 (Part 7 supplies `SHB_TradeState`, the broker and the apply rules; Part 2 supplies the M30 phase; Part 5's Calibrator supplies the Efficiency-Ratio rank)

**Builder rule for this Part:** build only the trail and profit-capture logic. Do **not** change the strategy of Parts 2 to 6, do not touch the take profit (it is never moved, D64), and do not send, modify or close any order yourself — `CHB_TrailManager` only *computes* a stop price; `CHB_TradeManager` applies it with the existing rules (forward only, minimum step, once per bar, through the broker). Only the two inputs of section L exist. No chart drawings.

**What this Part does in one sentence:** HuBot no longer trails with one fixed method — it picks one of three trail profiles that fit the market it is in (calm trend, choppy trend, sideways), keeps the trail asleep until the trade is at break-even, and then protects the profit with up to five simple floors that the stop may never fall below.

---

## 8.0 Part 8 decisions (locked)

| # | Topic | Decision |
|---|---|---|
| D84 | Three profiles | Every trade gets one trail profile at fill time: **PATIENT** (calm trend), **GUARDED** (choppy trend / transition / undefined), **NOTRAIL** (sideways range). Chosen from data HuBot already has (M30 phase + M30 Efficiency-Ratio rank), logged, and **locked for the life of the trade** |
| D85 | Sleep until break-even | Before break-even the trail does nothing — the original stop, the invalidation exit and the time stop protect the trade. Break-even gains a third trigger: profit reaches **1.0R** (one full original risk) |
| D86 | Floors, not one trail | After break-even the stop is the **highest of the active floors** (section 8.3). It only ever moves up, by at least the minimum step, at most once per bar — the Part 7 guarantees (D76) stay unchanged |
| D87 | Units | Every floor is expressed in **R** (multiples of the trade's original risk; 1R in price = `plan.stopDist`) or as a share of the distance to the take profit — so the same rules fit every symbol with no fixed pips |
| D88 | Profile NOTRAIL | In a sideways range a trail only gets chopped out (research: a fixed target beats a trail in a range), so NOTRAIL lifts nothing except break-even and the near-target floor. The fixed take profit and the time stop do the rest |
| D89 | One rule set, mirrored | Uptrend and downtrend use the same formulas with the sign flipped — no separate buy/sell rules |
| D90 | Proof by testing | All profile numbers are J baselines, validated in Part 10 with profile on/off runs (extends OPEN-25) |
| D91 | Dashboard | Layout locked (user-approved): one top-left panel in a fixed group order - header line, symbol line, SETTINGS, MARKET, FORECAST (exactly 2 rows), TRADE (exactly 3 rows), EVENTS / ACTION (exactly 2 rows), HISTORY. See K2.3 |
| D92 | Dashboard | Appearance locked to the user's reference picture: solid panel `C'0,43,54'`, text `C'131,148,150'`, separators `C'46,81,90'`, font Segoe UI with headers size 11 and body size 10; only the BUY/SELL words in FORECAST and TRADE plus profit/loss values are colored (green `C'38,166,91'` / red `C'229,72,77'`); everything else stays neutral, the EVENTS / ACTION rows included. See K2.2 |
| D93 | Dashboard | Hard rule: every line stays fully inside the panel - rows are measured with `TextGetSize` and the panel auto-sizes around them, so **no text is ever truncated and no two lines ever overlap**. See K2.1 |
| D94 | Dashboard | The panel is read-only; it shows only HuBot's own trades (magic-number filtered, manual trades never displayed); refresh is at most once per second and only changed text is rewritten. See K2.5 |

---

## 8.1 Choosing the profile (the picker)

Inputs — all already built elsewhere in HuBot:

- **M30 phase** — `CHB_StructureEngine.GetPhase(M30, HB_LAYER_MAIN)` (Part 2).
- **Chop measure** — the rank of the M30 Efficiency Ratio(10) inside this symbol's own ER distribution (the rank function added in Part 5, section 5.4; call it `RankER(M30, er)`. If Part 5 named it differently, use that name). Rank below `ChopThreshold` = choppy.

| M30 phase | ER rank | Profile | Plain meaning |
|---|---|---|---|
| UPTREND or DOWNTREND | >= 0.40 (calm) | **PATIENT (A)** | Clean trend: give the winner room, follow the dips |
| UPTREND or DOWNTREND | < 0.40 (choppy) | **GUARDED (B)** | Trending but rough: follow the dips *and* lock profit faster |
| RANGE | any | **NOTRAIL (C)** | Sideways: do not trail at all |
| TRANSITION or UNDEFINED | any | **GUARDED (B)** | Unclear map: the guarded middle choice |

- Called **once at fill** (`PickProfile()`), written to `SHB_TradeState.trailProfile`, logged as one line (`TRAIL PROFILE BUY ticket 123: PATIENT (M30 UPTREND, ER rank 0.55)`), and **never changed during the trade** (OPEN-33 may revisit this later).
- The symbol class does not change *which* profile is picked; it changes the numbers through the usual Parameter Library class modifiers (baseline: same numbers on every class).

---

## 8.2 When the trail is awake

1. **Asleep (entry -> break-even):** no Part 8 floor exists. The original stop stays until one of the break-even triggers fires:
   - (existing) a confirmed M5 minor structure step in favor, with price at least `BEMinLegs x L15` beyond entry;
   - (existing) a closed bar beyond `progressLevel`;
   - **(new, D85)** profit reaches **1.0R** (favorable move from the fill price >= `plan.stopDist`).
2. **Awake (after break-even):** every closed M5 bar the floors of section 8.3 are computed and the **highest** one becomes the candidate stop; `CHB_TradeManager` applies it with the unchanged rules (forward only, min step `TrailMinStepLegs x L15`, once per bar, stops and freeze levels respected, never widened).

---

## 8.3 The floors (take the highest; each floor is one simple rule)

Notation for a buy (a sell mirrors every sign): `S0 = plan.stopDist` (the original stop distance = 1R in price), `best = entryActual + mfeR x S0` (the best price reached so far), `D = plan.tp - entryActual` (distance to the take profit), `mfe = mfeR x S0` (the best profit so far in price). All inputs already exist in `SHB_TradeState` / `SHB_Forecast`.

| # | Floor | Rule (buy) | Active in |
|---|---|---|---|
| F1 | **Break-even** (existing, one new trigger) | `entryActual + BEOffset` (`BEOffset` as in section 7.4.2 rule 5) once any break-even trigger fires | all profiles |
| F2 | **Dip floor** (the existing structure trail) | last confirmed M5 minor / M15 main swing low in favor minus `TrailBuffer` (the unchanged Part 7 rule 6) | A, B |
| F3 | **Leash floor** (cap the give-back) | once profit >= `LeashActivate` R: `best - Leash x S0` — the winner may never fall more than `Leash` R behind its own best price | A: activate at 1.0R, depth 0.75R; B: activate at 0.75R, depth 0.50R; C: off |
| F4 | **Stair floor** (milestone locks) | the locked level for the current profit from the stair table: A: 2.0R locks 1.0R, 3.0R locks 1.5R; B: 1.5R locks 0.5R, 2.0R locks 1.0R, 3.0R locks 1.5R; C: none | A, B |
| F5 | **Near-target floor** (the profit capture) | if `mfe >= 0.70 x D`: keep at least 60% of the profit so far -> `entryActual + 0.60 x mfe`; if `mfe >= 0.85 x D`: keep at least 75% -> `entryActual + 0.75 x mfe` | all profiles |

- `desiredStop = max(all active floors)` for a buy. If it is not better than the current stop, nothing happens.
- **F5 is the profit capture of this Part:** in the last third of the trip to the target, most of the open profit is locked, so a last-second turn cannot turn a win into a loss. On a standard HuBot trade (reward:risk near 1.2) F5 does most of the work; F3 and F4 mainly matter when the target is far (wide reward:risk).
- Floors use only closed bars and values known at that moment — no look-ahead.

Plain summary of the three profiles:

| Profile | What it does after break-even |
|---|---|
| **A PATIENT** (calm trend) | Follows the dips with room; leash only from 1.0R and only 0.75R deep; stairs start late (2.0R); tightens properly only near the target |
| **B GUARDED** (choppy / unclear) | The same machinery, tighter: leash from 0.75R and only 0.50R deep; stairs start at 1.5R |
| **C NOTRAIL** (sideways) | Lifts nothing except break-even and the near-target floor; waits for the fixed target or the time stop |

---

## 8.4 Data structures and interface (exact)

```cpp
enum ENUM_HB_TRAIL_PROFILE { HB_TRAIL_NONE = 0, HB_TRAIL_PATIENT, HB_TRAIL_GUARDED, HB_TRAIL_NOTRAIL };

// additions to the Part 7 structs (Config.mqh):
//    SHB_TradeState gains:   ENUM_HB_TRAIL_PROFILE trailProfile;   // chosen at fill, locked for the trade
//    SHB_TradeRecord gains:  ENUM_HB_TRAIL_PROFILE trailProfile;   // for the exit-reason report by profile

class CHB_TrailManager
{
public:
   bool Init(CHB_DataManager *data, CHB_InstrumentProfile *profile, CHB_StructureEngine *structure,
             CHB_Calibrator *cal, CHB_ParamLibrary *lib, CHB_Logger *log);
   ENUM_HB_TRAIL_PROFILE PickProfile();                   // once at fill; logs the reason (phase + ER rank)
   double DesiredStop(const SHB_TradeState &t);           // each closed M5 bar after break-even; buy: higher = tighter
   string Describe(const SHB_TradeState &t);              // which floor governs and why, e.g. "floor F5 near-target (0.60 x mfe = 1.08776)"
};
```

**Integration (exact):**

- `CHB_TradeManager` gains `CHB_TrailManager *trail` in `Init`.
- On the fill event (`OnTradeEvent`): `t.trailProfile = trail.PickProfile();` — one log line.
- Rule 5 (break-even) of section 7.4.2 gains the third trigger `mfe >= 1.0R`.
- Rule 6 (structure trailing) of section 7.4.2 is replaced by: `desired = trail.DesiredStop(t)`, then the unchanged apply rules. `Describe()` output is written to the log whenever the stop moves.
- The guarantees are untouched: the stop only moves in favor, the take profit is never moved, there is never a partial close, at most one stop modification per bar.

---

## 8.5 ParamLibrary additions (baseline, with provenance)

| Parameter | Value | Tag |
|---|---|---|
| ChopThreshold (M30 ER rank below = choppy) | 0.40 | J |
| Third break-even trigger (profit >= ... R) | 1.0 | J |
| LeashActivate A / B / C (R) | 1.0 / 0.75 / off | J |
| Leash depth A / B / C (R behind the best price) | 0.75 / 0.50 / off | J |
| Stair table A | 2.0R locks 1.0R; 3.0R locks 1.5R | J |
| Stair table B | 1.5R locks 0.5R; 2.0R locks 1.0R; 3.0R locks 1.5R | J |
| Stair table C | none | J |
| Near-target: share of D reached -> minimum kept share of mfe | >= 0.70 -> 0.60; >= 0.85 -> 0.75 | J |
| Profile choice table (section 8.1) | as listed | J |
| Everything else (`S0`, `best`, `mfe`, `D`, swing floors, `TrailBuffer`, `BEOffset`) | Parts 6 and 7 | T / S |

The same numbers apply to every instrument class in this baseline; class modifiers may be added after Part 10 testing. Add all of it to `Docs/ParameterRegister.md`.

---

## 8.6 Worked example (acceptance target)

The Part 7 Example A trade (BUY 0.32 lots at 1.08650, `S0 = 0.00218`, TP 1.08913, `D = 0.00263`): at fill the M30 phase is UPTREND and the ER rank is 0.55, so the profile is **PATIENT** (logged).

- **Bar 7** (existing): the close 1.08790 is beyond `progressLevel` -> break-even at 1.08659. The trail is now awake.
- **Bar 11** (existing): dip floor = swing low 1.08740 - 0.00038 = 1.08702. Profit at that moment is about 0.6R: F3 is not active yet (needs 1.0R), no stair applies, F5 is not reached (mfe is only ~53% of D) -> **F2 governs** -> stop to 1.08702 (identical to the Part 7 example).
- **Bar 13** (new): price 1.08860, `mfe = 0.00210 = 0.96R`, `mfe / D = 0.80 >= 0.70` -> F5 floor = 1.08650 + 0.60 x 0.00210 = **1.08776**. F2's swing floor is lower -> **F5 governs** -> stop to 1.08776. Even if price turns hard now, the trade keeps at least 0.58R.
- **Bar 15** (existing): the TP fills at 1.08913, `resultR = +1.21`.

---

## 8.7 Verification output

- **Experts log:** one profile line at every fill; a line whenever the stop moves, naming the governing floor (`STOP 1.08776 floor F5 near-target, profile PATIENT`); at deinit a profile summary (count and average result R per profile).
- **`trades_<symbol>.csv`:** two new columns — `trailProfile`, `stopMoveReason` (BE or F2..F5).
- **Part 10 hook:** the exit-reason report (section 7.6) breaks `SL_BREAKEVEN` and `SL_TRAIL` down by profile — that is how the profile numbers get validated (OPEN-31).

---

## 8.8 Part 8 deliverables and acceptance tests

**Deliverables (build order):**
1. `Config.mqh` additions: `ENUM_HB_TRAIL_PROFILE`, the `trailProfile` field in `SHB_TradeState` and in `SHB_TradeRecord`.
2. `ParamLibrary.mqh` additions (section 8.5) and `Docs/ParameterRegister.md` update.
3. `TrailManager.mqh` (picker, floors, `Describe`).
4. `TradeManager.mqh` integration (third break-even trigger, rule 6 replaced by `DesiredStop`, logs, CSV columns).
5. Controller wiring: create the module, pass it to `TradeManager`; the fill event calls `PickProfile()`.

**Acceptance tests (all must pass):**
1. Compiles with 0 errors and 0 warnings; only the two inputs of section L; no chart objects; Part 8 sends, modifies and closes nothing by itself.
2. Picker table: every constructed case (both trends calm and choppy, RANGE, TRANSITION, UNDEFINED, both directions) returns the profile of section 8.1; the reason is logged; the profile is stored in the trade state and survives a restart.
3. Asleep before break-even: with no break-even trigger, no Part 8 floor changes the stop. All three break-even triggers work, and the first two reproduce the Part 7 example exactly.
4. Forward-only, minimum step, once per bar, stops and freeze levels: the existing guarantees hold with the new floors; the take profit is never moved; there is never a partial close.
5. Each floor reproduces its formula on constructed data (F2 as in Part 7; F3 activation and depth; F4 stair locks at 1.5R, 2.0R and 3.0R; F5 at 0.70 and 0.85 of D).
6. Highest-floor rule: with several floors active the stop equals the maximum, and `Describe()` names exactly that floor.
7. Profile NOTRAIL: F2, F3 and F4 never fire; F1 (all three triggers) and F5 still work.
8. Profile lock: a phase flip to RANGE in the middle of a trade does not change the profile of the open trade (logged once).
9. No look-ahead and determinism: live bar-by-bar and replay give identical stop histories for the same bars.
10. The worked example of section 8.6 reproduces bar by bar within rounding.
11. R-units: the same rules on EURUSD, XAUUSD and an index produce different stop prices but the same R-shaped behavior; `RankER` uses each symbol's own distribution.
12. `trades_<symbol>.csv` carries the two new columns; the Strategy Tester run (real ticks, multi-month) ends without errors and prints the profile summary.
13. All Part 7 examples and tests still reproduce — Part 7 changes only at the two named hooks (third break-even trigger, rule 6).

---

## 8.9 Open items for Part 8

- OPEN-31: All Part 8 numbers (ChopThreshold 0.40, leash and stair tables, near-target shares, the 1.0R break-even trigger) are J baselines; validated in Part 10 with profile on/off runs (extends OPEN-25).
- OPEN-32: The third break-even trigger (profit >= 1.0R) may scratch winners that would have reached the target — the classic break-even trade-off; decide from Part 10 data whether to keep, raise or remove it.
- OPEN-33: Whether a profile may switch mid-trade (for example PATIENT -> GUARDED when the regime flips). Currently the profile is locked at fill for determinism.
- OPEN-25 (carried): structure trailing on/off becomes "profiles A/B/C versus no trail at all" in the Part 10 ablation.

---

## P. Roadmap (applies to the whole project)

| Part | Topic | Status |
|---|---|---|
| 1 | Technology and architecture | **Defined (this document); BUILT (0.18)** |
| 2 | Multi-timeframe roles, swings, trend phase, zones, zone memory | **Defined (see PART 2); BUILT (0.19)** |
| 3 | Candle language (metrics, single-candle and sequence reading) | **Defined (see PART 3); BUILT (0.20)** |
| 4 | Reversal state machine and real-vs-false scoring | **Defined (see PART 4); BUILT (0.21)** |
| 5 | Indicator layer: scoring, waits and caution (replaces vetoes) | **Defined (see PART 5)** |
| 6 | Forecast engine, analog statistics, structure-based SL/TP/duration | **Defined (see PART 6)** |
| 7 | Execution, risk manager (hard locks and account caution ladder per Part 4 section 4.7), trade management | **Defined (see PART 7)** |
| 8 | **Trail stop / profit capture**: advanced trailing and profit-capture rules for open trades (extends the Part 7 management, D76; the basic structure trailing already exists in section 7.4.2) | **Defined (see PART 8)** |
| 9 | **Dashboard panel** (design finalized with the user, section K2; built with the EA) | **Defined (see K2)** |
| 10 | Testing, walk-forward, full-set ablation, demo, small live (final validation before live) | **Pending (last)** |

**Phase status (0.18): the specification is complete - Parts 1 to 9 are all defined (Part 9 as the finalized dashboard design in K2), and Part 10 is the only Part not yet written. Build phase under way: Part 1 (foundation - Config, Logger, InstrumentProfile, ParamLibrary, DataManager, Calibrator, the seven confirmation classes, StateStore, Controller and HuBot.mq5) is BUILT in `MQL5/` (0.18); next: Parts 2-9 one part at a time, each compiled by the user before the next part starts, then Part 10 - testing, walk-forward, full-set ablation, demo, small live - as the final gate before live trading.**

---

## Q. Open items (OPEN)

**Triage (0.17, every item reviewed - either resolved or confirmed fine as it stands):** **Closed:** OPEN-1, OPEN-6, OPEN-11, OPEN-25. **Waiting on the user's screenshots:** OPEN-4, OPEN-7, OPEN-9 (fine as they stand - the J baselines hold until the screenshots arrive). **Waiting on build detail:** OPEN-3. **Waiting on Part 10 test and live data:** all the rest (OPEN-2, 5, 8, 10, 12-18, 20-24, 26-33) - these are J baselines and decide-after-testing questions; they are fine as they stand now and get answered by Part 10.

- ~~OPEN-1~~ CLOSED: risk per trade stays a built-in constant (0.5%, up to 1.0% for very high confidence). Confirmed by the user.
- OPEN-2: Level 3 outcome-based adaptation (section G.3): decide after the testing Part.
- OPEN-3: Server-time and session mapping details for the SESSION zone source: still carried in 2.14; finalize during the build (needs the broker's server-time offset).
- OPEN-4: The user's screenshots of real and false reversals: still to collect from the user; Part 4's J baselines stand until they arrive (refine before Part 10).
- OPEN-5: Score weights (70/30 split and per-indicator weights): calibrate after signal-only testing.
- ~~OPEN-6~~ CLOSED: dashboard design and content (section K2) finalized with the user (0.16, D91-D94); the build happens in Part 9.
- OPEN-7: Part 2 baseline numbers to be refined with the user's screenshots (swings, zones, phase). See 2.14.
- OPEN-8: Keep or drop `GAP` zones for INDEX/STOCK/ENERGY: decide after testing. See 2.14.
- OPEN-9: Part 3 story list and formulas are baselines; refine with the user's screenshots. See 3.13.
- OPEN-10: Part 3 type weights, norm() bounds and location weights: calibrate after signal-only testing. See 3.13.
- ~~OPEN-11~~ CLOSED: news filter availability - decided in Part 7: the news wait stays live-only (section 7.5). See 4.18.
- OPEN-12: Part 4 thresholds and weights are J-tagged baselines, validated in Part 10. See 4.18.
- OPEN-13: Counter-trend into a strong M30 trend: heavy caution (current) or full block in the first live period; decide from the shadow audit. See 4.18.
- OPEN-14: Hard-lock numbers and account caution ladder: implemented in Part 7 as J baselines, validated in Part 10. See 4.18 and 7.13.
- OPEN-15: Location Scorecard values and break-risk weights (J baselines). See 4.18.
- OPEN-16: Shadow-audit decision guide (J). See 4.18.
- OPEN-17: Part 5 indicator formulas, bounds and weights are J baselines; judged by the indicator audit and ablation in Part 10. See 5.16.
- OPEN-18: Tick-volume reliability per broker and symbol; RelVolume weight may go to 0 for some classes. See 5.16.
- OPEN-19: Whether M30 should also feed RSIDiv and Squeeze. See 5.16.
- OPEN-20: Measured `approachGap` for targets (currently a simple rule). See 6.16.
- OPEN-21: Commission and swap in the expected value. See 6.16.
- OPEN-22: RRMin, EVMin, reach shares and PriorEdge are J baselines; the forecast calibration report decides. See 6.16.
- OPEN-23: Recency weighting of analog samples. See 6.16.
- OPEN-24: Whether shadow trades also feed the analog statistics. See 6.16.
- ~~OPEN-25~~ CLOSED: merged into OPEN-31 (whether trailing helps and which profile pays is decided by the Part 10 ablation). See 7.13.
- OPEN-26: Time stop closes the trade; softer alternative to test. See 7.13.
- OPEN-27: Session-data quality for the closure rule; 12-hour long-closure definition. See 7.13.
- OPEN-28: All Part 7 numbers are J baselines (locks, ladder, emergency stop, management values). See 7.13.
- OPEN-29: Calendar mapping for non-forex symbols is approximate. See 7.13.
- OPEN-30: Commission in `resultR`. See 7.13.
- OPEN-31: Part 8 trail-profile numbers (ChopThreshold 0.40, leash and stair tables, near-target shares, the 1.0R break-even trigger) are J baselines; validated in Part 10 with profile on/off runs. See 8.9.
- OPEN-32: The 1.0R break-even trigger may scratch winners that would have reached the target; decide from Part 10 data whether to keep, raise or remove it. See 8.9.
- OPEN-33: Whether a trail profile may switch mid-trade (currently locked at fill for determinism). See 8.9.

---

## R. Change log

| Version | Change |
|---|---|
| 0.1 | Initial Part 1 specification (working name: ReversalBot) |
| 0.2 | Renamed to **HuBot**; naming conventions; saved as Markdown |
| 0.3 | Hedging accounts only (D14). Final set of 7 indicators active from day one, ADX replaced by Efficiency Ratio, rejected candidates listed (F.3). Zero user inputs (D17). Parameter Library + Calibrator replace manual parameters (G). ATR-multiple stops/targets replaced by structure-based and statistics-based method (H). No chart visuals (K). Compile-time constants replace inputs (L). Spread filter and file layout updated |
| 0.4 | Chart rule refined (D20): no lines/boxes/arrows/labels on the price chart; Experts log and CSV always on. Dashboard panel added as D22 / section K2 and as the last roadmap item (Part 9). Developer debug-drawing switch removed. Risk constants confirmed (OPEN-1 closed) |
| 0.5 | **Part 2 added**: multi-timeframe roles and hand-off rules, swing detection (pivots + symbol-calibrated significance, minor layer on M5, sweep flags, legs), trend phase with BOS/CHoCH events, strength and exhaustion score, zone sources/geometry/merging/lifecycle, zone memory and 0-100 score, alignment rules (M30 last word), data structures, engine interface, library/calibrator additions, warm-up replay, verification CSVs, acceptance tests. Part 2 file layout added to E.1 |
| 0.6 | **Part 3 added**: candle metrics relative to the symbol's own history, single-candle traits, 11 candle "stories" with strengths, trigger/invalidation prices and follow-through tracking, evidence layer (families, noisy-OR, location weight from Part 2, no double counting with alignment or volume), data structures, reader interface, calibrator/library additions, verification CSV, acceptance tests. Part 3 file layout added to E.1 |
| 0.7 | **Part 4 added**: parameter provenance rule (S standard / T statistical / J judgment) with a validation rule and `ParameterRegister.md`; setup state machine (WATCHING, CANDIDATE, CONFIRMED, ACTIVE, INVALIDATED, EXPIRED, CLOSED); anchors; seven reality checks forming the price-action score; four gates; five proofs; seven vetoes; confidence = 70% price action + 30% indicators; tiers; invalidation, expiry, cooldown; conflict rule; replay rule (no trading on the past); Part 5 indicator interface with stub; data structures; interface; worked examples; acceptance tests. Part 4 file layout added to E.1 |
| 0.8 | **Revision after user feedback on (1) location accuracy and (2) blocks that are too hard.** Part 2: Location Scorecard (HuBot measures how well zone scores predict reactions on each symbol and downgrades unreliable classes; D54). Part 4: location treated as a hypothesis with graduated quality (D51), break-risk estimate and map clutter (D52), soft pullback-band (Fibonacci) anchors for with-trend reversals, competition between nearby anchors; vetoes replaced by a three-level safety philosophy: few hard locks, short waits, graduated caution ledger (D50); conflict and repeated failures now wait instead of cancel; shadow audit to measure whether blocks protect money or cost opportunities (D53); worked Example D. Part 1 section L: hard locks and graduated account caution ladder replace the single pause rule |
| 0.9 | **Part 5 added**: the seven indicators each answer one distinct question (volatility regime, dynamic levels and short-term turn, stretch from the mean, RSI divergence, market regime via Efficiency Ratio, relative tick volume, band geometry and squeeze) and return a score from -1 to +1; aggregated into `IND` 0-100 (30% of confidence); vetoes replaced by one rare volatility wait plus capped, non-stacking caution; overlap map showing nothing is measured twice; Part 1 interface superseded by `Evaluate()`; Calibrator and library additions with S/T/J tags; indicator audit (reference trades for confirmed setups) and developer-only ablation switch; worked examples and acceptance tests |
| 0.10 | **Part 6 added**: one forecast per confirmed setup from three timeframes; stop at the invalidation point plus the zone's typical penetration plus spread (no ATR multiples, never tightened); targets at the next real obstacle with HARD/SOFT classification, path-clarity rule and a reach cap from history; analog first-passage statistics (replay plus live) with shrinkage to a no-edge prior, back-off levels and cold-start rules; spread-aware expected value gate; no-chasing entry rule (market or limit at the retest); duration and time stop from analogs; risk-based lot sizing with tier, caution and cold-start multipliers under the built-in cap; coded rejection reasons; plan audit with forecast calibration report; extended `SHB_Forecast`; worked example; acceptance tests. Part 4 replay rule now registers historical samples |
| 0.11 | **Single take profit (user decision).** Each trade has exactly one achievable take profit: the nearest real obstacle that gives acceptable reward, capped by how far similar reversals actually travelled. Removed the second target (TP2), the runner and the partial close from Part 1 (H.2, H.5, TradeManager, dashboard list) and from Part 6 (target selection, odds, forecast record, parameters, worked example, tests). `TP1` is now simply `TP` |
| 0.12 | **Part 7 added**: one broker interface with a real executor and a paper broker (signal-only mode is full paper trading); pre-flight checks, server-side SL/TP, idempotent sending, retry classes, filling-mode choice; one active trade per symbol; hard locks implemented (daily 3%, drawdown 10% with a shared halt flag file, emergency stop at 15% closing all positions, open risk, margin, system, closure window), balance operations excluded from drawdown; account caution ladder computed from account-wide ledger; trade management (invalidation exit, time stop, maximum hold, break-even, structure trailing, pre-closure exit; stop only in favor, take profit never moved); closure rule from symbol sessions; news wait stays live-only (OPEN-11 decided); restart adoption; trade records, execution quality and exit-reason reports; worked examples and acceptance tests. Part 1 layout, constants and Part 4 lock reset text updated |
| 0.13 | **Two trading inputs and no account restriction (user decision).** D17 amended: HuBot has **exactly two inputs**, declared in `HuBot.mq5` — `InpAllowTrading` (default false; false = signal-only paper trading, true = real orders) and `InpDisableRiskManagement` (default false; true = bypass every risk-management placement block — hard money locks, halt flag, emergency close-all, open-risk/margin/closure policy and the whole account caution ladder including the 3-loss probation — so HuBot keeps placing orders per the forecast; SYSTEM checks, physical broker limits, the Part 6 forecast gates and open-trade management are never bypassed). D83 added: the build works on **demo and real accounts from the beginning**; compile-time `HB_BUILD_MODE` and `HB_ALLOW_REAL_ACCOUNT` removed. Updated sections A, B, C, D (D12, D17, D21, new D81-D83), E.1, G, I.1, J, K2, L, O, Part 4 (4.7.1, 4.7.3, 4.7.4), Part 7 (D71, D74, D75, D80, 7.1.2, 7.2.1, 7.2.2, 7.3.1, 7.3.2, tests), all Part acceptance tests and this change log |
| 0.14 | **Roadmap restructured (user decision): Part 8 is now trail stop / profit capture.** Roadmap row 8 changed from "Testing, walk-forward, full-set ablation, demo, small live" to **"Trail stop / profit capture"** (advanced trailing and profit-capture rules for open trades, extending the Part 7 management of D76; the basic structure trailing already exists in section 7.4.2). The testing phase moved to **Part 10** (final validation before live), and all 17 references that pointed to "Part 8" as the testing part (D41, section 4.1 validation rule, the indicator audit, the forecast calibration, the exit-reason report, the Location Scorecard profitability note and OPEN-12/14/17/25/28/30) now point to Part 10. Dashboard (Part 9) status changed from "last" to "after Part 8"; wordings in sections A.9, D22 and K2 updated accordingly. The new Part 8 section itself is to be written next (research and expert opinion on the trailing process were produced in this session) |
| 0.15 | **Part 8 added: Trail Stop and Profit Capture.** Three trail profiles picked once at fill from data HuBot already has — PATIENT (calm trend), GUARDED (choppy trend / transition), NOTRAIL (sideways range; D84, D88) — using the M30 phase and the symbol's own Efficiency-Ratio rank (ChopThreshold 0.40, J). The trail sleeps until break-even, which gains a third trigger: profit >= 1.0R (D85). After break-even the stop is the highest of up to five floors (D86): F1 break-even, F2 the existing structure trail, F3 a leash that caps the give-back behind the best price, F4 milestone stair locks, and F5 the near-target profit capture (lock 60% of open profit from 70% of the way to the TP, 75% from 85%). All floors are R- or TP-share based, so one rule set fits every symbol (D87), mirrored for buys and sells (D89). New module `CHB_TrailManager` computes stops only; `CHB_TradeManager` applies them with the unchanged Part 7 guarantees (stop only in favor, TP never moved, no partials). Profile numbers are J baselines validated in Part 10 (D90, OPEN-31/32/33). Sections E.1, E.2, D76, 7.1.1, 7.1.6 (record), 7.4.2, roadmap row 8 status and OPEN-25 updated |
| 0.16 | **Part 9 dashboard design finalized with the user (section K2, D91-D94).** One read-only panel, top-left, in fixed group order: header line (version, HEDGING, DEMO/REAL + account number, server clock), symbol line (class, OPEN/CLOSED/PAUSED, live spread), SETTINGS (the two inputs), MARKET (trend + steady/choppy, support, resistance), FORECAST (exactly 2 rows: colored BUY/SELL, then entry/lot/SL/TP with money and duration), TRADE (exactly 3 rows: colored BUY/SELL + LIMIT/OPEN, then entry/lot/SL/TP/P-L/To-target with ask-or-bid live at the end, then bars x/x and minutes; HuBot's own trades only), EVENTS / ACTION (one neutral row for the latest forecast decision and one for the latest trading event), HISTORY (signals, wins, losses, colored net). Appearance locked to the user's reference picture: solid panel `C'0,43,54'`, text `C'131,148,150'`, separators `C'46,81,90'`, Segoe UI 11 (headers, double-drawn) / 10 (body); only BUY/SELL words in FORECAST/TRADE and profit/loss values are colored. Hard rule: the panel measures every row with `TextGetSize` and auto-sizes - no truncation, no overlap (K2-T1). Refresh: 1 Hz timer + new-bar + events, rewriting only changed text; constant object count; no new inputs. OPEN-6 closed; A.9, D22, E.1 and roadmap row 9 updated |
| 0.17 | **Roadmap and open-items review (user request); full-file audit.** Section P: row 9 status unified to **Defined (see K2)** (topic now notes the build comes with the EA), row 10 status bolded, and a standing **phase status** paragraph added - the specification is complete through Part 9, the next phase is building the EA from Parts 1-9, and Part 10 is the last gate. Section Q: a triage note added; OPEN-11 closed (news wait decided in Part 7); OPEN-25 closed (merged into OPEN-31); OPEN-3 reworded (still carried in 2.14, finalize during the build); OPEN-4 reworded (the "before Part 4" deadline passed - Part 4 J baselines stand until the screenshots arrive); all remaining items confirmed fine as they stand (user screenshots: 4/7/9; Part 10 data: the rest). Audit results: decisions D1-D94 complete with no gaps, every numeric section reference (2.14, 3.13, 4.18, 5.16, 6.16, 7.13, 8.9, 4.7, 7.4.2, 7.5, G.3) resolves, every "Part 8" mention means the trail stop, changelog 0.1-0.17 aligned with the header |
| 0.18 | **Build phase started: Part 1 BUILT and marked (user request).** All nine section-O deliverables implemented in the repository's `MQL5/` tree (18 files): Config, Logger, InstrumentProfile, ParamLibrary, DataManager, Calibrator, IConfirmation + ConfAggregator + the seven `CHB_Conf_*` classes, StateStore, Controller and `HuBot.mq5` (exactly the two inputs of section L). Marked in the header (Build line), section O (Build status) and roadmap row 1. A four-point re-check against this document (1. syntax, 2. logic, 3. spec fidelity, 4. completeness) produced alignment fixes: file/class `Conf_Volatility` / `CHB_Conf_Volatility` (E.1, F.3); compile-time constant `HB_LOG_LEVEL` (L); state file `.dat` (M); ranks stored as fractions 0.97 / 0.995 to match the Part 3/5 comparisons; spread distribution read from the bars' spread field (G.2); body and wick **ratio** distributions added (G.2); RelVolume uses the rolling average (F.3); Bollinger bandwidth added (F.3); candle-range percentile added inside Volatility (F.3); G.1 class modifiers follow the G.1 table exactly (Part 5's weight table stays in Part 5); OnInit order follows the J event-flow row (run Calibrator before confirmations, restore after the lock); the scheduled recalibration check sits in the OnTimer row (J); the server-time offset gains the symbol-session-times fallback (I.2, OPEN-3 build detail); threshold logs carry old value, new value and reason (G.2 safety rule 5); file headers carry full paths (A.2); input help texts are the exact section L wording. **Pass-3 full-file re-check:** state file matches M exactly (`<symbol>_<magic>.dat`, no prefix); forex `RelVolume` x0.8 coded and G.1 states it (consistency with 5.5); Calibrator not-ready rank defaults scaled to fractions; `OnTester` forwarding added (E.1); Classify keeps its comment honest (calc mode gates the forex family, name heuristics decide the class). |
| 0.20 | **Part 3 BUILT and marked (user request).** Candle language built in 8 deliverables (Config 3.6 enums/structs, Calibrator 3.8.1 ranks, ParamLibrary 3.8.2 parameters, CandleMetrics + SingleCandleReader, the 11 story detectors, StoryTracker follow-through, EvidenceAggregator, CandleReader facade + Controller step 3). Verified by a full spec-vs-code conformance pass and three rounds of fixes: follow-through window off-by-one (3.4.4), prior-move window (3.4.1), small-history rule (3.10); 42 MT5 compile errors (local references, struct-array parameters, Config define-before-caller, ArraySort); zero-size evidence array crash; warm-up candle-CSV queue drain so no event rows are lost. Runtime verified: compile 0/0, warm-up 903 bars in 32 ms, 577 stories across 9 types and 3 timeframes, 768 resolutions (302 CONFIRMED / 182 FAILED / 284 EXPIRED), 51 evidence rows reproducing the 3.5.3 formula exactly, 0 errors/warnings. |

---

*Trading carries a real risk of loss. Backtest and demo results are evidence, not a guarantee, and nothing in this document is financial advice.*
