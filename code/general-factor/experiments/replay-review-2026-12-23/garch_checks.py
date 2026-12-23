"""Check the SPY GARCH benchmarks and the independence of the factor coordinates.

Usage: python experiments/replay-review-2026-12-23/garch_checks.py FITS
The first table varies the starting variance and the number of discarded days. The second compares the likelihood fit
with a fit whose long-run variance equals the sample variance. The third measures whether the magnitudes of the factor
coordinates move together in training, which independent simulated coordinates cannot reproduce.
"""
import sys
from pathlib import Path
import h5py
import numpy as np
import pandas as pd
from scipy.stats import kurtosis

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1]))
from factor_generators_garch import targeted_fit
from validation_tables import garch_fit

FITS = Path(sys.argv[1])
OUT = HERE / "results"
PATHS = 2000
LAGS = 25


def draw(q, student, days, burn, start, rng, paths=PATHS):
    """Simulate every path at once, with one column per path."""
    mu, omega, alpha, beta = q[:4]
    variance = np.full(paths, start)
    g = np.empty((days, paths))
    for t in range(burn + days):
        z = rng.standard_t(q[4], paths) * np.sqrt((q[4] - 2) / q[4]) if student else rng.standard_normal(paths)
        e = np.sqrt(variance) * z
        variance = omega + alpha * e**2 + beta * variance
        if t >= burn:
            g[t - burn] = mu + e
    return g


def acf_abs(g):
    """Pearson correlation between lagged segments of the absolute values, by lag and path."""
    a = np.abs(g)
    rows = []
    for k in range(1, LAGS + 1):
        x, y = a[:-k] - a[:-k].mean(0), a[k:] - a[k:].mean(0)
        rows.append((x * y).sum(0) / np.sqrt((x**2).sum(0) * (y**2).sum(0)))
    return np.array(rows)


def summary(g, y):
    target = acf_abs(y[:, None])
    annual = 100 / np.sqrt(252)
    k = kurtosis(g, axis=0)
    return dict(volatility_median=np.median(g.std(0)) * annual, volatility_mean=g.std(0).mean() * annual, kurt_mean=k.mean(),
                kurt_median=np.median(k), clustering=np.median(np.abs(acf_abs(g) - target).mean(0)))


if __name__ == "__main__":
    with h5py.File(FITS / "series-single.jld2") as f:
        y = f[f["series"][0]][:]
        shocks = f[f["shocks"][0]][:]
    scale = y.std()
    annual = 100 / np.sqrt(252)
    rows = []
    for student in (False, True):
        for method, fit in (("likelihood", garch_fit), ("sample variance", targeted_fit)):
            q = np.array(fit(y / scale, student))
            q[0], q[1] = q[0] * scale, q[1] * scale**2
            persistence = q[2] + q[3]
            long_run = q[1] / (1 - persistence)
            # The original study starts at the long-run variance and discards 1,000 days.
            for start_name, start in (("long run", long_run), ("sample", y.var())):
                for burn in (0, 1000, 10000):
                    g = draw(q, student, len(y), burn, start, np.random.default_rng(20261223))
                    rows.append(dict(model="Student-t GARCH" if student else "Gaussian GARCH", method=method, alpha=q[2], beta=q[3],
                                     persistence=persistence, nu=q[4] if student else np.nan, long_run_volatility=np.sqrt(long_run) * annual,
                                     sample_volatility=y.std() * annual, start=start_name, burn=burn, **summary(g, y)))
    pd.DataFrame(rows).to_csv(OUT / "spy-garch-starts.csv", index=False)

    # Correlate the magnitudes of the 16 coordinates on the same day, for the training series and their shocks.
    rows = []
    with h5py.File(FITS / "series-fixed.jld2") as f:
        for name in ("series", "shocks"):
            z = np.array([f[r][:] for r in f[name][:][:16]])
            signed, size = np.corrcoef(z), np.corrcoef(np.abs(z))
            upper = np.triu_indices(16, 1)
            rows.append(dict(series=name, days=z.shape[1], signed_mean_abs=np.abs(signed[upper]).mean(), size_mean=size[upper].mean(),
                             size_low=size[upper].min(), size_high=size[upper].max(), spy_mean=size[0, 1:].mean(), spy_high=size[0, 1:].max(),
                             independent_sd=1 / np.sqrt(z.shape[1])))
    pd.DataFrame(rows).to_csv(OUT / "coordinate-magnitudes.csv", index=False)
