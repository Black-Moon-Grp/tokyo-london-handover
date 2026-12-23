# 5-year OHLCV market datasets

OHLCV bars covering a 5-year window (`2021-12-23` through `2026-12-22` UTC), standardized to `ts,open,high,low,close,volume` with UTC bar-open timestamps, sorted ascending, deduplicated, and verified for OHLC integrity (`high >= max(open, close)`, `low <= min(open, close)`, no NaNs).

Each dataset is provided both compressed (`compressed/*.csv.gz`, total ~25.48 MB) and uncompressed (`raw/*.csv`, total ~102.60 MB); compressed and uncompressed files are verified byte-for-byte identical.

| File | Symbol | TF | First bar (UTC) | Last bar (UTC) | Bars | Compressed | Uncompressed | Source |
|---|---|---|---|---|---|---|---|---|
| XAUUSD_M5_5y.csv | XAUUSD | M5 | 2021-12-23 00:00:00 | 2026-12-22 23:55:00 | 345,577 | 4.43 MB | 19.13 MB | HistData M1 + Dukascopy M1 BID |
| XAUUSD_M15_5y.csv | XAUUSD | M15 | 2021-12-23 00:00:00 | 2026-12-22 23:45:00 | 115,201 | 1.57 MB | 6.38 MB | HistData M1 + Dukascopy M1 BID |
| EURUSD_M5_5y.csv | EURUSD | M5 | 2021-12-23 00:00:00 | 2026-12-22 23:55:00 | 364,021 | 3.48 MB | 18.63 MB | HistData M1 + Dukascopy M1 BID |
| GBPUSD_M5_5y.csv | GBPUSD | M5 | 2021-12-23 00:00:00 | 2026-12-22 23:55:00 | 363,747 | 3.59 MB | 18.61 MB | HistData M1 + Dukascopy M1 BID |
| USDJPY_M15_5y.csv | USDJPY | M15 | 2021-12-23 00:00:00 | 2026-12-22 23:45:00 | 121,288 | 1.33 MB | 6.21 MB | HistData M1 + Dukascopy M1 BID |
| BTCUSD_M15_5y.csv | BTCUSD | M15 | 2021-12-23 00:00:00 | 2026-12-22 23:45:00 | 175,224 | 3.82 MB | 10.99 MB | Coinbase Exchange (BTC-USD spot) |
| BTCUSD_H1_5y.csv | BTCUSD | H1 | 2021-12-23 00:00:00 | 2026-12-22 23:00:00 | 43,814 | 1.00 MB | 2.77 MB | Coinbase Exchange (BTC-USD spot) |
| ETHUSD_M15_5y.csv | ETHUSD | M15 | 2021-12-23 00:00:00 | 2026-12-22 23:45:00 | 175,223 | 3.45 MB | 10.46 MB | Coinbase Exchange (ETH-USD spot) |
| SOLUSD_M15_5y.csv | SOLUSD | M15 | 2021-12-23 00:00:00 | 2026-12-22 23:45:00 | 175,219 | 2.81 MB | 9.42 MB | Coinbase Exchange (SOL-USD spot) |

## Notes & caveats

- **FX & Gold (`XAUUSD`, `EURUSD`, `GBPUSD`, `USDJPY`)**: Built from HistData.com M1 BID data (EST UTC-5 converted to UTC) through `2026-11-13 21:58 UTC`, topped up with Dukascopy M1 BID data (`2026-11-15` through `2026-12-22 23:59 UTC`), then resampled (`label="left", closed="left"`) to M5 and M15. `XAUUSD_M5_5y` and `XAUUSD_M15_5y` are resampled from the exact same M1 series. Because HistData M1 ASCII files store `0` for volume, `volume` is `0` through `2026-11-13` and reflects Dukascopy tick/liquidity volume from `2026-11-15` onward. Maximum gap across FX/Gold is ~3 days (standard holiday weekends).
- **Crypto (`BTCUSD`, `ETHUSD`, `SOLUSD`)**: Direct USD spot OHLCV bars from Coinbase Exchange (`BTC-USD`, `ETH-USD`, `SOL-USD`), ~99.96% bar completeness over 5 years. The largest gap is 6 hours (`2025-10-25 15:00–21:00 UTC`, exchange maintenance), with 2–4 maintenance gaps > 2h across the 5-year span.
