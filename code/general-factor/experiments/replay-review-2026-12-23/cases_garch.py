"""Fit both GARCH models to every series and shock series that cases.jl exports.

Usage: python experiments/replay-review-2026-12-23/cases_garch.py WORK
"""
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import h5py
import pandas as pd

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from reversal_garch import fit_one

WORK = Path(sys.argv[1])

if __name__ == "__main__":
    tasks = []
    for fit in ["refit", "fixed", *map(str, range(2021, 2026))]:
        with h5py.File(WORK / f"cases-{fit}.jld2") as f:
            for i, name in enumerate(f["names"][:]):
                name = name.decode() if isinstance(name, bytes) else name
                for kind, key in (("neither", "series"), ("both", "shocks")):
                    # The factor orders are scored only with the reversal term.
                    if kind == "both" or fit == "refit":
                        tasks += [(fit, (name, kind), k, f[r][:]) for k, r in enumerate(f[f[key][:][i]][:], start=1)]
    with ProcessPoolExecutor(5) as pool:
        rows = [row for rows in pool.map(fit_one, tasks, chunksize=8) for row in rows]
    table = pd.DataFrame(rows)
    table.insert(1, "case", [p[0] for p in table.part])
    table.insert(2, "kind", [p[1] for p in table.part])
    table.drop(columns="part").to_csv(WORK / "cases-garch.csv", index=False)
