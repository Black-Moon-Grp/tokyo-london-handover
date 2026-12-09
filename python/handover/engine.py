"""Minimal bar backtester for the Tokyo-London Handover Breakout (trimmed from the research engine).

Conventions (identical to the research engine that produced results/):
- Bars are M15 OHLC (BID), UTC index. A stop-entry level computed on bar i is live during bar i+1.
- Stop-entry fill = max(open, level) for buys / min(open, level) for sells (gap-through fills at the open).
- If both levels are touched inside one bar, the side nearer the bar open is taken.
- Protective stop is checked before take-profit inside a bar (conservative) and also on the entry bar.
- A stop hit after a gap fills at the bar open (worse than the stop).
- "flat" flag on bar i closes the position at the OPEN of bar i+1 (17:00 London close-out).
- Sizing: risk RISK_PCT of current equity at the initial stop distance, capped by max leverage (units <= equity*lev/notional).
- Costs: every fill is moved against the trade by cost_rt/2 (half the round-trip spread+commission+slippage).
- Max one entry per London calendar day (day_id).

Optional risk guardian (NOT used for the headline results; see README):
- gap_atr_mult: if a bar opens more than gap_atr_mult x ATR(14,M15) away from the previous close while a position is open,
  the position is closed at that bar's open.
- daily_loss_limit: if equity (realised + floating, marked at bar close) falls by >= this fraction from the equity at the start
  of the Europe/Amsterdam calendar day, the position is closed at that bar's close and trading HALTS for the rest of the run
  (the live rule never auto-resumes).
"""
import numpy as np, pandas as pd

RISK_PCT = 0.01
EQ0 = 100_000.0

# Round-trip cost in price units. USDJPY: 1.0 pip spread+commission + 2 x 0.1 pip slippage.
# XAUUSD: $0.30 spread+commission + 2 x $0.05 slippage.  Leverage caps: FX 30x, gold 20x.
INSTR = {
    "USDJPY": dict(cost_rt=0.012, jpy=True, lev=30),
    "XAUUSD": dict(cost_rt=0.40, jpy=False, lev=20),
}


def atr(df, n=14):
    pc = df.close.shift(1)
    tr = pd.concat([df.high - df.low, (df.high - pc).abs(), (df.low - pc).abs()], axis=1).max(axis=1)
    return tr.rolling(n).mean()


def run(df, sig, sym, t0, t1, cost_mult=1.0, gap_atr_mult=None, daily_loss_limit=None):
    """Simulate bars in [t0, t1). Returns (equity_curve Series, trades DataFrame, info dict)."""
    spec = INSTR[sym]
    idx = np.where((df.index >= t0) & (df.index < t1))[0]
    info = dict(halted_at=None, gap_exits=0)
    if len(idx) < 3:
        return pd.Series(dtype=float), pd.DataFrame(), info
    O, H, L, C = (df[c].values for c in ("open", "high", "low", "close"))
    n = len(df)
    nanv = np.full(n, np.nan); z = np.zeros(n, bool)
    BS = sig["buy_stop"]; SS = sig["sell_stop"]
    SLL = sig["stop_level_long"]; SLS = sig["stop_level_short"]
    FLAT = sig["flat"]; DAY = sig["day_id"]; tp_r = sig.get("tp_r")
    BLK = sig.get("entry_block", z)
    cost_rt = spec["cost_rt"] * cost_mult; jpy = spec["jpy"]; lev = spec["lev"]
    times = df.index
    A = atr(df).values if gap_atr_mult else nanv
    ams_day = pd.factorize(pd.Series(times.tz_convert("Europe/Amsterdam").date))[0] if daily_loss_limit else None

    st = dict(eq=EQ0, pos=0, units=0.0, ep=0.0, stop=np.nan, tp=np.nan, risk=0.0, et=None, last_day=None)
    trades = []; ec = np.empty(len(idx))
    halted = False; day_start_eq = EQ0; cur_ams = None

    cs = lambda: cost_rt / 2
    usd = lambda q, px: q / px if jpy else q

    def close(price, j, reason):
        fill = price - st["pos"] * cs()
        pnl = usd((fill - st["ep"]) * st["pos"] * st["units"], fill)
        st["eq"] += pnl
        trades.append((st["et"], times[j], st["pos"], st["ep"], fill, pnl, pnl / st["risk"] if st["risk"] else np.nan, reason))
        st["pos"] = 0; st["units"] = 0.0

    def open_(d, price, j, sl):
        fill = price + d * cs()
        dist = abs(fill - sl)
        if not np.isfinite(dist) or dist <= 0:
            return
        dist_usd = dist / fill if jpy else dist
        u = st["eq"] * RISK_PCT / dist_usd
        u = min(u, st["eq"] * lev / (1.0 if jpy else fill))
        st.update(pos=d, units=u, ep=fill, et=times[j], risk=u * dist_usd, stop=sl,
                  tp=fill + d * tp_r * dist if tp_r else np.nan, last_day=DAY[j])

    def mtm(j):
        if st["pos"] == 0:
            return st["eq"]
        return st["eq"] + usd((C[j] - st["pos"] * cs() - st["ep"]) * st["pos"] * st["units"], C[j])

    for k, j in enumerate(idx):
        if daily_loss_limit and ams_day[j] != cur_ams:
            cur_ams = ams_day[j]; day_start_eq = mtm(j - 1) if k else st["eq"]
        if k == 0:
            ec[k] = st["eq"]; continue
        i = j - 1; o = O[j]
        # 1) scheduled close-out (17:00 London) decided at close of bar i
        if st["pos"] != 0 and FLAT[i]:
            close(o, j, "flat_17h_london")
        # 1b) guardian gap exit: bar opens > gap_atr_mult x ATR(14) away from previous close
        if st["pos"] != 0 and gap_atr_mult and np.isfinite(A[i]) and abs(o - C[i]) > gap_atr_mult * A[i]:
            close(o, j, "guardian_gap"); info["gap_exits"] += 1
        # 2) stop entries
        if (not halted and st["pos"] == 0 and (np.isfinite(BS[i]) or np.isfinite(SS[i]))
                and st["last_day"] != DAY[j] and not BLK[j]):
            hb = np.isfinite(BS[i]) and H[j] >= BS[i]
            hs = np.isfinite(SS[i]) and L[j] <= SS[i]
            if hb and hs:
                if abs(BS[i] - o) <= abs(o - SS[i]): hs = False
                else: hb = False
            if hb:
                open_(1, max(o, BS[i]), j, SLL[i])
            elif hs:
                open_(-1, min(o, SS[i]), j, SLS[i])
        # 3) intrabar stop, then take-profit
        if st["pos"] == 1:
            s = st["stop"]; first = st["et"] == times[j]
            if L[j] <= s: close(s if first else min(o, s), j, "stop")
            elif np.isfinite(st["tp"]) and H[j] >= st["tp"]: close(st["tp"] if first else max(o, st["tp"]), j, "tp")
        elif st["pos"] == -1:
            s = st["stop"]; first = st["et"] == times[j]
            if H[j] >= s: close(s if first else max(o, s), j, "stop")
            elif np.isfinite(st["tp"]) and L[j] <= st["tp"]: close(st["tp"] if first else min(o, st["tp"]), j, "tp")
        # 4) guardian daily loss limit (realised + floating vs Amsterdam day-start equity)
        if daily_loss_limit and not halted and mtm(j) <= day_start_eq * (1 - daily_loss_limit):
            if st["pos"] != 0: close(C[j], j, "guardian_daily_loss")
            halted = True; info["halted_at"] = str(times[j])
        ec[k] = mtm(j)
    if st["pos"] != 0:
        close(C[idx[-1]], idx[-1], "period_end"); ec[-1] = st["eq"]
    tr = pd.DataFrame(trades, columns=["entry_time", "exit_time", "dir", "entry", "exit", "pnl", "R", "reason"])
    return pd.Series(ec, index=times[idx]), tr, info


def metrics(ec, tr):
    if len(ec) == 0:
        return {}
    e1 = ec.iloc[-1]
    days = max((ec.index[-1] - ec.index[0]).total_seconds() / 86400, 1)
    dd = (ec / ec.cummax() - 1).min()
    r = ec.resample("1D").last().ffill().pct_change().dropna()
    mon = pd.concat([pd.Series([EQ0], index=[ec.index[0]]), ec.resample("ME").last()]).pct_change().dropna()
    wins = tr.pnl[tr.pnl > 0].sum(); loss = -tr.pnl[tr.pnl < 0].sum()
    return dict(net_pct=100 * (e1 / EQ0 - 1), cagr_pct=100 * ((e1 / EQ0) ** (365.25 / days) - 1),
                max_dd_pct=100 * dd, profit_factor=wins / loss if loss > 0 else np.nan,
                win_rate_pct=100 * (tr.pnl > 0).mean() if len(tr) else np.nan, trades=len(tr),
                sharpe=r.mean() / r.std() * np.sqrt(365) if r.std() > 0 else 0.0,
                pct_profitable_months=100 * (mon > 0).mean() if len(mon) else np.nan,
                avg_R=tr.R.mean() if len(tr) else np.nan)
