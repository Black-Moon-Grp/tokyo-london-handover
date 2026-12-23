# Tokyo-London Handover Breakout

> **Research, not financial advice.** This strategy is the output of a backtesting research project and a demo-account
> forward test. Past and simulated results do not guarantee future results. Trading leveraged FX and gold can lose more
> than you expect. Use demo accounts unless you fully understand and accept the risk.

**All rights reserved.** No license is granted.

## What it does (plain language)

While Tokyo trades, USDJPY and gold usually move in a fairly narrow band. When London opens, volume jumps and price often
breaks out of that band and keeps going for the rest of the European day. The strategy:

1. Measures the **Asian range**: the high and low of the 15-minute bars from **00:00 to 07:00 London time**.
2. From **07:00 to 12:00 London** it places a **buy stop at the range high** and a **sell stop at the range low**. The first
   one hit is the trade. Only **one trade per symbol per day**.
3. The **stop loss is the other side of the range**.
4. **USDJPY** has **no profit target**. **XAUUSD** takes profit at **1R** (the same distance as the stop, measured from the fill).
5. Anything still open is **closed at 17:00 London**. Nothing is held overnight.
6. Each trade risks **1% of account equity**.
7. A **risk guardian** closes positions on price gaps and stops all trading after a **3% daily loss** until a human review.

The machine-readable rules are in [strategy.yaml](strategy.yaml) (validated by [strategy.schema.json](strategy.schema.json)).
Instructions for AI agents and bots are in [AGENTS.md](AGENTS.md).

## Markets and filters

| | USDJPY | XAUUSD |
|---|---|---|
| Timeframe | M15 (BID bars) | M15 (BID bars) |
| Asian range | 00:00-07:00 London | 00:00-07:00 London |
| Entry window | 07:00-12:00 London, stop orders | same |
| Stop | opposite side of the range | same |
| Target | none | 1R from the fill |
| Time exit | 17:00 London | 17:00 London |
| Hour / weekday filter | no entries 10:00-10:59 **Amsterdam** time, none on **Tuesdays** | none |
| News block | USD + JPY events | USD events |
| Leverage cap | 30x | 20x |

The USDJPY filter was chosen on in-sample data only (2023-12-01 to 2025-12-01): an hour or weekday was disabled only if it
lost money in both in-sample years, in at least 6 of 8 quarters, had at least 30 trades and was still negative without its
single worst trade. It was kept because the out-of-sample profit factor did not fall and the drawdown did not deepen.
No hour or weekday met that bar for gold.

## Session times and daylight saving

Session rules are defined in **Europe/London** time; the USDJPY filter and the daily loss day use **Europe/Amsterdam**.
The UK and the EU change clocks at the same instant (01:00 UTC on the last Sunday of March and October), so Amsterdam is
always London + 1 h. Japan has no DST. Always convert with a time-zone database, never with fixed offsets.

| Event | London | Amsterdam | UTC, UK winter (GMT) | UTC, UK summer (BST) | Tokyo (JST), UK winter | Tokyo (JST), UK summer |
|---|---|---|---|---|---|---|
| Asian range starts | 00:00 | 01:00 | 00:00 | 23:00 (previous day) | 09:00 | 08:00 |
| Range ends, entries open | 07:00 | 08:00 | 07:00 | 06:00 | 16:00 | 15:00 |
| USDJPY blocked hour | 09:00-09:59 | 10:00-10:59 | 09:00-09:59 | 08:00-08:59 | 18:00-18:59 | 17:00-17:59 |
| Entries close | 12:00 | 13:00 | 12:00 | 11:00 | 21:00 | 20:00 |
| Close-out | 17:00 | 18:00 | 17:00 | 16:00 | 02:00 (next day) | 01:00 (next day) |

DST dates: UK/EU summer time 2026-03-29 to 2026-10-25 and 2027-03-28 to 2027-10-31. US summer time 2026-03-08 to
2026-11-01 and 2027-03-14 to 2027-11-07.

**US/EU mismatch weeks** (about 3 weeks in March and 1 week around the end of October/start of November): US data at
08:30 New York come out at 12:30 London instead of 13:30. The news block then starts at 12:15 London, still after the
entry window closes at 12:00, so entries are not affected. Positions that are already open stay open through the release.
FOMC (14:00 New York, 18:00-19:00 London) is always after the 17:00 London close-out.

## Risk rules

- **Sizing:** units = 1% of current equity / stop distance, capped so that notional is at most 30x equity (USDJPY) or 20x (gold). Round down to the broker's volume step.
- **Minimum lot:** if the 1% size is below the broker's minimum lot, the default is to trade the minimum lot and log the actual percentage risked. An alternative mode skips the real order and records a shadow trade when the minimum lot would risk more than 1.5%.
- **One account, two strategies:** each symbol risks 1% independently, so up to about 2% is at risk when both are open.
- **No overnight positions, no swap.**

### Risk guardian (part of the strategy)

1. **Gap exit.** If price gaps while a position is open, close it at market immediately. Triggers: price beyond the stop
   by more than max(spread, 0.1 x ATR) (the stop was skipped), a tick-to-tick jump or an M15 bar-open gap larger than
   **1.0 x ATR(14) on M15**, and any weekend or session gap through the stop.
2. **Daily loss limit.** When the day's loss (realised + floating, measured from equity at the start of the
   Europe/Amsterdam calendar day) reaches **3%**, close all positions and **halt** new trading. The halt is saved to disk,
   survives restarts and **never resumes by itself**. Trading resumes only after a human/supervisor review with a written
   root-cause analysis and a re-backtest under the same rules (same in-sample/out-of-sample split, at least 300 trades,
   profit factor of at least 1 at double costs).

**EA v1.06 behaviour (synced from the live EA; 1.06 = 1.05 plus the outage/gap guard).**
- **Sizing / minimum lot.** Default `MinLotPolicy=1`: lots = max(1%-risk lots, broker minimum lot), so a real order is
  always sent and the *actual* % risk is logged (`pct_risk`, and a note "min lot used (x.xx% risk)"). On the $1,000 demo
  account the gold minimum of 0.01 lot risks about **4.8% (median)** per trade, well above the 1% target. The alternative
  `MinLotPolicy=0` records a shadow (virtual) trade instead when the minimum lot would risk more than 1.5%.
- **Single-instance lock.** Each account label has an owner global variable; a newer EA instance takes ownership and older
  duplicates remove themselves, so two instances cannot trade the same account.
- **Intended gap exits.** The gap exit (1.0 x ATR(14, M15)) also fires on sudden jumps around major releases such as US CPI
  and NFP, and at weekend opens. This is intended (the user's rule), not a bug.
- **Halt review.** A 3% Amsterdam-day halt never auto-resumes. It is persisted in `halt.json` and a terminal global
  variable, survives restarts, and needs a review by Red or the user before a manual clear (delete `halt.json` **and**
  create `clear_halt.txt`, then restart).
- **Halt alert (webhook).** The EA itself sends no webhook. An external watchdog script notices `halt.json` and sends one
  signed webhook POST per halt. Its webhook URL and secret are not part of this repository.
- **Strategy-tester guardian checks** (forced positions, see CHANGELOG v1.1.0): 2024-04-29 +0.43R, 2024-07-11 -0.46R,
  2024-10-25 -0.22R (gap exits), the 2024-08-02 weekend open did not trigger, a forced halt (limit lowered to 0.5%) closed
  the open position and halted. The past-stop ("through SL") exit was only checked by reading the code.
- **Server-time guard (EA 1.05).** London windows come from GMT and the broker's server offset is measured live. Before
  the terminal has synced, server time can equal GMT (offset 0), which would build the Asian range from bars 2-3 hours off.
  The EA therefore builds no range and opens no trade until the terminal is connected, a fresh tick exists (TimeCurrent
  within 120 s of TimeTradeServer) and the offset is a whole or half hour within -12..+14 h. A range built before a
  restart (or with another offset) is rebuilt from bars once the guard clears. Guardian exits are never blocked.
  Block/clear events are logged (`guardian_events.csv`, `time_guard_ok` in `state.json`).

The headline backtest results below **do not include the guardian**. An approximate re-run with it is in the
"Guardian re-run" table.

## News block

No **new** entries from **15 minutes before to 60 minutes after**: FOMC statement and press conference, US CPI and
US NFP (both symbols), and the BoJ policy statement and press conference (USDJPY only). The BoJ statement time is not
announced in advance, so its window is 75 minutes before to 90 minutes after an assumed 12:00 JST. Open positions are not
closed. In practice US releases fall after the entry window, and the BoJ press conference (about 06:30 UTC) is the only
event that regularly blocks the start of the USDJPY window. The calendar used is
[calendar/news_calendar.csv](calendar/news_calendar.csv) (2023-12-08 to 2027-04-13). Extend it before April 2027.

## Results

Data: 2023-12-01 to 2026-11-13 (where the FX and gold data end). Start equity 100,000 USD, 1% risk per trade, costs included.
In-sample (IS) = 2023-12-01 to 2025-12-01, out-of-sample (OOS) = 2025-12-01 to 2026-11-13.

### Research results (as approved)

These are the figures from the research run. They do **not** include the news block or the guardian, and the portfolio
row uses the **unfiltered** USDJPY version (it was computed before the hour filter was adopted).

| Series | Net return | CAGR | Max DD | Profit factor | Win rate | Trades | Sharpe | Profitable months |
|---|---|---|---|---|---|---|---|---|
| USDJPY, unfiltered | +79.5% | 21.9% | -10.3% | 1.28 | 47.8% | 632 | 1.29 | 66.7% |
| USDJPY, with 10:00 + Tuesday filter | +106.1% | 27.7% | -9.0% | 1.47 | - | 486 | 1.72 | 66.7% |
| XAUUSD | +41.4% | 12.4% | -14.5% | 1.16 | 54.2% | 629 | 1.00 | 61.1% |
| Portfolio (USDJPY unfiltered + XAUUSD) | +153.5% | 37.0% | -16.7% | 1.22 | 51.0% | 1261 | 1.61 | 52.8% |

Daily-return correlation between the two: **0.03**.

USDJPY hour/weekday filter, out-of-sample: profit factor 1.38 -> **1.60**, max DD -9.5% -> **-6.6%**, trades 206 -> 155.
Its full-period numbers include the in-sample years the filter was chosen on, so the OOS numbers are the honest test.

![USDJPY equity](results/research_robust_equity_USDJPY.png)
![XAUUSD equity](results/research_robust_equity_XAUUSD.png)
![Portfolio equity](results/research_robust_equity_portfolio.png)

### Exact specification (hour filter + news block), recomputed in this repo

python/backtest.py reproduces every research figure above exactly on the same data. With the full specification
(USDJPY filter and news block on both symbols):

| Series | Net return | CAGR | Max DD | Profit factor | Trades | Sharpe | OOS PF | OOS PF at 2x costs |
|---|---|---|---|---|---|---|---|---|
| USDJPY | +111.4% | 28.9% | -9.0% | 1.49 | 485 | 1.80 | 1.60 | 1.45 |
| XAUUSD | +41.4% | 12.4% | -14.5% | 1.16 | 629 | 1.00 | 1.33 | 1.30 |
| Portfolio | +199.0% | 44.9% | -12.2% | 1.30 | 1114 | 2.02 | - | - |

The news block removes one USDJPY entry and no gold entries. Portfolio daily-return correlation: 0.01.

![Spec portfolio equity](results/spec_equity_portfolio.png)

### Guardian re-run (approximate)

Bar-level approximation: a position is closed at the bar open when an M15 bar opens more than 1.0 x ATR(14) from the
previous close, and trading halts if equity falls 3% from the Amsterdam day-start equity. Tick-level jumps cannot be
simulated on M15 bars, and the 3% limit is checked per symbol, not across the shared account.

| Series | Net return | Max DD | Profit factor | Trades | Gap exits | Daily-loss halts |
|---|---|---|---|---|---|---|
| USDJPY | +105.1% | -9.0% | 1.47 | 485 | 5 | 0 |
| XAUUSD | +42.8% | -14.5% | 1.16 | 629 | 2 | 0 |
| Portfolio | +192.9% | -12.2% | 1.30 | 1114 | - | - |

All configurations are in [results/summary_metrics.csv](results/summary_metrics.csv) (configs A-F, IS/OOS/FULL).

### Robustness

**Parameter sensitivity (+/-20%).** Four parameters (range length, stop multiple, entry-window length, and the target or
close-out time) were each varied by -20%, -10%, 0, +10%, +20%: 624 neighbouring parameter sets per symbol.

| Symbol | Neighbours with PF > 1 in IS | ... in OOS | Lowest OOS PF | Median OOS PF | Verdict |
|---|---|---|---|---|---|
| USDJPY | 100% | 100% | 1.20 | 1.40 | robust |
| XAUUSD | 99.8% | 100% | 1.09 | 1.34 | robust, thinner edge |

![USDJPY sensitivity](results/research_robust_heatmap_USDJPY.png)
![XAUUSD sensitivity](results/research_robust_heatmap_XAUUSD.png)

**Monte Carlo (10,000 runs, unfiltered USDJPY).**

| Series | Historical max DD | Shuffled order: median max DD | Shuffled: 5th-percentile max DD | Bootstrap: 5th-percentile max DD | Bootstrap: 5th-percentile net return | Bootstrap: chance of a loss |
|---|---|---|---|---|---|---|
| USDJPY | -9.7% | -14.5% | **-21.9%** | -25.0% | +13.1% | 1.8% |
| XAUUSD | -13.9% | -13.1% | **-20.1%** | -23.5% | -0.0% | 5.0% |
| Portfolio | -16.7% | -17.0% | **-25.1%** | -28.2% | +42.9% | 0.4% |

(Historical max DD here is measured on closed trades only, so it differs slightly from the bar-level figures above.)

Source tables: results/research_robust_*.csv and results/research_badhours_*.csv.

## Cost assumptions

| | Round trip | Breakdown |
|---|---|---|
| USDJPY | 0.012 JPY (1.2 pips) | 1.0 pip spread + commission, 0.1 pip slippage per side |
| XAUUSD | USD 0.40 | USD 0.30 spread + commission, USD 0.05 slippage per side |

Half the round trip is charged on every fill. A gap through the stop fills at the bar open. Swap is not modelled because
positions are always closed by 17:00 London, before the daily rollover. Both symbols stay profitable out-of-sample at
double costs.

## Caveats

- FX and gold data end on **2026-11-13**; the out-of-sample period is a **single year** (about 11.5 months).
- Research data are HistData M1 BID bars topped up with Dukascopy. Re-downloads from Dukascopy alone give slightly different numbers.
- Backtest fills use M15 bars: intrabar order of high and low is unknown (the stop is assumed to be hit before the target), and the live EA trades on ticks.
- Spreads are fixed in the backtest; real spreads widen at the London open, around news and on thin days.
- The hour/weekday filter and the news block were evaluated after the base strategy was chosen; the guardian is only approximated on bars.
- The forward test runs on demo accounts only.

## Repository layout

| Path | Contents |
|---|---|
| strategy.yaml, strategy.schema.json | Machine-readable specification and its JSON Schema |
| AGENTS.md | How an AI agent should implement, backtest and run the strategy |
| python/handover/ | Reference signal logic (signals.py) and bar backtester (engine.py) |
| python/backtest.py | Reproduces the results (metrics CSV, trade lists, equity charts) |
| python/fetch_data.py | Downloads M15 BID data from Dukascopy (optionally HistData); no data are bundled |
| mql5/TokyoLondonHandover.mq5 | MetaTrader 5 Expert Advisor (demo accounts only), including the risk guardian |
| mql5/experts/ | Sanitised archive of every EA version of this system and the LBProbe helper, with INDEX.md |
| tests/ | pytest on small committed M15 samples |
| calendar/news_calendar.csv | News events used by the block |
| results/ | Summary metrics, robustness tables and charts |
| docs/linux-mt5-setup.md | Step-by-step commands to run MT5 on Ubuntu 24.04 (Wine, Xvfb, systemd) |

## Quick start

    python -m venv .venv && . .venv/bin/activate
    pip install -r requirements.txt
    pytest -q
    python python/fetch_data.py --out data            # Dukascopy download, resumable per month
    python python/backtest.py --data data --out results_local
    python python/backtest.py --data data --out results_guardian --guardian

Running the EA on a Linux server: see [docs/linux-mt5-setup.md](docs/linux-mt5-setup.md).

Data sources: Dukascopy historical data feed (https://www.dukascopy.com/swiss/english/marketwatch/historical/) and
HistData.com free M1 data (https://www.histdata.com/download-free-forex-data/). Check their terms before use.

## Versioning

- Versions follow [semantic versioning](https://semver.org/): MAJOR.MINOR.PATCH, and each release has an annotated
  tag `vX.Y.Z` plus a GitHub Release.
- **The repo/strategy version always equals the release tag.** It is stored in `strategy.yaml` (`spec_version`,
  `strategy.version`) and `python/handover/__init__.py` (`__version__`).
- **The MQL5 EA version** (`#property version`, currently 1.06) **is bumped only when EA code changes.** Docs-only
  or Python-only changes leave it alone.
- No commit is made just to change version numbers. Version strings are updated inside the commit that carries the
  real change.
- Every change gets a [CHANGELOG.md](CHANGELOG.md) entry saying **what changed**, **why**, and the **backtest
  impact**.
- **Never** force-push, rewrite history, or delete tags or releases. Fix mistakes with a new follow-up version.

## Backtest data

- M15 price datasets (compressed and raw CSV): [data/m15/README.md](data/m15/README.md)
- 5-year OHLCV datasets (M5 / M15 / H1, compressed and raw CSV): [data/5y/README.md](data/5y/README.md)
