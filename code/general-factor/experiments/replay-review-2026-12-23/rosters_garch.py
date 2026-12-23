"""Fit both GARCH models to every factor coordinate and stock residual that rosters.jl exports.

Usage: python experiments/replay-review-2026-12-23/rosters_garch.py WORK
"""
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import h5py
import pandas as pd

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from reversal_garch import FITS, fit_one

WORK = Path(sys.argv[1])

if __name__ == "__main__":
    tasks = []
    for fit in FITS:
        with h5py.File(WORK / f"rosters-{fit}.jld2") as f:
            for part, key in (("neither", "series"), ("both", "shocks")):
                tasks += [(fit, part, k, f[r][:]) for k, r in enumerate(f[key][:], start=1)]
    with ProcessPoolExecutor(5) as pool:
        rows = [row for rows in pool.map(fit_one, tasks, chunksize=16) for row in rows]
    pd.DataFrame(rows).to_csv(WORK / "rosters-garch.csv", index=False)
