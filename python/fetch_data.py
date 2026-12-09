"""Download M15 BID bars for USDJPY and XAUUSD (no data is bundled with the repo).

Primary source : Dukascopy public datafeed, 1-minute BID candles per day
                 https://datafeed.dukascopy.com/datafeed/<SYM>/<YYYY>/<MM-1>/<DD>/BID_candles_min_1.bi5  (LZMA, big-endian
                 records: int32 seconds-from-midnight-UTC, int32 open, close, low, high (price x point), float32 volume).
Optional source: HistData.com "Generic ASCII" M1 files (https://www.histdata.com/download-free-forex-data/), timestamps are
                 EST = fixed UTC-5 without DST, BID prices. Pass --histdata-dir with the extracted DAT_ASCII_<SYM>_M1_<YYYY>.csv
                 files to use them first and top up with Dukascopy afterwards (this is how the research data were built).

Research note: the published results used HistData M1 to ~2026-11 plus Dukascopy top-up (FX data end 2026-11-13).
Re-downloads from Dukascopy alone give slightly different bars, so expect small differences in the metrics.

Checkpointing: every day is cached under <out>/chunks/<SYM>/<YYYY-MM>.csv (one file per month, written atomically after the
whole month is fetched). Re-running skips finished months; only missing months are fetched.

Usage: python python/fetch_data.py --out data [--start 2023-06-01] [--end 2026-11-14] [--symbols USDJPY XAUUSD]
Output: <out>/<SYM>_M15.csv.gz  (UTC index 'time', columns open,high,low,close; bar label = bar open time)
"""
import argparse, glob, lzma, os, struct, time, urllib.request, urllib.error
import numpy as np, pandas as pd

POINT = {"USDJPY": 1e3, "XAUUSD": 1e3, "EURUSD": 1e5, "GBPUSD": 1e5}
UA = {"User-Agent": "Mozilla/5.0 (research backtest downloader)"}


def get(url, tries=4):
    for i in range(tries):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            time.sleep(3 + 5 * i)
        except Exception:
            time.sleep(3 + 5 * i)
    raise RuntimeError(f"failed after {tries} tries: {url}")


def duka_day(sym, day):
    url = f"https://datafeed.dukascopy.com/datafeed/{sym}/{day.year}/{day.month - 1:02d}/{day.day:02d}/BID_candles_min_1.bi5"
    raw = get(url)
    if not raw:
        return None
    b = lzma.decompress(raw); n = len(b) // 24
    a = np.array(struct.unpack(">" + "iiiiif" * n, b[: n * 24]), dtype=float).reshape(n, 6)
    idx = pd.Timestamp(day, tz="UTC") + pd.to_timedelta(a[:, 0], unit="s")
    p = POINT[sym]
    df = pd.DataFrame({"open": a[:, 1] / p, "close": a[:, 2] / p, "low": a[:, 3] / p, "high": a[:, 4] / p, "vol": a[:, 5]}, index=idx)
    return df[df.vol > 0][["open", "high", "low", "close"]]   # drop flat no-trade minutes (weekends/holidays)


def duka_month(sym, month, out, end, pause):
    path = os.path.join(out, "chunks", sym, f"{month}.csv")
    if os.path.exists(path):
        d = pd.read_csv(path, index_col=0, parse_dates=True); d.index = pd.to_datetime(d.index, utc=True); return d
    days = [d for d in pd.date_range(month.start_time, month.end_time.normalize(), freq="D") if d < end and d.weekday() != 5]
    parts = []
    for day in days:
        x = duka_day(sym, day.date())
        if x is not None and len(x):
            parts.append(x)
        time.sleep(pause)
    d = pd.concat(parts) if parts else pd.DataFrame(columns=["open", "high", "low", "close"])
    if month.end_time < end:   # only cache complete months
        os.makedirs(os.path.dirname(path), exist_ok=True); tmp = path + ".tmp"; d.to_csv(tmp); os.replace(tmp, path)
    return d


def histdata(sym, folder):
    files = sorted(glob.glob(os.path.join(folder, f"*{sym}*M1*.csv"))) + sorted(glob.glob(os.path.join(folder, f"{sym}_20*.csv")))
    if not files:
        return None
    d = pd.concat([pd.read_csv(f, sep=";", header=None, names=["ts", "open", "high", "low", "close", "v"]) for f in files])
    d.index = (pd.to_datetime(d.ts, format="%Y%m%d %H%M%S") + pd.Timedelta(hours=5)).dt.tz_localize("UTC")  # EST -> UTC
    d = d[["open", "high", "low", "close"]].sort_index()
    return d[~d.index.duplicated()]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="data")
    ap.add_argument("--symbols", nargs="+", default=["USDJPY", "XAUUSD"])
    ap.add_argument("--start", default="2023-06-01")   # 6 months warm-up before the 2023-12-01 test start (not needed by the rules)
    ap.add_argument("--end", default="2026-11-14")
    ap.add_argument("--histdata-dir", default=None)
    ap.add_argument("--pause", type=float, default=0.5, help="seconds between requests (be polite)")
    a = ap.parse_args()
    start, end = pd.Timestamp(a.start, tz="UTC"), pd.Timestamp(a.end, tz="UTC")
    os.makedirs(a.out, exist_ok=True)
    for sym in a.symbols:
        m1 = histdata(sym, a.histdata_dir) if a.histdata_dir else None
        top_from = start if m1 is None or not len(m1) else m1.index[-1] + pd.Timedelta(minutes=1)
        parts = [m1[(m1.index >= start) & (m1.index < end)]] if m1 is not None else []
        for month in pd.period_range(top_from.tz_localize(None), (end - pd.Timedelta(days=1)).tz_localize(None), freq="M"):
            d = duka_month(sym, month, a.out, end.tz_localize(None), a.pause)
            parts.append(d[(d.index >= top_from) & (d.index < end)])
            print(sym, month, len(d), "M1 bars", flush=True)
        d = pd.concat(parts).sort_index(); d = d[~d.index.duplicated()]
        m15 = d.resample("15min", label="left", closed="left").agg({"open": "first", "high": "max", "low": "min", "close": "last"}).dropna()
        m15.index.name = "time"
        tmp = os.path.join(a.out, f"{sym}_M15.tmp.csv.gz"); m15.to_csv(tmp); os.replace(tmp, os.path.join(a.out, f"{sym}_M15.csv.gz"))
        print(sym, "M15 bars:", len(m15), m15.index[0], "->", m15.index[-1], flush=True)


if __name__ == "__main__":
    main()
