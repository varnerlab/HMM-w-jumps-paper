"""Fit Gaussian and Student-t GARCH(1,1) to every series and to its shocks after reversal is removed.

Usage: python generator_study_garch.py WORK [single]. The factor-model fits keep each series' sample
variance. The word "single" selects the four stand-alone assets, which use the SPY benchmark's likelihood fit.
"""
import sys
import warnings
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import h5py
import numpy as np
import pandas as pd
from factor_generators_garch import targeted_fit
from validation_tables import garch_fit

WORK = Path(sys.argv[1])
SINGLE = len(sys.argv) > 2 and sys.argv[2] == "single"
FIT_WINDOWS = ["single"] if SINGLE else ["fixed", *map(str, range(2021, 2026))]


def fit_series(task):
    # The optimizer probes a few points outside the stationary region and rejects them.
    warnings.filterwarnings("ignore", message="Values in x were outside bounds")
    warnings.filterwarnings("ignore", message="invalid value encountered")
    window, reversal, number, y = task
    rows = []
    for student in (False, True):
        scale = y.std()
        q = (garch_fit if window == "single" else targeted_fit)(y/scale, student)
        rows.append(dict(window=window, reversal=str(reversal).lower(), series=number, student=str(student).lower(),
                         mu=q[0]*scale, omega=q[1]*scale**2, alpha=q[2], beta=q[3], nu=q[4] if student else 0.0))
    return rows


if __name__ == "__main__":
    tasks = []
    for window in FIT_WINDOWS:
        with h5py.File(WORK/f"series-{window}.jld2") as f:
            for reversal, name in ((False, "series"), (True, "shocks")):
                tasks += [(window, reversal, k, f[r][:]) for k, r in enumerate(f[name][:], start=1)]
    with ProcessPoolExecutor(20) as pool:
        fits = list(pool.map(fit_series, tasks, chunksize=8))
    pd.DataFrame([row for rows in fits for row in rows]).to_csv(WORK/("single-garch.csv" if SINGLE else "generator-garch.csv"), index=False)
