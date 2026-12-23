"""Fit Gaussian and Student-t GARCH(1,1) to SPY and 44 stocks by conditional likelihood.

Usage: python sector_stocks_garch.py WORK
Each model is fitted to the growth rates (constant mean), to the shocks left by the daily part of the reversal term, and to the
shocks left by the full term. Reads WORK/sector-series.jld2 and writes WORK/sector-garch.csv.
"""
import sys
import warnings
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import h5py
import pandas as pd
from validation_tables import garch_fit

FORMS = {"constant": "constant mean", "daily": "daily part", "full": "reversal term"}


def fit_series(task):
    warnings.filterwarnings("ignore")
    form, number, y = task
    rows = []
    for student in (False, True):
        scale = y.std()
        q = garch_fit(y / scale, student)
        rows.append(dict(mean=FORMS[form], series=number, student=str(student).lower(), mu=q[0] * scale, omega=q[1] * scale**2, alpha=q[2], beta=q[3],
                         nu=q[4] if student else 0.0))
    return rows


if __name__ == "__main__":
    work = Path(sys.argv[1])
    with h5py.File(work / "sector-series.jld2") as f:
        tasks = [(form, k, f[r][:]) for form in FORMS for k, r in enumerate(f[form][:], start=1)]
    with ProcessPoolExecutor(16) as pool:
        fits = [row for rows in pool.map(fit_series, tasks) for row in rows]
    d = pd.DataFrame(fits)
    d.to_csv(work / "sector-garch.csv", index=False)
    print(len(d), "fits; persistence above 0.999:", (d.alpha + d.beta > .999).groupby([d.student, d["mean"]]).sum().to_dict())
