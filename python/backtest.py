"""Reproducible backtest of the Tokyo-London Handover Breakout.

Usage (from the repo root):
    python python/fetch_data.py --out data            # download M15 BID bars (Dukascopy), cached per month
    python python/backtest.py --data data --out results_local [--no-news] [--no-hour-filter] [--guardian]

Inputs : data/<SYM>_M15.csv.gz (UTC index, columns open,high,low,close), calendar/news_calendar.csv
Outputs: <out>/metrics.csv, <out>/trades_<SYM>.csv, <out>/equity_<SYM>.png, <out>/equity_portfolio.png
Periods: IS 2023-12-01..2025-12-01, OOS 2025-12-01..data end, FULL 2023-12-01..data end (UTC).
"""
import argparse, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from handover import engine, signals

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
P = {"IS": ("2023-12-01", "2025-12-01"), "OOS": ("2025-12-01", "2026-12-09"), "FULL": ("2023-12-01", "2026-12-09")}
P = {k: (pd.Timestamp(a, tz="UTC"), pd.Timestamp(b, tz="UTC")) for k, (a, b) in P.items()}


def load(path):
    d = pd.read_csv(path, index_col=0, parse_dates=True)
    d.index = pd.to_datetime(d.index, utc=True)
    return d[["open", "high", "low", "close"]].sort_index()


def portfolio(ecs):
    """One shared account; each strategy risks 1% of equity per trade. Daily portfolio return = sum of the strategies'
    daily returns, compounded (same construction as the research report)."""
    daily = {s: e.resample("1D").last().dropna() for s, e in ecs.items()}
    idx = sorted(set().union(*[d.index for d in daily.values()]))
    rets = pd.concat([d.reindex(idx).ffill().bfill().pct_change().fillna(0).rename(s) for s, d in daily.items()], axis=1)
    pe = engine.EQ0 * (1 + rets.sum(axis=1)).cumprod()
    return pe, rets


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default=os.path.join(ROOT, "data"))
    ap.add_argument("--calendar", default=os.path.join(ROOT, "calendar", "news_calendar.csv"))
    ap.add_argument("--out", default=os.path.join(ROOT, "results_local"))
    ap.add_argument("--symbols", nargs="+", default=["USDJPY", "XAUUSD"])
    ap.add_argument("--no-news", action="store_true")
    ap.add_argument("--no-hour-filter", action="store_true")
    ap.add_argument("--guardian", action="store_true", help="apply gap exit (1.0 x ATR14) + 3%% daily loss halt")
    ap.add_argument("--cost-mult", type=float, default=1.0)
    ap.add_argument("--no-charts", action="store_true")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    cal = None if a.no_news else signals.load_calendar(a.calendar)
    g = dict(gap_atr_mult=1.0, daily_loss_limit=0.03) if a.guardian else {}
    rows, ecs, trs = [], {}, {}
    for sym in a.symbols:
        df = load(os.path.join(a.data, f"{sym}_M15.csv.gz"))
        sig = signals.build(df, sym, cal, use_hour_filter=not a.no_hour_filter, use_news=not a.no_news)
        for per, (t0, t1) in P.items():
            ec, tr, info = engine.run(df, sig, sym, t0, t1, cost_mult=a.cost_mult, **g)
            rows.append(dict(symbol=sym, period=per, **engine.metrics(ec, tr), **info))
            if per == "FULL":
                ecs[sym] = ec; trs[sym] = tr
                tr.to_csv(os.path.join(a.out, f"trades_{sym}.csv"), index=False)
    pe, rets = portfolio(ecs)
    if len(ecs) > 1:
        pt = pd.concat(trs.values(), ignore_index=True)
        pm = engine.metrics(pe, pt.assign(pnl=pt.R))  # PF / win rate pooled in R units (each trade risks 1%)
        rows.append(dict(symbol="portfolio", period="FULL", **pm, corr_daily=rets.iloc[:, 0].corr(rets.iloc[:, 1])))
    m = pd.DataFrame(rows)
    m.round(4).to_csv(os.path.join(a.out, "metrics.csv"), index=False)
    print(m[["symbol", "period", "net_pct", "max_dd_pct", "profit_factor", "trades", "sharpe"]].round(2).to_string(index=False))
    if not a.no_charts:
        import matplotlib; matplotlib.use("Agg"); import matplotlib.pyplot as plt
        for name, e in list(ecs.items()) + ([("portfolio", pe)] if len(ecs) > 1 else []):
            fig, ax = plt.subplots(figsize=(10, 4))
            ax.plot(e.index, e / 1000, lw=1); ax.axvline(P["OOS"][0], color="r", ls="--", label="OOS start")
            ax.set_title(f"Tokyo-London Handover Breakout - {name}"); ax.set_ylabel("equity (k USD)"); ax.grid(alpha=.3); ax.legend()
            fig.tight_layout(); fig.savefig(os.path.join(a.out, f"equity_{name}.png"), dpi=100); plt.close(fig)


if __name__ == "__main__":
    main()
