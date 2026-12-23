"""Compare SPY GARCH fits by likelihood and with the sample variance held fixed, without and with the reversal term.

Usage: python experiments/replay-review-2026-12-23/spy_garch_set.py FITS
Writes results/spy-garch-set.csv. Every row uses 2,000 training-length paths, 1,000 discarded days before the first kept shock
and the reversal estimates of the replay model.
"""
import sys
from pathlib import Path
import h5py
import numpy as np
import pandas as pd
from scipy.stats import kurtosis

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from garch_checks import draw, LAGS, PATHS
from factor_generators_garch import targeted_fit
from validation_tables import garch_fit


def lag_errors(g, y, transform):
    """Mean absolute difference from the observed autocorrelations over lags 1 to 25, for every path."""
    def curve(x):
        rows = []
        for k in range(1, LAGS + 1):
            a, b = x[:-k] - x[:-k].mean(0), x[k:] - x[k:].mean(0)
            rows.append((a * b).sum(0) / np.sqrt((a**2).sum(0) * (b**2).sum(0)))
        return np.array(rows)
    return np.abs(curve(transform(g)) - curve(transform(y[:, None]))).mean(0)


def add_reversal(x, mean, a, gamma, rho):
    """Pass shocks through the reversal term from a deviation and a running total of zero."""
    out = np.empty_like(x)
    y, c = np.zeros(x.shape[1]), np.zeros(x.shape[1])
    for t in range(len(x)):
        y = a * y - gamma * c + x[t]
        c = rho * c + y
        out[t] = y
    return out + mean


if __name__ == "__main__":
    with h5py.File(Path(sys.argv[1]) / "series-single.jld2") as f:
        growth = f[f["series"][0]][:]
        shocks = f[f["shocks"][0]][:]
    s = pd.read_csv(HERE.parents[1] / "results/replay-single-settings.csv")
    s = s[(s.ticker == "SPY") & (s.model == "Replay and reversal")].iloc[0]

    # Work in daily percentage points, as in the ten-generator comparison.
    unit = 100 / 252
    y = growth * unit
    dropped = 1000 # discarded days of the reversal term, far above the number that JumpHMM.jl requires for SPY
    rows = []
    for student in (False, True):
        for method, fit in (("likelihood", garch_fit), ("sample variance", targeted_fit)):
            for reversal in (False, True):
                series = shocks * unit if reversal else y
                scale = series.std()
                q = np.array(fit(series / scale, student))
                q[0], q[1] = q[0] * scale, q[1] * scale**2
                long_run = q[1] / (1 - q[2] - q[3])
                days = len(y) + (dropped if reversal else 0)
                g = draw(q, student, days, 1000, long_run, np.random.default_rng(20261223))
                if reversal:
                    g = add_reversal(g, y.mean(), s.a, s.kappa, s.rho)[dropped:]
                total = np.cumsum(np.vstack([np.zeros(PATHS), g]), axis=0)
                k = kurtosis(g, axis=0)
                rows.append(dict(model="Student-t GARCH" if student else "Gaussian GARCH", method=method, reversal=reversal, persistence=q[2] + q[3],
                                 nu=q[4] if student else np.nan, long_run_volatility=np.sqrt(long_run * 252), volatility=np.median(g.std(0, ddof=1)) * 252**.5,
                                 signed=np.median(lag_errors(g, y, lambda x: x)), magnitude=np.median(lag_errors(g, y, np.abs)),
                                 kurt_mean=k.mean(), kurt_median=np.median(k), q05=np.median(np.quantile(total[21:] - total[:-21], .05, axis=0))))
    d = pd.DataFrame(rows)
    d.to_csv(HERE / "results/spy-garch-set.csv", index=False)
    print(d.round(4).to_string())
