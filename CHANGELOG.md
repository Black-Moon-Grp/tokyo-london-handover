# Changelog

All notable changes to the Tokyo-London Handover Breakout are recorded here. Versions follow semantic versioning
(see the "Versioning" section in README.md and AGENTS.md). The repo version and the MQL5 EA version are listed
separately because the EA carries its own `#property version` number.

## [v1.4.1] - 2026-12-22

Docs-only release (EA stays 1.06).

- **What changed:** added [docs/linux-mt5-setup.md](docs/linux-mt5-setup.md), the exact commands used to run two MT5 demo
  terminals on Ubuntu 24.04 (WineHQ, 2 GB swap, Xvfb, offline wine-mono 10.4.1, MT5 install incl. the download.mql5.com 403
  workaround, two isolated instances, startup.ini template, systemd services and timer, log reading, pitfalls). Linked from README.
- **Why:** make the Linux deployment reproducible. All credentials, IPs and account numbers are placeholders.
- **Backtest impact:** none.

## [v1.4.0] - 2026-12-17

EA reliability release (EA v1.06).

- **Root cause of the missed entries on 16 and 17 Dec 2026:** the host machine running both demo terminals was paused, so the
  terminals and the EA did not run at all during the London entry window. The host platform log records "box pause detected"
  for 287.7 min on 16 Dec (10:44:54-15:32:46 Tehran = 07:14-12:02 London) and 290.8 min on 17 Dec (10:44-15:35 Tehran =
  07:14-12:05 London). Both terminals' expert logs have no lines inside those windows, and on resume both logged a lost
  connection within milliseconds of each other. Every expected entry fell inside a pause: 16 Dec USDJPY long 08:00 London and
  XAUUSD short 09:30 London; 17 Dec USDJPY long 07:06 London and XAUUSD long 07:25 London. The "stalled ticks" seen on 17 Dec
  were the pause itself.
- **EA defects found (they did not cause these misses):** the missed-breakout check ran only once, at arm time, and only on
  completed M15 bars; at 12:00 London the note "no breakout 07:00-12:00 London" was written without checking price data;
  skipped entries (news block, USDJPY filter, stale quote, time guard) were not logged; a late arm could accept the side
  opposite to the backtest's.
- **What changed in EA 1.06:**
  - Outage detection: the EA not running for more than 30 s (host pause), disconnect, stalled `TimeCurrent`, or a symbol quote older than 300 s.
  - After every outage, and when arming late, the gap is re-checked on M1 bars (blocked minutes skipped). No breakout: stay armed.
    Breakout in an earlier M15 bar: "missed - not chased", because the backtest entered in that bar. Breakout in the current M15 bar:
    entry still allowed until that bar ends, same side only.
  - The end-of-window note comes from an M1 scan of 07:00-12:00 London; "no breakout" is written only if none is found.
  - Every skipped or rejected entry is logged with its reason in `entry_events.csv`.
  - Guardian (gap exit, 3% daily halt with persistence and manual clear, 17:00 London flat), strategy rules, hours, server-time logic and sizing are unchanged.
- **Verification:** compiles with 0 errors. Strategy Tester replay (real ticks, live news blocks) of 16 Dec: uninterrupted, USDJPY long
  08:00 London and XAUUSD short 09:30 London; with the real pause replayed, no entry (the window had closed on resume) but correct
  "not entered" notes. Short pauses: catch-up entry inside the same M15 bar, "missed - not chased" once the bar has passed.
  17 Dec was checked with a tick simulation on broker data (the tester excludes the current day). The Python 3-year reproduction is
  unchanged (USDJPY PF 1.472 / 486 trades; XAUUSD PF 1.158 / 629 trades). The guardian tester cases give identical trades and events.
- **Limitation:** if the host is paused for the whole entry window, no EA version can enter; the host must stay awake during
  07:00-17:00 London on trading days.
- **Files:** `mql5/experts/LondonBreakoutLive_v1.06.mq5` (new, sanitised like the earlier versions) and `mql5/TokyoLondonHandover.mq5`
  updated to sanitised 1.06. `strategy.yaml` and `python/handover/__init__.py` set to 1.4.0; `ea_version` 1.06.

## [v1.3.0] - 2026-12-16

Content release: archive of every expert of this system (no EA code change; EA stays at 1.05).

- **What changed:** new folder `mql5/experts/` with sanitised sources of every distinct EA/script version found, plus `mql5/experts/INDEX.md`
  listing each file, its version, the account label it ran on, original and sanitised SHA-256, and what was sanitised:
  `LondonBreakoutLive_v1.03.mq5` (live, demo1k), `LondonBreakoutLive_v1.04.mq5` (live, demo100k backup / tester),
  `LondonBreakoutLive_v1.05.mq5` (live, demo100k), `TokyoLondonHandover_v1.03.mq5` (repo EA as released in v1.0.0),
  `LBProbe_v1.00.mq5` (read-only probe helper) and `LBProbe_v1.00_pre_syncwait.mq5` (earlier probe build).
  `mql5/TokyoLondonHandover.mq5` is unchanged.
- **Sanitising:** same approach as the existing repo 1.05 copy: local paths removed from comments, default account labels
  neutralised to `demo`, account login and server no longer written to `state.json`, `halt.json`, the init log or the probe output.
  No EA logic changed. No compiled `.ex5` binaries committed.
- **Why:** user request (16 Dec 2026, 10:22 Tehran) to put all experts of this trading system in the repo.
- **Backtest impact:** none. `strategy.yaml` and the Python `__version__` set to 1.3.0.

## [v1.2.0] - 2026-12-09

EA fix release (EA v1.05).

- **What changed:** `mql5/TokyoLondonHandover.mq5` gets a minimal server-time guard. No Asian range is built and no new
  entry is made until (a) the terminal is connected (`TERMINAL_CONNECTED`) and (b) a fresh tick exists (`TimeCurrent`
  within 120 s of `TimeTradeServer`) giving a sane server offset (`TimeTradeServer - TimeGMT` is a whole or half hour
  within -12..+14 h). Once the guard clears, a range that was built before a restart, or with a different offset, is
  rebuilt from bars (the existing "breakout before the EA was armed is not chased" check then runs as on any restart).
  Guardian exits are not gated: gap exit at 1.0 x ATR(14, M15), the 3% daily-loss halt with persisted `halt.json`,
  close by ticket, and the 17:00 London flat. Each block and clear is logged as `time_guard_block` / `time_guard_clear`
  in `guardian_events.csv`, and `state.json` gains `time_guard_ok`. New tester-only inputs (off by default, ignored
  live): `TestGuardFault` (1 disconnected, 2 stale tick, 3 pre-sync offset 0 + stale tick, 4 offset +2:17, 5 offset
  +15 h), `TestGuardFaultFromUTC`, `TestGuardFaultToUTC`, `TestGuardBypass`. Version strings 1.05. Sizing (1% risk,
  gold minimum-lot logic), sessions, news block and journal are unchanged. `strategy.yaml` and the Python `__version__`
  set to 1.2.0.
- **Why:** before the terminal syncs, server time equals GMT, so the measured offset is 0. A terminal restart between
  07:00 and 12:00 London could then build the range from bars shifted by the real offset (2-3 h) and trade on it.
- **Backtest / tester impact:** no change to the Python backtest. MT5 strategy tester, real ticks, USDJPY+XAUUSD,
  2026-09-01..2026-11-14, $100k: EA 1.04 and 1.05 give byte-identical journals (75 trades, final balance 111,463.40).
  Simulated start at 09:00 London on 2026-10-30 (pre-sync fault until 09:00 UTC): 1.05 blocks, then arms the same
  ranges as the normal run (USDJPY 157.118-157.747, XAUUSD 3964.90-4013.77) and takes the same two trades at the same
  R; with the guard bypassed (1.04 behaviour) the ranges are wrong (USDJPY high 157.899, XAUUSD 3987.38-4026.40) and
  XAUUSD enters at 07:00 London on the wrong range. With a zero/insane/out-of-range offset or a stale tick all day, no
  strategy entry is made while a forced position is still closed by the gap exit (2026-09-11), the daily-loss halt
  (2026-09-04, limit lowered to 0.1%) and the 17:00 London flat (2026-09-08). While the offset is wrong the journal's
  exit time is shifted by the same error (unchanged 1.04 logging).

## [v1.1.0] - 2026-12-09

EA sync release (EA v1.04).

- **What changed:** `mql5/TokyoLondonHandover.mq5` replaced by the current live EA (source v1.03, version string set to
  1.04), sanitised. The EA now includes: gold sizing lots = max(1%-risk lots, 0.01 lot) with the actual % risk logged;
  the single-instance lock; the risk guardian with gap exit at 1.0 x ATR(14, M15) (tick jump, M15 bar-open gap, and the
  past-stop rule: price beyond the SL by more than max(spread, 0.1 x ATR)), and a 3% Amsterdam-day daily-loss halt that is
  persisted (`halt.json` + terminal global variable) and cleared only manually. The halt webhook alert is sent by an
  external watchdog script, not by the EA; neither the webhook URL nor the secret path is in this repository.
  Sanitisation removed the account login and server name from the status and halt JSON and from the startup log line,
  local `/workspace` paths from comments, and the `demo1k` folder/label defaults (now `LB\\demo` / `demo`).
  Documented the guardian and these EA behaviours in README.md, strategy.yaml (risk_guardian) and AGENTS.md.
  `strategy.yaml` and the Python `__version__` set to 1.1.0.
- **Why:** approved sync so the repository EA matches the live EA (apart from sanitisation) and the guardian is documented.
- **Backtest / tester impact:** no change to the Python backtest results. Strategy-tester guardian checks (forced
  positions): 2024-04-29 gap exit +0.43R; 2024-07-11 gap exit -0.46R; 2024-10-25 (weekend open) gap exit -0.22R; the
  2024-08-02 weekend open did not trigger a gap exit; a forced halt (limit lowered to 0.5%) closed the open position and
  halted trading. The past-stop ("through SL") exit was only checked by reading the code, not in the tester.
  On the $1,000 demo account gold's minimum 0.01 lot risks about 4.8% (median) per trade instead of 1%.
  Gap exits on CPI/NFP jumps and weekend opens are intended (user rule). A halt never auto-resumes: it needs a review
  by Red or the user.

## [v1.0.2] - 2026-12-09

Docs/policy release (EA stays v1.03, EA code unchanged).

- **What changed:** rewrote the versioning policy in this CHANGELOG and in the Versioning sections of README.md and
  AGENTS.md: the repo/strategy version always equals the release tag; the EA `#property version` is bumped only
  when EA code changes; no commit is made just to change version numbers. Added a release checklist to AGENTS.md,
  including a backup step: after every release write a full git bundle (`git bundle create <file> --all`) to
  `/workspace/trading-research/repo-backups/tokyo-london-handover-<tag>.bundle` and verify it with
  `git bundle verify`. Set `strategy.yaml` `spec_version` and `strategy.version` and the Python
  `__version__` to 1.0.2 to match this tag.
- **Why:** supervisor decision to make the repo version track the release tag and to stop number-only commits,
  and to keep an offline backup of the repository after each release.
- **Backtest impact:** none.

## [v1.0.1] - 2026-12-09

Docs-only release.

- **What changed:** added this CHANGELOG and a "Versioning" section to README.md and AGENTS.md. No strategy rule,
  parameter, code or data changed.
- **Why:** to record the versioning rule for this repository.
- **Version strings:** no alignment needed. At v1.0.0 the repo/strategy version was already 1.0.0
  (`strategy.yaml` `spec_version` and `strategy.version`, `python/handover/__init__.py`) and the EA was already
  v1.03 (`#property version "1.03"`).
- **Backtest impact:** none.

## [v1.0.0] - 2026-12-09

Initial release (commit 0f31033, EA v1.03).

- **What changed:** first packaged version of the approved strategy: README, AGENTS.md, `strategy.yaml` +
  `strategy.schema.json`, reference Python backtester and Dukascopy download script, MQL5 EA (demo only) including
  the risk guardian (gap exit at 1.0 x ATR(14,M15); 3% daily loss on the Amsterdam day closes all positions and
  sets a persistent halt), pytest sample tests, news calendar, results tables and charts.
- **Why:** to put the approved strategy in a form any AI or bot can implement, backtest and run.
- **Backtest impact:** the packaged Python code reproduces the research figures exactly on the research data
  (USDJPY 632 trades / +79.5% unfiltered, 486 / +106.1% with the hour/Tuesday filter; XAUUSD 629 / +41.4%;
  portfolio +153.5%, max DD -16.7%, Sharpe 1.61). The guardian is not included in these headline results.

[v1.1.0]: https://github.com/Black-Moon-Grp/tokyo-london-handover/releases/tag/v1.1.0
[v1.0.2]: https://github.com/Black-Moon-Grp/tokyo-london-handover/releases/tag/v1.0.2
[v1.0.1]: https://github.com/Black-Moon-Grp/tokyo-london-handover/releases/tag/v1.0.1
[v1.0.0]: https://github.com/Black-Moon-Grp/tokyo-london-handover/releases/tag/v1.0.0
