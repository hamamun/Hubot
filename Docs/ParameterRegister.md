# HuBot Parameter Register

One row per parameter, per specification section 4.1 (D41). **Every numeric parameter carries a provenance tag:**

| Tag | Meaning | Status |
|---|---|---|
| **S** | Industry-standard convention (EMA 20/50/200, RSI 14, ATR 14, Fibonacci 38.2/50/61.8, ...) | Accepted as conventions; predictive value still depends on context |
| **T** | Derived from the symbol's own data (percentiles, medians, leg statistics, zone thickness, penetration, calibration) | Statistically sound; adapts automatically per symbol |
| **J** | Expert-judgment baseline | **Not research-proven.** Validated only by testing (Part 10) |

**Validation rule for J values (Part 10):** walk-forward/out-of-sample on several symbols; robustness plateau (results must hold when a J value moves +/-20-30%); full-set and component ablation; changed only in developer tuning sessions with out-of-sample confirmation - never tuned live by the user.

Source of values: `MQL5/Include/HuBot/ParamLibrary.mqh` (`Base()`). Where a parameter differs per timeframe the row shows M5 / M15 / M30. Class modifiers filled inside the `switch(cls)` block are listed under Part 1.

## Part 1 parameters (26)

| Parameter | Value | Tag | Module | Purpose |
|---|---|---|---|---|
| atrPeriod | 14 | S | ParamLibrary | atr period |
| bbDev | 2.0 | S | CandleReader | bb dev |
| bbPeriod | 20 | S | CandleReader | bb period |
| calWindow | 10000 / 5000 / 3000 | T | Calibrator | cal window |
| climaxRank | 0.97 | T | CandleReader | climax rank |
| conservative | false / true | J | InstrumentProfile | conservative |
| emaFast | 20 | S | ParamLibrary | ema fast |
| emaLong | (tf == PERIOD_M30) ? 200 : 0 | S | ParamLibrary | ema long |
| emaSlow | 50 | S | ParamLibrary | ema slow |
| erPeriod | 10 | S | ParamLibrary | er period |
| exoticSpreadTighten | false / true | J | InstrumentProfile | exotic spread tighten |
| gapAware | false / true | J | CandleReader | gap aware |
| kcMult | 1.5 | S | CandleReader | kc mult |
| kcPeriod | 20 | S | CandleReader | kc period |
| regimeWeightMult | 1.0 / 1.1 | J | ParamLibrary | regime weight mult |
| relVolPeriod | 20 | J | Calibrator | rel vol period |
| relVolWeightMult | 1.0 / 0.8 / 1.2 | J | Calibrator | G.1/5.5: FOREX classes RelVolume x0.8 |
| rsiDivLookback | 40 / 30 | S | ParamLibrary | rsi div lookback |
| rsiPeriod | 14 | S | ParamLibrary | rsi period |
| spikeRank | 0.995 | T | Calibrator | spike rank |
| spikeWaitRank | 0.995 / 0.99 | T | Calibrator | 0.99 for METAL and CRYPTO (5.2.1) |
| volCautionStrong | false / true | J | ParamLibrary | spikes are common |
| weekendClosure | true / false | J | InstrumentProfile | weekend closure |
| widerSpreadTol | false / true | J | InstrumentProfile | wider spread tol |
| zLookback | 50 | J | ParamLibrary | z lookback |
| zWeightMult | 1.0 / 1.1 | J | ParamLibrary | z weight mult |

## Part 2 parameters (28)

| Parameter | Value | Tag | Module | Purpose |
|---|---|---|---|---|
| breakConfirmBars | 2 | J | StructureEngine | break confirm bars |
| breakLegFrac | 0.05 | J | StructureEngine | break leg frac |
| breakMinSpreadMult | 3.0 | J | StructureEngine | break min spread mult |
| clusterTolFactor | 1.0 | J | StructureEngine | cluster tol factor |
| exhaustionThresh | 0.60 | J | StructureEngine | exhaustion thresh |
| flipWindowBars | 60 / 50 / 40 | J | StructureEngine | flip window bars |
| impulseAmpPct | 0 / 90 | T | StructureEngine | impulse-origin is M15/M30 only |
| impulseSpeedPct | 0 / 75 | T | StructureEngine | impulse-origin is M15/M30 only |
| maxZones | 20 / 30 | J | StructureEngine | max zones |
| minSeparationBars | 5 / 4 / 3 | J | StructureEngine | min separation bars |
| pivotLeftMain | 4 / 3 | J | StructureEngine | pivot left main |
| pivotLeftMinor | 2 / 0 | J | StructureEngine | MINOR layer is M5 only |
| pivotRightMain | 3 | J | StructureEngine | pivot right main |
| pivotRightMinor | 2 / 0 | J | StructureEngine | MINOR layer is M5 only |
| rangeMinSwings | 4 | J | StructureEngine | range min swings |
| reactionMinTested | 0.25 | J | StructureEngine | reaction min tested |
| reactionWindowBars | 12 / 10 / 8 | J | StructureEngine | reaction window bars |
| recencyHalfLifeBars | 600 / 400 | J | StructureEngine | recency half life bars |
| strongReaction | 0.60 | J | StructureEngine | strong reaction |
| strongTrendThresh | 0.70 | J | StructureEngine | strong trend thresh |
| sweepLookback | 20 | J | StructureEngine | sweep lookback |
| swingAmpPctMain | 40 | T | StructureEngine | swing amp pct main |
| swingAmpPctMinor | 20 / 40 | T | StructureEngine | swing amp pct minor |
| swingSpreadFloorMult | 5.0 | J | StructureEngine | swing spread floor mult |
| tfWeightScore | 0.4 / 0.7 / 1.0 | J | StructureEngine | tf weight score |
| warmupBars | 4000 / 2500 / 1500 | J | StructureEngine | warmup bars |
| zoneMaxWidthLegFrac | 0.30 | J | StructureEngine | zone max width leg frac |
| zoneThicknessPct | 60 | T | StructureEngine | zone thickness pct |

## Part 3 parameters (115)

| Parameter | Value | Tag | Module | Purpose |
|---|---|---|---|---|
| absProgressHi | 0.15 | J | CandleReader | abs progress hi |
| absTestsHi | 6 | J | CandleReader | abs tests hi |
| absTestsLo | 3 | J | CandleReader | abs tests lo |
| absWickGate | 0.30 | J | CandleReader | abs wick gate |
| absWickTestsHi | 4 | J | CandleReader | abs wick tests hi |
| absWickTestsLo | 2 | J | CandleReader | abs wick tests lo |
| absorptionLookback | 8 / 6 | J | CandleReader | absorption lookback |
| candleBufferBars | 300 | J | CandleReader | candle buffer bars |
| climaxCloseGate | 0.50 | J | CandleReader | climax close gate |
| climaxCloseHi | 0.80 | J | CandleReader | climax close hi |
| climaxCloseLo | 0.30 | J | CandleReader | climax close lo |
| climaxEffMin | 0.60 | J | CandleReader | climax eff min |
| climaxRangeHi | 4.0 | J | CandleReader | climax range hi |
| climaxRangeLo | 1.8 | J | CandleReader | climax range lo |
| climaxWickGate | 0.40 | J | CandleReader | climax wick gate |
| climaxWickHi | 0.70 | J | CandleReader | climax wick hi |
| climaxWickLo | 0.30 | J | CandleReader | climax wick lo |
| dispBodyHi | 0.90 | J | CandleReader | disp body hi |
| dispBodyLo | 0.65 | J | CandleReader | disp body lo |
| dispNetHi | 1.5 | J | CandleReader | disp net hi |
| dispPriorBars | 3 | J | CandleReader | disp prior bars |
| dispRangeHi | 2.0 | J | CandleReader | disp range hi |
| dispRangeLo | 1.0 | J | CandleReader | disp range lo |
| displaceBars | 2 | J | CandleReader | displace bars |
| displacementLegFrac | 0.5 | J | CandleReader | displacement leg frac |
| dojiBodyRatio | 0.10 | J | CandleReader | doji body ratio |
| engBodyGate | 0.55 | J | CandleReader | eng body gate |
| engBodyHi | 0.85 | J | CandleReader | eng body hi |
| engCloseHi | 0.95 | J | CandleReader | eng close hi |
| engCloseLo | 0.70 | J | CandleReader | eng close lo |
| engPrevBodyMin | 0.30 | J | CandleReader | eng prev body min |
| engRangeHi | 1.6 | J | CandleReader | eng range hi |
| engRangeLo | 0.9 | J | CandleReader | eng range lo |
| engRatioGate | 1.2 | J | CandleReader | eng ratio gate |
| engRatioHi | 2.5 | J | CandleReader | eng ratio hi |
| evidenceLookbackBars | 6 / 5 / 4 | J | CandleReader | evidence lookback bars |
| fadeSBodyHi | 0.20 | J | CandleReader | fade s body hi |
| fadeSBodyLo | 0.03 | J | CandleReader | fade s body lo |
| fadeSProgHi | 0.20 | J | CandleReader | fade s prog hi |
| fadeSProgLo | 0.03 | J | CandleReader | fade s prog lo |
| fadeSWickHi | 0.10 | J | CandleReader | fade s wick hi |
| fadeSWickLo | 0.02 | J | CandleReader | fade s wick lo |
| fadingLookbackBars | 5 | J | CandleReader | fading lookback bars |
| fakeCloseHi | 0.90 | J | CandleReader | fake close hi |
| fakeCloseLo | 0.50 | J | CandleReader | fake close lo |
| fakePenHiMult | 1.2 | J | CandleReader | fake pen hi mult |
| fakePenLoMult | 0.2 | J | CandleReader | fake pen lo mult |
| fakeWickHi | 0.80 | J | CandleReader | fake wick hi |
| fakeWickLo | 0.40 | J | CandleReader | fake wick lo |
| followWindowBars | 4 / 3 | J | CandleReader | follow window bars |
| indecBodyLo | 0.05 | J | CandleReader | indec body lo |
| indecBodyMax | 0.30 | J | CandleReader | indec body max |
| indecWickMin | 0.25 | J | CandleReader | indec wick min |
| locFloor | 0.15 | J | CandleReader | loc floor |
| locProximityMult | 1.0 | J | CandleReader | loc proximity mult |
| locWtExhaustion | 0.15 | J | CandleReader | loc wt exhaustion |
| locWtPriorMove | 0.20 | J | CandleReader | loc wt prior move |
| locWtSweep | 0.10 | J | CandleReader | loc wt sweep |
| locWtZone | 0.55 | J | CandleReader | loc wt zone |
| localMedianWindow | 20 | T | CandleReader | local median window |
| maxBarGapPeriods | 3 | J | CandleReader | max bar gap periods |
| maxSweepPenLegs | 1.0 | J | CandleReader | max sweep pen legs |
| minStoryStrength | 0.35 | J | CandleReader | min story strength |
| minSweepPenMult | 2.0 | T | CandleReader | min sweep pen mult |
| momBodyGate | 0.65 | J | CandleReader | mom body gate |
| momBodyHi | 0.90 | J | CandleReader | mom body hi |
| momCloseGate | 0.80 | J | CandleReader | mom close gate |
| momCloseHi | 1.0 | J | CandleReader | mom close hi |
| momRangeGate | 1.0 | J | CandleReader | mom range gate |
| momRangeHi | 2.0 | J | CandleReader | mom range hi |
| priorMoveBars | 12 / 10 / 8 | J | CandleReader | prior move bars |
| priorMoveMinLegs | 0.5 | J | CandleReader | prior move min legs |
| rejBodyMax | 0.35 | J | CandleReader | rej body max |
| rejCloseHi | 0.95 | J | CandleReader | rej close hi |
| rejCloseLo | 0.60 | J | CandleReader | rej close lo |
| rejRangeHi | 1.5 | J | CandleReader | rej range hi |
| rejRangeLo | 0.8 | J | CandleReader | rej range lo |
| rejRankHi | 0.95 | T | CandleReader | rej rank hi |
| rejRankLo | 0.50 | T | CandleReader | rej rank lo |
| rejWickHi | 0.85 | J | CandleReader | rej wick hi |
| rejWickLo | 0.55 | J | CandleReader | rej wick lo |
| starC0BodyMin | 0.50 | J | CandleReader | star c0 body min |
| starC1BodyMax | 0.30 | J | CandleReader | star c1 body max |
| starC1Lo | 0.05 | J | CandleReader | star c1 lo |
| starC2BodyMin | 0.55 | J | CandleReader | star c2 body min |
| starC2Hi | 0.85 | J | CandleReader | star c2 hi |
| starCloseHi | 0.95 | J | CandleReader | star close hi |
| starCloseLo | 0.65 | J | CandleReader | star close lo |
| sweepPenHiMult | 1.5 | J | CandleReader | sweep pen hi mult |
| sweepReturnBars | 2 | J | CandleReader | sweep return bars |
| sweepWickHi | 0.70 | J | CandleReader | sweep wick hi |
| sweepWickLo | 0.30 | J | CandleReader | sweep wick lo |
| tbBodyHi | 0.80 | J | CandleReader | tb body hi |
| tbBodyLo | 0.40 | J | CandleReader | tb body lo |
| tbCloseHi | 0.95 | J | CandleReader | tb close hi |
| tbCloseLo | 0.65 | J | CandleReader | tb close lo |
| tbFullGain | 1.0 | J | CandleReader | tb full gain |
| tbHalfGain | 0.5 | J | CandleReader | tb half gain |
| twBodyHi | 0.80 | J | CandleReader | tw body hi |
| twBodyLo | 0.40 | J | CandleReader | tw body lo |
| twCloseHi | 0.95 | J | CandleReader | tw close hi |
| twCloseLo | 0.60 | J | CandleReader | tw close lo |
| twTolSpreadMult | 1.5 | J | CandleReader | tw tol spread mult |
| twTolThickMult | 0.25 | J | CandleReader | tw tol thick mult |
| wtAbsorption | 0.70 | J | CandleReader | wt absorption |
| wtClimax | 0.90 | J | CandleReader | wt climax |
| wtDisplacement | 0.90 | J | CandleReader | wt displacement |
| wtEngulfing | 0.80 | J | CandleReader | wt engulfing |
| wtFading | 0.60 | J | CandleReader | wt fading |
| wtInsideFakeout | 0.80 | J | CandleReader | wt inside fakeout |
| wtRejection | 0.80 | J | CandleReader | wt rejection |
| wtStar | 0.90 | J | CandleReader | wt star |
| wtSweep | 1.00 | J | CandleReader | wt sweep |
| wtThreeBar | 0.70 | J | CandleReader | wt three bar |
| wtTweezer | 0.60 | J | CandleReader | wt tweezer |

## Part 4 parameters (53)

| Parameter | Value | Tag | Module | Purpose |
|---|---|---|---|---|
| alignAgainst | 0.20 | J | ReversalSM | alignment score when against (0.20) |
| alignAgainstStrong | 0.0 | J | ReversalSM | alignment score when against a strong trend (0.0) |
| alignNeutral | 0.55 | J | ReversalSM | alignment score when neutral (0.55) |
| alignSupports | 1.0 | J | ReversalSM | alignment score when higher timeframe supports (1.0) |
| approachDistanceLegs | 0.6 | J | ReversalSM | distance from the last swing where the prior move began (x median M15 leg) |
| blendIND | 0.30 | J | ReversalSM | weight of the indicator part of confidence (0.30) |
| blendPA | 0.70 | J | ReversalSM | weight of the candle-evidence part of confidence (0.70) |
| brWeightImpulse | 0.55 | J | ReversalSM | break-risk weight: fresh impulse (0.55) |
| brWeightUsedUp | 0.20 | J | ReversalSM | break-risk weight: move already used up (0.20) |
| brWeightWeakened | 0.25 | J | ReversalSM | break-risk weight: weakened structure (0.25) |
| candidateMinRaw | 0.45 | J | ReversalSM | minimum raw candidate score (0.45) when the anchor is SOFT |
| candidateThreshold | 45.0 | J | ReversalSM | candidate confidence threshold (45) |
| clutterRangeLegs | 1.0 | J | ReversalSM | range size below which extra structures are clutter (1.0) |
| confirmThreshold | 65.0 | J | ReversalSM | confirmation confidence threshold (65); +thresholdAdd = the effective one |
| confirmWindowBars | 36 | J | ReversalSM | how far back to look for the structure proof (36 M5) |
| confirmedHoldBars | 12 | J | ReversalSM | confirmation holds only while the latest close is above the level (12 M5) |
| conflictMargin | 10 | J | ReversalSM | minimum confidence gap to lose to another setup (10 points) |
| evidM15 | 0.45 | J | ReversalSM | M15 evidence weight (0.45) |
| evidM30 | 0.20 | J | ReversalSM | M30 evidence weight (0.20) |
| evidM5 | 0.35 | J | ReversalSM | M5 evidence weight (0.35) |
| failureCooldownBars | 24 | J | ReversalSM | no new setup in that direction for this long after a failure (24) |
| fibHigh | 0.618 | S | ReversalSM | pullback band upper bound - 61.8% (S) |
| fibLapse | 0.786 | S | ReversalSM | pullback band lapse limit - 78.6% (S) |
| fibLow | 0.382 | S | ReversalSM | pullback band lower bound - 38.2% (S) |
| indicatorWaitMaxBars | 6 | J | ReversalSM | maximum duration of an indicator wait (6 M5) |
| maxSetupsPerDirection | 3 | J | ReversalSM | maximum live setups per direction |
| maxThresholdAdd | 20 | J | ReversalSM | caution cannot raise the threshold by more than this (20) |
| newsWindowMinutes | 15 | J | ReversalSM | wait around high-impact news (15, live only) |
| reactionBars | 12 | J | ReversalSM | speed factor: reaction must start within this many bars (12) |
| reactionFastBars | 6 | J | ReversalSM | full speed points if the reaction starts within this many bars (6) |
| reactionMinLegs | 0.5 | J | ReversalSM | minimum displacement leg after the break (0.5) |
| repeatFailureBlockBars | 36 | J | ReversalSM | pause after three failures in the window (36 M5) |
| repeatFailureWindowBars | 144 | J | ReversalSM | window for counting repeated failures (144 M5) |
| retestProximityMult | 1.0 | J | ReversalSM | retest proximity = 1.0 x zone thickness ref (M5) |
| retestWindowBars | 24 | J | ReversalSM | how long the retest counts (24 M5) |
| shadowLossR | 1.0 | J | ReversalSM | shadow ledger loss size (-1.0R) |
| shadowWinR | 1.5 | J | ReversalSM | shadow ledger win size (+1.5R) |
| shadowWindowBars | 48 | J | ReversalSM | how far back the shadow ledger looks (48 M5) |
| spikeCooldownBars | 3 | J | ReversalSM | temp wait after a single-bar spike (3 M5) |
| structM15Main | 1.0 | J | ReversalSM | structure-break points for an M15 main break (1.0) |
| structM5Main | 0.8 | J | ReversalSM | structure-break points for an M5 main break (0.8) |
| structMinor | 0.5 | J | ReversalSM | structure-break points for an M5 minor break (0.5) |
| tierACutoff | 75.0 | J | ReversalSM | tier A confidence cutoff (75) |
| tierAPlusCutoff | 85.0 | J | ReversalSM | tier A+ confidence cutoff (85) |
| usedUpWindowBars | 24 | J | ReversalSM | how far back to count displacement in the opposite leg (24 M15) |
| watchMaxBars | 144 | J | ReversalSM | how long a watching setup may stay without an extreme |
| wtC1 | 18.0 | J | ReversalSM | candidate factor weight: location quality (18) |
| wtC2 | 12.0 | J | ReversalSM | candidate factor weight: something to reverse (12) |
| wtC3 | 15.0 | J | ReversalSM | candidate factor weight: candle evidence (15) |
| wtC4 | 20.0 | J | ReversalSM | candidate factor weight: structure break (20) |
| wtC5 | 12.0 | J | ReversalSM | candidate factor weight: follow-through speed (12) |
| wtC6 | 8.0 | J | ReversalSM | candidate factor weight: retest (8) |
| wtC7 | 15.0 | J | ReversalSM | candidate factor weight: higher-timeframe alignment (15) |

## Part 4 code constants (not ParamLibrary fields, J-tagged)

Location quality table (4.3.4): MAJOR / STRONG / NORMAL / SOFT -> confirm threshold add -3 / 0 / +5 / +8; extra proofs 0 / 0 / +1 / +1; risk multiplier 1.00 / 1.00 / 0.75 / 0.50.

Caution ledger (4.7.3): AGAINST_STRONG +15/+1 proof (P1 must be M15 main)/0.50; AGAINST +8/0/0.75; break risk >= 0.7 +5/0/1.00; clutter >= 3 +5/0/1.00; first failure +10/0/1.00. Combining: thresholdAdd = clamp(sum, -3, 20), extraProofs = min(sum, 2), riskMult = max(product, 0.25).

Shadow audit (4.7.5): win +1.5R, loss -1.0R, window 48 M5 bars (fields registered above). Decision guide: >50% win rate at 30+ samples = block too hard, <35% = protective (J).

## Part 5 - indicator layer (section 5.13)

ATR wait rank uses the existing `spikeWaitRank` (0.995, 0.99 METAL/CRYPTO); indicator ring depth is the compile-time `HB_IND_RING` (300 = IndBufferBars); ATR/EMA/RSI/BB/KC/ER periods and z-score/RSIDiv lookbacks are existing Part 1/3 fields.

| name | value | tag | module | purpose |
|---|---|---|---|---|
| rsiDivMin | 3 | J | Conf_RSIDiv | RsiDivMin points |
| rsiOversold | 30 | S | Conf_RSIDiv | RSI oversold level (5.2.4) |
| rsiOverbought | 70 | S | Conf_RSIDiv | RSI overbought level (5.2.4) |
| atrRankDead | 0.15 | J | Conf_Volatility | dead-market rank |
| atrRankHigh | 0.85 | J | Conf_Volatility | high-vol rank |
| atrRankCaution | 0.97 | J | Conf_Volatility | vol caution rank |
| atrPeakFalling | 0.90 | J | Conf_Volatility | peak-falling ratio |
| atrPeakRising | 0.97 | J | Conf_Volatility | still-rising ratio |
| emaPullbackMaxLegs | 1.0 | J | Conf_EMA | pullback proximity legs |
| ema200MaxLegs | 0.5 | J | Conf_EMA | EMA200 proximity legs |
| emaSlopeRank | 0.75 | J | Conf_EMA | against-slope rank |
| zStretchLo | 1.0 | J | Conf_ZScore | stretch lower bound |
| zStretchHi | 3.0 | J | Conf_ZScore | stretch upper bound |
| zChase | 2.5 | J | Conf_ZScore | chase bound |
| zMixM15 | 0.6 | J | Conf_ZScore | M15 weight (M5 = 1-x) |
| regimeTrendLo | 0.3 | J | Conf_Regime | counter-trend ER lo |
| regimeTrendHi | 0.9 | J | Conf_Regime | counter-trend ER hi |
| regimeRangeLo | 0.2 | J | Conf_Regime | range-fade ER lo |
| regimeRangeHi | 0.6 | J | Conf_Regime | range-fade ER hi |
| regimeLowRank | 0.2 | J | Conf_Regime | doubtful-trend rank |
| regimeCautionRank | 0.9 | J | Conf_Regime | clean-trend caution rank |
| relVolSpikeLo | 1.3 | J | Conf_RelVolume | spike norm lo |
| relVolSpikeHi | 3.0 | J | Conf_RelVolume | spike norm hi |
| relVolDryLo | 0.5 | J | Conf_RelVolume | dry-up norm lo |
| relVolDryHi | 0.9 | J | Conf_RelVolume | dry-up norm hi |
| relVolFollowLo | 1.0 | J | Conf_RelVolume | follow norm lo |
| relVolFollowHi | 2.0 | J | Conf_RelVolume | follow norm hi |
| relVolPressLo | 1.5 | J | Conf_RelVolume | pressure norm lo |
| relVolPressHi | 3.0 | J | Conf_RelVolume | pressure norm hi |
| relVolWSpike | 0.40 | J | Conf_RelVolume | spike term weight |
| relVolWDry | 0.25 | J | Conf_RelVolume | dry-up term weight |
| relVolWFollow | 0.35 | J | Conf_RelVolume | follow term weight |
| relVolWPressure | -0.40 | J | Conf_RelVolume | pressure term weight |
| sqReentryLo | 0.10 | J | Conf_Squeeze | reentry min %B |
| sqReentryOk | 0.20 | J | Conf_Squeeze | reentry ok %B |
| sqBandWalkMin | 3 | J | Conf_Squeeze | band-walk hits |
| sqBandWindow | 5 | J | Conf_Squeeze | band-walk window |
| sqSqueezeLook | 10 | J | Conf_Squeeze | squeeze lookback |
| sqSqueezeNeed | 6 | J | Conf_Squeeze | squeeze bars needed |
| sqSqueezeEnd | 5 | J | Conf_Squeeze | squeeze end window |
| sqWReentry | 0.6 | J | Conf_Squeeze | reentry weight |
| sqWReleaseWith | 0.3 | J | Conf_Squeeze | release-with weight |
| sqWReleaseAgainst | -0.4 | J | Conf_Squeeze | release-against weight |
| sqWBandWalk | -0.4 | J | Conf_Squeeze | band-walk weight |
| indWVolatility | 5 | J | ConfAggregator | indicator weight |
| indWEMA | 20 | J | ConfAggregator | indicator weight |
| indWZScore | 20 | J | ConfAggregator | indicator weight |
| indWRSIDiv | 20 | J | ConfAggregator | indicator weight |
| indWRegime | 15 | J | ConfAggregator | indicator weight |
| indWRelVolume | 10 | J | ConfAggregator | indicator weight |
| indWSqueeze | 10 | J | ConfAggregator | indicator weight |
| indSupportLevel | 0.3 | J | ConfAggregator | support count level |
| indOpposeLevel | -0.3 | J | ConfAggregator | oppose count level |
| maxIndThresholdAdd | 10 | J | ConfAggregator | indicator caution cap |
| indMinRiskMult | 0.60 | J | ConfAggregator | indicator risk floor |
| indDisagreeAdd | 5 | J | ConfAggregator | disagreement caution |
| indRegimeAdd | 5 | J | ConfAggregator | regime caution add |
| indRegimeRisk | 0.75 | J | ConfAggregator | regime caution risk |
| indVolCautionAdd | 3 | J | ConfAggregator | volatility caution add |
| indVolCautionRisk | 0.75 | J | ConfAggregator | volatility caution risk |
| indBufferBars (HB_IND_RING) | 300 | J | Confirmations | indicator ring depth |
| indBufferBars (HB_IND_RING) | 300 | J | Confirmations | indicator ring depth |

## Part 6 - forecast engine (section 6.12)

| Parameter | Value | Tag | Module | Note |
|---|---|---|---|---|
| fib382 / fib50 / fib618 | 0.382 / 0.5 / 0.618 | S | TargetPlanner | Fibonacci retracements of the prior leg |
| rrMin | 1.2 | J | ForecastEngine | minimum reward:risk |
| evMin | 0.10 | J | ForecastEngine | minimum expected value (R) |
| spreadMaxFracOfStop | 0.12 | J | StopPlanner | spread at most 12% of the stop |
| spreadPctLimit | 90 | J | ForecastEngine | percentile of the symbol's median spreads |
| stopMaxPct | 90 | J | StopPlanner | percentile of raw M15 leg amplitudes = MaxStop |
| approachGapSpreadMult | 1.5 | J | TargetPlanner | approachGap = max(1.5 x medSpread, ...) |
| approachGapThickMult | 0.25 | J | TargetPlanner | ... 0.25 x ZoneThicknessRef(M15) |
| swingMinAmpLegs | 1.0 | J | TargetPlanner | swing obstacle needs amplitude >= 1.0 legs |
| swingHardLegs | 2.0 | J | TargetPlanner | swing obstacle HARD at >= 2.0 legs |
| chaseMaxLegs | 0.25 | J | EntryPlanner | extension beyond which market chases |
| limitExpiryBars | 12 | J | EntryPlanner | pending limit lifetime (M5 bars) |
| limitOffsetThickMult | 0.25 | J | EntryPlanner | offset = max(spread, 0.25 x ZoneThicknessRef(M5)) |
| analogWindowBars | 144 | J | AnalogStats | outcome window (M5 bars, ~12 h) |
| analogMaxSamples | 2000 | J | AnalogStats | sample ring size |
| favGrid[8] | 0.20 0.35 0.50 0.75 1.00 1.50 2.00 3.00 | J | AnalogStats | favorable first-passage grid (legs) |
| advGrid[7] | 0.10 0.20 0.35 0.50 0.75 1.00 1.50 | J | AnalogStats | adverse first-passage grid (legs) |
| analogMinN | 30 | J | AnalogStats | samples needed at a similarity level |
| analogPriorWeight | 20 | J | AnalogStats | shrinkage weight k |
| priorEdge | 0.05 | J | AnalogStats | no-edge prior allowance |
| targetReachShare | 0.65 | J | AnalogStats | capLegs65 reach share |
| priorMfeCapLegs | 1.0 | J | AnalogStats | reach-cap prior with no samples |
| coldStartAdd | 10 | J | ForecastEngine | extra confidence at cold start |
| coldStartRiskMult | 0.5 | J | LotSizer | halved risk at cold start |
| durationQuantile | 0.75 | J | AnalogStats | duration quantile of favPass |
| durationFallbackFactor | 1.5 | J | AnalogStats | fallback duration multiplier |
| minDurationBars | 6 | J | AnalogStats | duration clamp lower bound |
| tierScaleB / tierScaleA / tierScaleAPlus | 1.0 / 1.4 / 2.0 | J | LotSizer | confidence-tier risk scale |
| maxRetries | 3 | J | OrderExecutor | transient-error retries |
| execWaitBaseMs | 250 | J | OrderExecutor | waits 250/500/1000 ms |
| deviationFracOfStop | 0.10 | J | OrderExecutor | slippage limit fraction of stop |
| deviationMinSpreadMult | 3 | J | OrderExecutor | minimum deviation = 3 x spread |
| execCooldownBars | 3 | J | OrderExecutor | M5 bars before a failed setup is retried |
| beMinLegs | 0.30 | J | TradeManager | structure-step break-even trigger (legs) |
| beOffsetThickMult | 0.10 | J | TradeManager | BEOffset = spread + 0.10 x ZoneThicknessRef(M5) |
| trailMinStepLegs | 0.10 | J | TradeManager | minimum trailing step (legs) |
| maxHoldBars | 144 | J | TradeManager | maximum hold = AnalogWindowBars |
| longClosureHours | 12 | J | MarketClock | gap >= 12h is a long closure |
| noEntryBeforeClosureMin | 90 | J | MarketClock/OrderExecutor | CLOSURE_WINDOW lock lead |
| flatBeforeClosureMin | 10 | J | TradeManager | flat-before-closure lead |
| lossThresholdR | 0.25 | J | TradeLedger | win/loss threshold for the streak |
| maxAccountThresholdAdd | 12 | J | RiskManager | cap on the caution ladder sum |
| probationHours | 6 | J | RiskManager | probation auto-ends after 6h |
| haltCheckSec | 10 | J | RiskManager | halt-flag poll interval |
| lockDailyPct | 3.0 | J | RiskManager | DAILY lock threshold |
| lockDrawdownPct | 10.0 | J | RiskManager | DRAWDOWN lock threshold |
| lockOpenRiskPct | 1.5 | J | RiskManager | OPEN_RISK threshold |
| lockMarginMaxFreePct | 50.0 | J | RiskManager | MARGIN threshold |
| ladderDailyLossPct | 1.5 | J | RiskManager | caution step: daily loss |
| ladderDailyMult | 0.50 | J | RiskManager | caution step: daily loss multiplier |
| ladderDd1Pct | 4.0 | J | RiskManager | caution step: drawdown 1 |
| ladderDd1Mult | 0.75 | J | RiskManager | caution step: drawdown 1 multiplier |
| ladderDd1Add | 3 | J | RiskManager | caution step: drawdown 1 thresholdAdd |
| ladderDd2Pct | 7.0 | J | RiskManager | caution step: drawdown 2 |
| ladderDd2Mult | 0.50 | J | RiskManager | caution step: drawdown 2 multiplier |
| ladderDd2Add | 8 | J | RiskManager | caution step: drawdown 2 thresholdAdd |
| ladderStreakMult | 0.75 | J | RiskManager | caution step: 2-loss streak multiplier |
| ladderStreakAdd | 5 | J | RiskManager | caution step: 2-loss streak thresholdAdd |
| ladderProbationMult | 0.50 | J | RiskManager | caution step: probation multiplier |
| ladderProbationAdd | 8 | J | RiskManager | caution step: probation thresholdAdd |
| riskMultFloor | 0.25 | J | RiskManager | ladder product floor |
| chopThreshold | 0.40 | J | TrailManager | 8.1: M30 ER rank below = choppy (profile picker) |
| beTriggerR | 1.0 | J | TradeManager | 8.2: third break-even trigger, profit in R |
| leashActivateA | 1.0 | J | TrailManager | 8.3 F3: PATIENT leash activates at this MFE (R) |
| leashDepthA | 0.75 | J | TrailManager | 8.3 F3: PATIENT leash depth below the best price (R) |
| leashActivateB | 0.75 | J | TrailManager | 8.3 F3: GUARDED leash activation (R) |
| leashDepthB | 0.50 | J | TrailManager | 8.3 F3: GUARDED leash depth (R) |
| stairLockA1 | 2.0 | J | TrailManager | 8.3 F4: PATIENT stair 1 locks at MFE (R) |
| stairKeepA1 | 1.0 | J | TrailManager | 8.3 F4: PATIENT stair 1 keeps (R) |
| stairLockA2 | 3.0 | J | TrailManager | 8.3 F4: PATIENT stair 2 locks at MFE (R) |
| stairKeepA2 | 1.5 | J | TrailManager | 8.3 F4: PATIENT stair 2 keeps (R) |
| stairLockB1 | 1.5 | J | TrailManager | 8.3 F4: GUARDED stair 1 locks at MFE (R) |
| stairKeepB1 | 0.5 | J | TrailManager | 8.3 F4: GUARDED stair 1 keeps (R) |
| stairLockB2 | 2.0 | J | TrailManager | 8.3 F4: GUARDED stair 2 locks at MFE (R) |
| stairKeepB2 | 1.0 | J | TrailManager | 8.3 F4: GUARDED stair 2 keeps (R) |
| stairLockB3 | 3.0 | J | TrailManager | 8.3 F4: GUARDED stair 3 locks at MFE (R) |
| stairKeepB3 | 1.5 | J | TrailManager | 8.3 F4: GUARDED stair 3 keeps (R) |
| nearTargetShare1 | 0.70 | J | TrailManager | 8.3 F5: near-target band 1 of the distance D |
| nearTargetKeep1 | 0.60 | J | TrailManager | 8.3 F5: band 1 keeps this share of MFE |
| nearTargetShare2 | 0.85 | J | TrailManager | 8.3 F5: near-target band 2 of the distance D |
| nearTargetKeep2 | 0.75 | J | TrailManager | 8.3 F5: band 2 keeps this share of MFE |
