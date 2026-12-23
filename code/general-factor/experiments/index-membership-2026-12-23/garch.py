"""Fit both GARCH models to every factor coordinate and stock residual that study.jl exports.

Usage: python experiments/index-membership-2026-12-23/garch.py WORK NAME [NAME ...], where NAME is LIST-YEAR
"""
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import h5py
import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "replay-review-2026-12-23"))
from reversal_garch import fit_one

WORK = Path(sys.argv[1])

if __name__ == "__main__":
    with ProcessPoolExecutor(6) as pool:
        for name in sys.argv[2:]:
            tasks = []
            with h5py.File(WORK / f"{name}-series.jld2") as f:
                for part, key in (("neither", "series"), ("both", "shocks")):
                    tasks += [(name, part, k, f[r][:]) for k, r in enumerate(f[key][:], start=1)]
            rows = [row for rows in pool.map(fit_one, tasks, chunksize=16) for row in rows]
            pd.DataFrame(rows).to_csv(WORK / f"{name}-garch.csv", index=False)
            print(name, len(rows), flush=True)
