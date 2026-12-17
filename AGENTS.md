# AGENTS.md - instructions for AI agents and bots

This file tells an AI agent how to implement, backtest and run the **Tokyo-London Handover Breakout**.
The single source of truth for rules and parameters is [strategy.yaml](strategy.yaml). If this file and the YAML ever
disagree, the YAML wins; report the conflict. The Python code in python/handover/ is the reference implementation the YAML
was verified against.

**Demo accounts only unless a human explicitly approves live trading. Never commit or print credentials, account numbers or
server logins.**

## 1. Inputs and outputs

| Input | Format |
|---|---|
| Price data | M15 OHLC **BID** bars per symbol, UTC timestamps = bar open time. Files: data/<SYM>_M15.csv.gz (columns time,open,high,low,close) |
| News calendar | calendar/news_calendar.csv: event_utc (ISO-8601 with offset), currency, event, source, local, pre_min, post_min |
| Account state (live) | equity, balance, open positions, deal history for today, symbol min lot / volume step / contract size |
| Supervisor overrides (live, optional) | ad-hoc news blocks / block_all, halt clear |

| Output | Format |
|---|---|
| Backtest | metrics.csv (net %, CAGR, max DD, PF, win rate, trades, Sharpe, % profitable months, avg R) per symbol and IS/OOS/FULL; trades_<SYM>.csv; equity PNGs |
| Live journal | one trades.csv per account with the columns listed in strategy.yaml journal.columns |
| Live heartbeat | state file with per-symbol status, range, position, halt flag, day-start equity |
| Guardian events | append-only log of gap exits, day starts, halts, halt clears |

## 2. Implement the signal (step by step)

For each symbol and each London calendar date D (Monday-Friday):

1. Convert every bar's UTC open time to Europe/London. Use a tz database (zoneinfo, pytz, MQL5 needs its own DST rules: last Sunday of March/October at 01:00 UTC).
2. **Range:** take bars with London open time in [00:00, 07:00) on D (00:00 ... 06:45). range_high = max(high), range_low = min(low). If there are fewer than 8 bars or high <= low: no trade on D.
3. **Entry window:** from 07:00:00 to 11:59:59 London on D. Arm a buy stop at range_high and a sell stop at range_low (one-cancels-other).
4. **Blocks** (entries only, positions are never closed by these):
   - USDJPY: if the current time in Europe/Amsterdam has hour == 10 or weekday == Tuesday, do not enter.
   - News: if now is inside [event - pre_min, event + post_min] of any event whose currency is in the symbol's news_currencies, do not enter. In bar backtests, block a bar if [open, open + 15 min) overlaps the window.
   - A block suspends the order; it does not cancel the day. After the block, if price is already beyond a level, enter at the current price.
5. **Trigger:** long when price >= range_high, short when price <= range_low. Backtest fill: buy at max(bar open, level), sell at min(bar open, level); if both levels are hit inside one bar, take the one nearer the open. Live: market order when bid crosses (buy fills at ask).
6. **Stop:** long stop = range_low, short stop = range_high. Attach it to the order/position.
7. **Target:** USDJPY none. XAUUSD: tp = fill + side x 1.0 x |fill - stop| using the **actual** fill.
8. **Size:** risk = 1% x equity. units = risk / (|fill - stop| in account currency per unit); cap units so notional <= leverage_cap x equity; floor to volume step. Below min lot: see section 6.
9. **One trade per symbol per London day**, even if the first was stopped out within minutes.
10. **Time exit:** close at market at 17:00 London (and on any London date change).

Backtest specifics (match exactly to reproduce results/): signal levels computed on bar i are live in bar i+1; inside a
bar the stop is checked before the target and also on the entry bar; a gap through the stop fills at the bar open;
each fill pays half the round-trip cost (USDJPY 0.012, XAUUSD 0.40 price units); start equity 100,000 USD; fractional units.

## 3. Risk guardian (part of the strategy)

Run the guardian on every tick or timer event (at least once per second live), **before** any entry logic.

**Gap exit.** For each open position close at market immediately (reason gap_exit) if any of these hold:
- price is beyond the stop by more than max(spread, 0.1 x ATR(14, M15)) (the stop was skipped by a gap);
- |bid - previous bid| > 1.0 x ATR(14, M15) (tick jump);
- at a new M15 bar: |open(current bar) - close(previous bar)| > 1.0 x ATR(14, M15) (bar-open gap; covers weekend and session gaps).

ATR(14) = simple average of true range over the last 14 **completed** M15 bars. Log the threshold and the jump size.

**Daily loss limit.**
1. At the first check after 00:00 Europe/Amsterdam, store day_start_equity = equity (balance + floating) and persist it, so a restart during the day keeps the same baseline.
2. day_loss = (day_start_equity - equity) / day_start_equity. If day_loss >= 3%: close all strategy positions at market, cancel pending orders, set halted = true.
3. Persist the halt in at least two places (for example halt.json plus a platform global variable). On every start, if either exists, stay halted.
4. Never clear the halt automatically. Clearing needs a human/supervisor who has (a) written a root-cause analysis, (b) re-run the backtest with the same IS/OOS split, >= 300 trades and 2x-cost rules, and (c) explicitly cleared it (reference EA: delete halt.json **and** create clear_halt.txt, then restart).
5. While halted, keep writing the heartbeat and refuse every entry.

The headline backtest excludes the guardian. python/backtest.py --guardian gives a bar-level approximation.

**EA v1.06 notes (1.06 = 1.05 plus the outage/gap guard, see CHANGELOG v1.4.0).**
- Minimum-lot policy: default `MinLotPolicy=1` sends a real order at max(1%-risk lots, minimum lot) and logs the actual
  % risk. On a $1,000 account gold's 0.01 lot risks about 4.8% (median). `MinLotPolicy=0` uses shadow trades instead when
  the minimum lot would risk more than 1.5%.
- Single-instance lock: only the newest EA instance per account label runs; older duplicates remove themselves.
- Gap exits on CPI/NFP jumps and weekend opens are intended (user rule).
- A halt never auto-resumes; it needs a review by Red or the user, then the manual clear (`halt.json` deleted **and**
  `clear_halt.txt` created, restart). The webhook alert for a halt is sent by an external watchdog, not by the EA; never
  put the webhook URL or secret in this repository.
- Server-time guard (1.05): no range building or entries until the terminal is connected, TimeCurrent is within 120 s of
  TimeTradeServer and the offset is a whole/half hour in -12..+14 h. Guardian exits stay active. Tester-only inputs
  `TestGuardFault` / `TestGuardFaultFromUTC` / `TestGuardFaultToUTC` / `TestGuardBypass` simulate failures (off by default,
  ignored live).


## 4. Backtest procedure

    pip install -r requirements.txt
    pytest -q                                         # signal + schema tests on committed samples
    python python/fetch_data.py --out data            # resumable; per-month chunks in data/chunks/
    python python/backtest.py --data data --out results_local            # exact spec (filter + news)
    python python/backtest.py --data data --out r_base --no-news --no-hour-filter   # research baseline
    python python/backtest.py --data data --out r_2x --cost-mult 2       # cost stress
    python python/backtest.py --data data --out r_guard --guardian       # guardian approximation

Acceptance rules for any change (same as the research): IS PF >= 1, OOS PF >= 1, >= 300 trades over the full window,
OOS PF >= 1 at 2x costs, and a +/-20% parameter neighbourhood that stays profitable. Pick any new filter on IS only.
On the research data the baseline must give USDJPY 632 trades / +79.45% and XAUUSD 629 trades / +41.40% (FULL);
Dukascopy-only data will differ slightly.

## 5. Running it live (demo)

Reference: mql5/TokyoLondonHandover.mq5 (one EA instance trades both symbols; attach to any chart, e.g. USDJPY M15).

1. Use a **demo** account. The EA refuses to start on a non-demo account; keep that guard.
2. Set inputs: RiskPct=1.0, MinLotPolicy, FilesDir (per account), AccountLabel (a free-text label, **never** the account number), guardian inputs (GapATRMult=1.0, SLGapATRMult=0.1, DailyLossPct=3.0).
3. Provide the news windows file (MQL5/Files/<NewsFile>): one line per window start_utc_epoch,end_utc_epoch,SYMBOLS where SYMBOLS is ALL or e.g. USDJPY, built from calendar/news_calendar.csv (pre/post minutes applied, rounded out to whole M15 bars). If the file is missing or empty the EA reports news_file_ok=false; treat that as a reason not to trade.
4. Run the terminal under a watchdog that restarts it if it dies or the heartbeat is older than 10 minutes.
5. Check once a day (or on error): heartbeat age, halted flag, today's trades vs expectations (slippage, spread).

## 6. Edge cases

| Case | Required behaviour |
|---|---|
| DST change (UK/EU) | Range and window follow London local time; on change days the UTC times shift by 1 h. Amsterdam stays London + 1 h. |
| US/EU DST mismatch weeks | US releases move to 12:30 London; the block (from 12:15) is still after the entry window. Use the calendar's UTC times, never assumed local times. |
| Japan | No DST; the range covers 09:00-16:00 JST in UK winter and 08:00-15:00 JST in UK summer. |
| Broker server time vs London | Never use server time as session time. Convert server time to UTC (live: TimeGMT(); tester: server is usually GMT+2/+3 following US DST) and then to London. |
| Holidays / thin days | No explicit holiday filter. Fewer than 8 range bars -> no trade. Expect wide spreads on 24-26 Dec, 31 Dec-2 Jan and US/UK/JP holidays; the spread check below applies. |
| Partial sessions | Early closes or missing bars: if the 17:00 London close-out bar is missing, close at the first available price after 17:00. |
| Gaps | A gap through a level fills at the gap price (worse). Gap through the stop: close at market (guardian). |
| Late start / restart | Do not chase a breakout that happened in an unblocked bar while offline; skip the day. |
| Duplicate orders | Persist "in trade" state **before** sending the order. Before each entry, check open positions and today's deal history for the strategy's magic number/tag. Never open a second trade on the same London day. Allow only one bot instance per account. |
| Min lot | Default: trade the minimum lot and log the actual % risk. Alternative: shadow-trade if min-lot risk > 1.5%. Always log pct_risk. |
| Spread spikes | Do not enter if the quote is stale (> 5 min old). Log spread at entry; flag entries with spread > 3x the backtest assumption (USDJPY > 3.6 pips, XAUUSD > USD 1.20) for review. |
| Order rejected | Mark the day done with the return code; do not retry blindly (check whether a position exists first). |
| Stop too close / invalid | If the stop would be on the wrong side of the current price, skip the day. |
| Calendar ends | Refuse new entries when calendar/news_calendar.csv does not cover today (it currently ends 2027-04-13). |
| Halted | No entries at all until a human clears the halt as described in section 3. |

## 7. Pre-trade checklist (every trading day before 07:00 London)

- [ ] Account is a demo account (or a human approved live trading in writing).
- [ ] Not halted (no halt.json / halt flag) and day_start_equity for today is set.
- [ ] Clock: UTC time is correct; London and Amsterdam offsets match the tz database for today.
- [ ] News calendar covers today; today's block windows are loaded (news_file_ok = true).
- [ ] Both symbols have quotes, volume min/step/contract size read from the broker, and spreads are normal.
- [ ] No open strategy position and no deal for today's London date (or the state file agrees with the broker).
- [ ] Only one bot instance is attached to the account; watchdog and heartbeat are running.
- [ ] USDJPY: today is not Tuesday (Amsterdam); remember 10:00-10:59 Amsterdam is blocked.
- [ ] Journal file is writable; yesterday's trades were logged with all columns.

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

### Release checklist

1. Make the change in one commit together with its CHANGELOG.md entry (what / why / backtest impact).
2. Set `strategy.yaml` `spec_version` and `strategy.version` and `python/handover/__init__.py` `__version__`
   to the new release version in that same commit. Bump the EA `#property version` only if EA code changed.
3. Run `pytest -q` and a secret scan (gitleaks on the folder and history).
4. Push `main` normally (never force-push).
5. Create an **annotated** tag `vX.Y.Z` on that commit, push the tag, and create a GitHub Release from it.
6. **Backup:** write a full git bundle with all refs and tags and verify it:
   `mkdir -p /workspace/trading-research/repo-backups && git bundle create /workspace/trading-research/repo-backups/tokyo-london-handover-vX.Y.Z.bundle --all && git bundle verify /workspace/trading-research/repo-backups/tokyo-london-handover-vX.Y.Z.bundle`
