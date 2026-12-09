# Changelog

All notable changes to the Tokyo-London Handover Breakout are recorded here. Versions follow semantic versioning
(see the "Versioning" section in README.md and AGENTS.md). The repo version and the MQL5 EA version are listed
separately because the EA carries its own `#property version` number.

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

[v1.0.2]: https://github.com/Black-Moon-Grp/tokyo-london-handover/releases/tag/v1.0.2
[v1.0.1]: https://github.com/Black-Moon-Grp/tokyo-london-handover/releases/tag/v1.0.1
[v1.0.0]: https://github.com/Black-Moon-Grp/tokyo-london-handover/releases/tag/v1.0.0
