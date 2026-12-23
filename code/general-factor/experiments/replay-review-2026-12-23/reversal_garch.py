"""Fit Gaussian and Student-t GARCH(1,1) to the shocks of every reversal variant, with each sample variance matched.

Usage: python experiments/replay-review-2026-12-23/reversal_garch.py WORK
Reads the files that reversal_parts.jl writes in its "fit" mode.
"""
import sys
import warnings
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import h5py
import pandas as pd

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1]))
from factor_generators_garch import targeted_fit

WORK = Path(sys.argv[1])
FITS = ["fixed", *map(str, range(2021, 2026))]


def fit_one(task):
    # The optimizer probes a few points outside the stationary region and rejects them.
    warnings.filterwarnings("ignore", message="Values in x were outside bounds")
    warnings.filterwarnings("ignore", message="invalid value encountered")
    fit, part, number, y = task
    rows = []
    for student in (False, True):
        scale = y.std()
        q = targeted_fit(y / scale, student)
        rows.append(dict(fit=fit, part=part, series=number, student=str(student).lower(), mu=q[0] * scale,
                         omega=q[1] * scale**2, alpha=q[2], beta=q[3], nu=q[4] if student else 0.0))
    return rows


if __name__ == "__main__":
    tasks = []
    for fit in FITS:
        with h5py.File(WORK / f"reversal-parts-{fit}.jld2") as f:
            # The original series give the fit without a reversal term.
            tasks += [(fit, "neither", k, f[r][:]) for k, r in enumerate(f["series"][:], start=1)]
            names = [n.decode() if isinstance(n, bytes) else n for n in f["names"][:]]
            for name, reference in zip(names, f["shocks"][:]):
                tasks += [(fit, name, k, f[r][:]) for k, r in enumerate(f[reference][:], start=1)]
    with ProcessPoolExecutor(5) as pool:
        fits = list(pool.map(fit_one, tasks, chunksize=8))
    pd.DataFrame([row for rows in fits for row in rows]).to_csv(WORK / "reversal-parts-garch.csv", index=False)
