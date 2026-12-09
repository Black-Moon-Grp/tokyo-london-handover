"""Checks the Python signal logic on small committed samples (M15 BID bars, UTC).
Expected trades were produced by the full research backtest on the complete data set (see results/)."""
import os, sys
import numpy as np, pandas as pd, pytest
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "python"))
from handover import engine, signals

T0, T1 = pd.Timestamp("2026-11-01", tz="UTC"), pd.Timestamp("2026-12-01", tz="UTC")


def load(sym):
    d = pd.read_csv(os.path.join(HERE, "data", f"{sym}_M15_sample.csv"), index_col=0)
    d.index = pd.to_datetime(d.index, utc=True)
    return d


def trades(sym, **kw):
    df = load(sym)
    sig = signals.build(df, sym, kw.pop("cal", None), **kw)
    _, tr, _ = engine.run(df, sig, sym, T0, T1)
    return df, sig, tr


def test_usdjpy_asian_range_levels():
    df, sig, _ = trades("USDJPY", use_news=False)
    lt = df.index.tz_convert("Europe/London")
    day = lt.date == pd.Timestamp("2026-11-12").date()
    asian = day & (lt.hour < 7)
    live = ~np.isnan(sig["buy_stop"]) & day
    assert np.allclose(sig["buy_stop"][live], df.high[asian].max())
    assert np.allclose(sig["sell_stop"][live], df.low[asian].min())
    # the long stop is the opposite side of the range
    assert np.allclose(sig["stop_level_long"][live], df.low[asian].min())


def test_usdjpy_filtered_trades():
    _, _, tr = trades("USDJPY", use_news=False)
    got = [(str(pd.Timestamp(r.entry_time)), int(r.dir), r.reason) for r in tr.itertuples()]
    assert got == [
        # 2026-11-10 is a Tuesday -> no trade (the unfiltered strategy shorts at 07:30 UTC and is stopped out)
        ("2026-11-11 10:00:00+00:00", 1, "flat_17h_london"),   # breakout during blocked 10:xx Amsterdam hour -> entered at 11:00 Amsterdam open
        ("2026-11-12 07:15:00+00:00", 1, "stop"),
    ]
    assert tr.entry.round(3).tolist() == [158.969, 159.882]
    assert tr.exit.round(3).tolist() == [159.853, 159.472]
    assert abs(tr.R.iloc[1] - (-1.017)) < 0.01


def test_usdjpy_unfiltered_trades():
    _, _, tr = trades("USDJPY", use_news=False, use_hour_filter=False)
    got = [(str(pd.Timestamp(r.entry_time)), int(r.dir), r.reason) for r in tr.itertuples()]
    assert got == [("2026-11-10 07:30:00+00:00", -1, "stop"), ("2026-11-11 09:45:00+00:00", 1, "flat_17h_london"),
                   ("2026-11-12 07:15:00+00:00", 1, "stop")]


def test_xauusd_1r_target():
    _, _, tr = trades("XAUUSD", use_news=False)
    got = [(str(pd.Timestamp(r.entry_time)), int(r.dir), r.reason) for r in tr.itertuples()]
    assert got == [("2026-11-10 09:00:00+00:00", -1, "tp"), ("2026-11-11 07:15:00+00:00", 1, "stop")]
    assert tr.entry.round(3).tolist() == [4107.689, 4065.927]
    assert abs(tr.R.iloc[0] - 0.994) < 0.01   # 1R target minus exit cost


def test_news_block_cancels_entry():
    cal = pd.DataFrame({"event_utc": [pd.Timestamp("2026-11-12 07:30", tz="UTC")], "currency": ["USD"], "event": ["TEST"],
                        "pre_min": [15], "post_min": [60]})
    _, _, tr = trades("USDJPY", cal=cal)
    # 07:15 bar overlaps [07:15, 08:30] -> the 2026-11-12 entry must be delayed until after the window
    t = [str(pd.Timestamp(x)) for x in tr.entry_time]
    assert "2026-11-12 07:15:00+00:00" not in t
    assert all(not (pd.Timestamp("2026-11-12 07:00", tz="UTC") <= pd.Timestamp(x) < pd.Timestamp("2026-11-12 08:30", tz="UTC")) for x in t)


def test_one_trade_per_day_and_flat_by_17_london():
    for sym in ["USDJPY", "XAUUSD"]:
        _, _, tr = trades(sym, use_news=False, use_hour_filter=False)
        et = pd.to_datetime(tr.entry_time, utc=True).dt.tz_convert("Europe/London")
        xt = pd.to_datetime(tr.exit_time, utc=True).dt.tz_convert("Europe/London")
        assert et.dt.date.is_unique
        assert ((et.dt.hour >= 7) & (et.dt.hour < 12)).all()
        assert (xt.dt.hour * 60 + xt.dt.minute <= 17 * 60).all()


def test_guardian_gap_exit():
    df = load("USDJPY")
    sig = signals.build(df, "USDJPY", None, use_news=False)
    # inject an artificial gap of +2 ATR at 12:00 UTC on 2026-11-11 while the long is open
    df2 = df.copy(); t = pd.Timestamp("2026-11-11 12:00", tz="UTC")
    a = engine.atr(df2).loc[t]
    df2.loc[t:pd.Timestamp("2026-11-11 23:59", tz="UTC"), ["open", "high", "low", "close"]] += 2 * a
    _, tr, info = engine.run(df2, sig, "USDJPY", T0, T1, gap_atr_mult=1.0)
    r = tr[pd.to_datetime(tr.entry_time, utc=True) == pd.Timestamp("2026-11-11 10:00", tz="UTC")].iloc[0]
    assert r.reason == "guardian_gap" and str(pd.Timestamp(r.exit_time)) == str(t)
    assert info["gap_exits"] == 1


def test_strategy_yaml_matches_schema():
    import json, yaml, jsonschema
    root = os.path.join(HERE, "..")
    spec = yaml.safe_load(open(os.path.join(root, "strategy.yaml")))
    jsonschema.validate(spec, json.load(open(os.path.join(root, "strategy.schema.json"))))
    p = signals.PARAMS
    assert spec["instruments"]["USDJPY"]["take_profit_r"] is None and p["USDJPY"]["tp"] is None
    assert spec["instruments"]["XAUUSD"]["take_profit_r"] == p["XAUUSD"]["tp"] == 1.0
    assert spec["instruments"]["USDJPY"]["entry_filter"]["blocked_hours_amsterdam"] == p["USDJPY"]["block_hours_ams"]
    assert spec["position_sizing"]["risk_per_trade_pct_of_equity"] / 100 == engine.RISK_PCT
    assert spec["risk_guardian"]["daily_loss_limit"]["limit_pct"] == 3.0
    assert spec["risk_guardian"]["gap_exit"]["threshold_atr_mult"] == 1.0

