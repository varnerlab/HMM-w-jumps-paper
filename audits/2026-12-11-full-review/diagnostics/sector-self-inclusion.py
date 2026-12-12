from pathlib import Path
import numpy as np
import pandas as pd
import argparse

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument(
    "experiment",
    type=Path,
    help="code/general-factor directory in the pinned manuscript",
)
parser.add_argument("prices", type=Path, help="decoded price CSV from export-prices.jl")
parser.add_argument("roster", type=Path, help="original practicum universe.csv")
parser.add_argument("output", type=Path, help="destination CSV")
args = parser.parse_args()
prices = pd.read_csv(
    args.prices, index_col="date", parse_dates=True, float_precision="round_trip"
).loc["2016":"2024"]
roster = (
    pd.read_csv(args.roster, comment="#")
    .query("kind=='stock'")
    .set_index("ticker")
    .sort_index()
)
g = 252 * np.log(prices / prices.shift()).iloc[1:]
fred = pd.read_csv(
    args.experiment / "fred-levels-2014-2024.csv", index_col="date", parse_dates=True
).loc[prices.index]
oil_fx = np.log(fred[["DCOILBRENTEU", "DTWEXBGS"]]).diff().iloc[1:] * 252
design = np.column_stack(
    (np.ones(len(g)), g.SPY, fred[["DGS10", "T10YIE"]].diff().iloc[1:], oil_fx)
)
resid = pd.DataFrame(index=g.index, columns=roster.index, dtype=float)
for ticker in roster.index:
    y = g[ticker].dropna()
    x = design[g.index.isin(y.index)]
    resid.loc[y.index, ticker] = y - x @ np.linalg.lstsq(x, y, rcond=None)[0]
sums = resid.T.groupby(roster.sector).sum().T
counts = resid.T.groupby(roster.sector).count().T
means = sums / counts
rows = []
for ticker in roster.index:
    y = resid[ticker].dropna()
    own = roster.sector[ticker]
    factors = means.loc[y.index].copy()
    total = ((g.loc[y.index, ticker] - g.loc[y.index, ticker].mean()) ** 2).sum()
    full = []
    for leave_out in [False, True]:
        if leave_out:
            factors[own] = (sums.loc[y.index, own] - y) / (counts.loc[y.index, own] - 1)
        x = factors.to_numpy()
        err = y - x @ np.linalg.lstsq(x, y, rcond=None)[0]
        full.append(1 - err.dot(err) / total)
    rows.append([ticker, own, *full])
out = pd.DataFrame(
    rows, columns=["ticker", "sector", "full_r2", "leave_own_stock_out_r2"]
).set_index("ticker")
expected = pd.read_csv(
    args.experiment / "results" / "factor-fits.csv", index_col="ticker"
)
assert (out.full_r2 - expected.full_r2).abs().max() < 1e-10
out.to_csv(args.output)
print(out[["full_r2", "leave_own_stock_out_r2"]].median())
print(
    "median paired reduction",
    (out.full_r2 - out.leave_own_stock_out_r2).median(),
    "lower in",
    (out.full_r2 > out.leave_own_stock_out_r2).sum(),
)
