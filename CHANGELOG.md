# Changelog

All notable changes to the Tokyo-London Handover Breakout are recorded here. Versions follow semantic versioning
(see the "Versioning" section in README.md and AGENTS.md). The repo version and the MQL5 EA version are listed
separately because the EA carries its own `#property version` number.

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

[v1.0.1]: https://github.com/Black-Moon-Grp/tokyo-london-handover/releases/tag/v1.0.1
[v1.0.0]: https://github.com/Black-Moon-Grp/tokyo-london-handover/releases/tag/v1.0.0
