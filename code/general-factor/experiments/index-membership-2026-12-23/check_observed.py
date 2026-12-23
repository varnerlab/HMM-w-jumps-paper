"""Recompute the observed portfolio losses in Python and compare them with the values from study.jl.

Usage: python experiments/index-membership-2026-12-23/check_observed.py WORK
WORK holds closes.csv from pull_prices.jl and the scores-*.csv files from study.jl. The script also writes
results/first-republic.csv, the 2023 loss of the main portfolio with First Republic Bank (FRC) treated in three ways.
"""
import sys
from pathlib import Path
import numpy as np
import pandas as pd

WORK, OUT = Path(sys.argv[1]), Path(__file__).resolve().parent / "results"

# A day without trades has no price, because Alpaca repeats the last close of a stock that stopped trading.
closes = pd.read_csv(WORK / "closes.csv", keep_default_na=False)
closes["close"] = closes.close.astype(float).where(closes.volume.astype(float) > 0)
closes["date"] = pd.to_datetime(closes.date)
prices = closes.pivot(index="date", columns="ticker", values="close")
prices = prices.loc[prices.SPY.notna()]

# Fill gaps of at most five trading days with the preceding close.
for ticker in prices:
    values = prices[ticker].to_numpy(copy=True)
    days = np.flatnonzero(~np.isnan(values))
    for first, second in zip(days[:-1], days[1:]):
        if 1 < second - first <= 6:
            values[first + 1:second] = values[first]
    prices[ticker] = values

stopped = pd.read_csv(OUT / "stopped-stocks.csv", keep_default_na=False)
failed = set(stopped.ticker[stopped.treatment == "worth zero"])


def fifth_percentile(tickers, year, write_off=True):
    """Fifth percentile of overlapping 21-day log changes, in percent, of a daily rebalanced portfolio."""
    p = prices.loc[prices.index.year == year, tickers]
    change = (p / p.shift(1)).iloc[1:]
    for ticker in tickers:
        missing = change[ticker].isna()
        if missing.any() and ticker in failed and write_off:
            change.loc[missing.idxmax(), ticker] = 0.0
    daily = np.log(change.mean(axis=1))
    return 100 * daily.rolling(21).sum().dropna().quantile(0.05)


portfolios = pd.read_csv(OUT / "portfolios.csv", keep_default_na=False)
rows = []
for key, group in portfolios.groupby(["list", "test_year", "portfolio"]):
    rows.append((*key, fifth_percentile(group.ticker.tolist(), key[1])))
python = pd.DataFrame(rows, columns=["list", "test_year", "portfolio", "python"])

scores = pd.concat([pd.read_csv(f) for f in sorted(WORK.glob("scores-*.csv"))], ignore_index=True)
both = python.merge(scores[scores.model == "Observed"], on=["list", "test_year", "portfolio"])
assert len(both) == len(python)
print(f"{len(both)} portfolios compared, largest difference {(both.python - both.q05).abs().max():.1e}")

main = portfolios[(portfolios.list == "yearly") & (portfolios.test_year == 2023) & (portfolios.portfolio == 0)].ticker.tolist()
without = [ticker for ticker in main if ticker != "FRC"]
table = pd.DataFrame([
    ("worth zero on the first day without a price", fifth_percentile(main, 2023)),
    ("money moved to the other holdings on that day", fifth_percentile(main, 2023, write_off=False)),
    ("not in the portfolio", fifth_percentile(without, 2023)),
], columns=["first_republic", "q05"])
table.to_csv(OUT / "first-republic.csv", index=False)
print(table.round(3).to_string(index=False))
