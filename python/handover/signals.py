"""Signal generation for the Tokyo-London Handover Breakout. All session logic is in Europe/London local time
(the pandas tz database handles BST/GMT), the USDJPY hour/weekday filter in Europe/Amsterdam local time."""
import numpy as np, pandas as pd

PARAMS = {
    # L = Asian range length in hours ending at 07:00 London; k = stop distance as a multiple of the range
    # (1.0 = opposite side of the range); W = entry window length in hours from 07:00 London;
    # tp = take-profit in R from the fill (None = no target); flat = London hour of the forced close-out.
    "USDJPY": dict(L=7.0, k=1.0, W=5.0, tp=None, flat=17.0, block_hours_ams=[10], block_weekdays_ams=[1],
                   news_currencies=["USD", "JPY"]),
    "XAUUSD": dict(L=7.0, k=1.0, W=5.0, tp=1.0, flat=17.0, block_hours_ams=[], block_weekdays_ams=[],
                   news_currencies=["USD"]),
}
RANGE_END_MIN = 7 * 60  # 07:00 London


def breakout_signals(df, L=7.0, k=1.0, W=5.0, tp=None, flat=17.0, **_):
    """df: M15 OHLC with UTC DatetimeIndex (bar open times). Returns dict of numpy arrays aligned with df.
    Levels set on bar i are live in bar i+1."""
    lt = df.index.tz_convert("Europe/London")
    day = pd.Series(lt.date, index=df.index)
    m = pd.Series(lt.hour * 60 + lt.minute, index=df.index)
    win = f"{int(round(L * 60))}min"
    last_range_bar = RANGE_END_MIN - 15  # the 06:45 London bar closes the range
    rh = df.high.rolling(win).max().where(m == last_range_bar).groupby(day.values).transform("max")
    rl = df.low.rolling(win).min().where(m == last_range_bar).groupby(day.values).transform("min")
    nm = m.shift(-1); same = day.shift(-1) == day
    live = (nm >= RANGE_END_MIN) & (nm < RANGE_END_MIN + W * 60) & same
    flat_ = (nm >= flat * 60) | (~same)
    rng = rh - rl
    return dict(buy_stop=rh.where(live).values, sell_stop=rl.where(live).values,
                stop_level_long=(rh - k * rng).where(live).values, stop_level_short=(rl + k * rng).where(live).values,
                flat=flat_.fillna(True).values.astype(bool), day_id=pd.factorize(day.values)[0], tp_r=tp)


def hour_weekday_block(index, hours, weekdays):
    """True for bars whose OPEN time in Europe/Amsterdam has hour in hours or weekday (Mon=0) in weekdays."""
    a = index.tz_convert("Europe/Amsterdam")
    return np.isin(a.hour, hours) | np.isin(a.day_of_week, weekdays)


def load_calendar(path):
    cal = pd.read_csv(path)
    cal["event_utc"] = pd.to_datetime(cal.event_utc, utc=True)
    return cal


def news_block(index, cal, currencies, bar_seconds=900):
    """True for bars that OVERLAP any window [event - pre_min, event + post_min] of an event in the given currencies.
    (Stop orders are cancelled for the whole bar.)"""
    ev = cal[cal.currency.isin(currencies)]
    lo = (ev.event_utc - pd.to_timedelta(ev.pre_min, unit="m")).dt.tz_convert(None).to_numpy().astype("datetime64[ns]")
    hi = (ev.event_utc + pd.to_timedelta(ev.post_min, unit="m")).dt.tz_convert(None).to_numpy().astype("datetime64[ns]")
    s = index.tz_convert("UTC").tz_localize(None).values.astype("datetime64[ns]")
    e = s + np.timedelta64(bar_seconds, "s")
    out = np.zeros(len(s), bool)
    for a, b in zip(lo, hi):
        out |= (e > a) & (s <= b)
    return out


def build(df, sym, cal=None, use_hour_filter=True, use_news=True):
    p = PARAMS[sym]
    sig = breakout_signals(df, **p)
    blk = np.zeros(len(df), bool)
    if use_hour_filter:
        blk |= hour_weekday_block(df.index, p["block_hours_ams"], p["block_weekdays_ams"])
    if use_news and cal is not None:
        blk |= news_block(df.index, cal, p["news_currencies"])
    sig["entry_block"] = blk
    return sig
