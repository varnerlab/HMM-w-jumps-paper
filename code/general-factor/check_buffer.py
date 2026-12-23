"""Verify every buffer-study path using the optional binary exports from buffer_length.jl."""
import sys
from pathlib import Path
import numpy as np
import pandas as pd
from scipy.stats import kurtosis

directory = Path(sys.argv[1])
results = Path(__file__).resolve().parent / "results"
data = pd.read_csv(results / "buffer-length-paths.csv")
obs = pd.read_csv(results / "replay-single-example.csv").query("model=='Observed'").growth_rate.to_numpy()

def curve(x):
    # Recenter each overlapping pair of segments separately at each lag.
    def correlation(k):
        a, b = x[:, :-k], x[:, k:]
        a = a - a.mean(axis=1, keepdims=True)
        b = b - b.mean(axis=1, keepdims=True)
        return (a*b).sum(axis=1) / np.sqrt((a*a).sum(axis=1) * (b*b).sum(axis=1))
    return np.stack([correlation(k) for k in range(1, 26)], axis=1)

for (name, n), frame in data.groupby(["model", "buffer"], sort=False):
    rates = np.fromfile(directory / f"buffer-{name}-{n}.bin", dtype="<f8").reshape(len(frame), 2263)
    if name == "Observed":
        np.testing.assert_allclose(rates[0], obs, atol=1e-12, rtol=0)
    large = np.abs(rates) > (0.02 * 252)
    follow = np.lib.stride_tricks.sliding_window_view(large[:, 1:], 5, axis=1).any(axis=2)
    monthly = rates[:, :107*21].reshape(-1, 107, 21).std(axis=2, ddof=1)/np.sqrt(252)
    for col, count in (("large", large), ("eligible", large[:, :-5]), ("repeats", follow & large[:, :-5]),
                       ("calm", monthly < .10)):
        np.testing.assert_array_equal(count.sum(axis=1), frame[col])
    np.testing.assert_allclose(kurtosis(rates, axis=1), frame["kurt"], atol=1e-10, rtol=1e-12)
    for col, transform in (("signed_error", np.asarray), ("magnitude_error", np.abs)):
        target = curve(transform(obs[None, :]))
        gaps = np.abs(curve(transform(rates)) - target).mean(axis=1)
        np.testing.assert_allclose(gaps, frame[col], atol=1e-12, rtol=0)
    print(name, n, len(frame), "paths verified")
