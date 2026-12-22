"""Fit Gaussian and Student-t GARCH(1,1) to every factor coordinate and stock residual.

The likelihood fit matches the SPY benchmark. The targeted fit sets omega so that the
long-run variance equals the sample variance, which the factor model needs.
"""
from concurrent.futures import ProcessPoolExecutor
import warnings
import h5py
import numpy as np
import pandas as pd
from scipy.optimize import minimize
from scipy.signal import lfilter
from scipy.special import gammaln
from validation_tables import DATA, garch_fit


def targeted_fit(y, student):
    """Maximize the likelihood over alpha, beta and nu at the sample mean and variance."""
    innovation = y - y.mean()
    sample = y.var()

    def likelihood(params):
        alpha, beta = params[:2]
        history = sample * (1 - alpha - beta) + alpha * innovation[:-1]**2
        variance = np.r_[sample, lfilter([1], [1, -beta], history, zi=[beta * sample])[0]]
        if student:
            nu = params[2]
            normalizer = gammaln(nu/2) - gammaln((nu+1)/2) + .5*np.log(np.pi*(nu-2))
            tail = (nu+1) * np.log1p(innovation**2 / ((nu-2)*variance))
            return len(y)*normalizer + .5*np.sum(np.log(variance) + tail)
        return .5 * np.sum(np.log(variance) + innovation**2 / variance)

    stationary = {"type": "ineq", "fun": lambda x: .9999 - x[0] - x[1]}
    fits = []
    for a, b, df in [(.05, .92, 5), (.1, .8, 9), (.15, .6, 6), (.05, .3, 4)]:
        start, bounds = [a, b], [(0, .9999), (0, .9999)]
        if student:
            start.append(df)
            bounds.append((2.05, 200))
        fit = minimize(likelihood, start, method="SLSQP", constraints=[stationary], bounds=bounds,
                       options={"maxiter": 500, "ftol": 1e-9})
        if fit.success and np.isfinite(fit.fun) and stationary["fun"](fit.x) >= -1e-8:
            fits.append(fit)
    if not fits:
        raise RuntimeError("No stationary targeted fit converged")
    best = min(fits, key=lambda f: f.fun).x
    return [y.mean(), sample * (1 - best[0] - best[1]), *best]


def fit_series(task):
    warnings.filterwarnings("ignore", message="Values in x were outside bounds")
    number, y = task
    # Fit in units of the standard deviation, then return omega to the units of the series.
    scale = y.std()
    rows = []
    for method, fit in (("likelihood", garch_fit), ("targeted", targeted_fit)):
        for student in (False, True):
            params = fit(y / scale, student)
            rows.append(dict(series=number, method=method, student=str(student).lower(), observations=len(y), mu=params[0]*scale,
                             omega=params[1]*scale**2, alpha=params[2], beta=params[3],
                             nu=params[4] if student else np.nan, scale=scale))
    return rows


if __name__ == "__main__":
    with h5py.File(DATA/"factor-generator-series.jld2") as f:
        series = [f[reference][:] for reference in f["series"][:]]
    with ProcessPoolExecutor(16) as pool:
        fits = list(pool.map(fit_series, enumerate(series, start=1), chunksize=8))
    pd.DataFrame([row for rows in fits for row in rows]).to_csv(DATA/"factor-generator-garch.csv", index=False)
