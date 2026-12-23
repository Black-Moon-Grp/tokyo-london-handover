# M15 backtest price data

OHLC bars, 15-minute timeframe, timestamps in UTC. Each file is provided compressed (`compressed/*.csv.gz`) and uncompressed (`raw/*.csv`); contents are identical.

| File | Symbol | First bar (UTC) | Last bar (UTC) | Bars | Compressed | Uncompressed | Source |
|---|---|---|---|---|---|---|---|
| BTCUSDT_M15.csv | BTCUSDT | 2023-06-01 00:00:00 | 2026-12-08 23:45:00 | 123552 | 1.93 MB | 7.27 MB | Binance spot |
| DOW_M15_1y.csv | DOW | 2025-11-02 23:00:00 | 2026-11-13 21:00:00 | 23602 | 0.37 MB | 1.49 MB | Dukascopy CFD proxy US30 |
| ETHUSDT_M15.csv | ETHUSDT | 2023-06-01 00:00:00 | 2026-12-08 23:45:00 | 123552 | 1.65 MB | 6.75 MB | Binance spot |
| EURUSD_M15.csv | EURUSD | 2023-06-01 00:00:00 | 2026-11-13 21:45:00 | 84857 | 0.87 MB | 4.66 MB | HistData/Dukascopy |
| GBPUSD_M15.csv | GBPUSD | 2023-06-01 00:00:00 | 2026-11-13 21:45:00 | 84839 | 0.89 MB | 4.66 MB | HistData/Dukascopy |
| NASDAQ_M15_1y.csv | NASDAQ | 2025-06-01 22:00:00 | 2026-11-13 21:00:00 | 33340 | 0.57 MB | 2.09 MB | Dukascopy CFD proxy USTEC |
| USDJPY_M15.csv | USDJPY | 2023-06-01 01:00:00 | 2026-11-13 21:45:00 | 84822 | 0.93 MB | 4.66 MB | HistData/Dukascopy |
| XAUUSD_M15.csv | XAUUSD | 2023-06-01 01:00:00 | 2026-11-13 21:45:00 | 80677 | 1.11 MB | 4.77 MB | HistData/Dukascopy |
