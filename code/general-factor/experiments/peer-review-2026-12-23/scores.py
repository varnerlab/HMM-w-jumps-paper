"""Score simulated SPY paths and blocks of the training history on the criteria of the manuscript.

Usage: python scores.py PATHS, where PATHS holds the files written by paths.jl.
"""
from pathlib import Path
import sys
import numpy as np
import pandas as pd
from scipy.stats import kurtosis, skew

PATHS = Path(sys.argv[1])
HERE = Path(__file__).resolve().parent
STUDY = HERE.parents[1] / "results"
DAYS = {"Training": 2263, "2025": 249, "2026": 225}
MODELS = {"HMM-NJ": "Ordinary", "Buffer": "Replay", "Replay": "Replay and reversal", "GARCH": "GARCH", "t-GARCH": "t-GARCH"}
BLOCKS = (10, 21, 42, 63, 126)
LENGTHS = (1, 5, 10, 21, 42, 63, 126)
DRAWS = 1000
SEED = 20261223


def observed_growth():
    """Annualized daily growth rates of SPY in each period."""
    d = pd.concat([pd.read_csv(STUDY / "spy-daily.csv"), pd.read_csv(STUDY / "spy-2026-daily.csv")])
    d["window"] = d.window.astype(str)
    return {w: d[d.window == w].sort_values("day").daily_percent.to_numpy() * 2.52 for w in DAYS}


def lagged(x, y, lags):
    """Correlation of x on day t with y on day t + k for each path and lag k, with separate means for the two segments."""
    out = np.empty((len(x), lags))
    for k in range(1, lags + 1):
        a, b = x[:, :-k], y[:, k:]
        a, b = a - a.mean(1, keepdims=True), b - b.mean(1, keepdims=True)
        out[:, k - 1] = (a * b).sum(1) / np.sqrt((a * a).sum(1) * (b * b).sum(1))
    return out


def full_curve(x, lags=126):
    """Autocorrelation with the mean and sum of squares of the whole path, as in the search for the replay settings."""
    x = x - x.mean(1, keepdims=True)
    f = np.fft.rfft(x, 2 * x.shape[1], axis=1)
    c = np.fft.irfft(f * np.conj(f), axis=1)[:, :lags + 1]
    return c[:, 1:] / c[:, :1]


def ks_distance(x, reference):
    points = np.concatenate([x, reference])
    a = np.searchsorted(np.sort(x), points, side="right") / len(x)
    b = np.searchsorted(reference, points, side="right") / len(reference)
    return np.abs(a - b).max()


def score(x, g):
    """Score each row of x, one simulated path per row, against the observed growth rates g."""
    n, days = x.shape
    o = g[None, :]
    size, reference = np.abs(x), np.sort(g)
    months = days // 21
    blocks = x[:, :21 * months].reshape(n, months, 21)
    moves = np.abs(blocks)
    large = size > 0.02 * 252
    follow = np.lib.stride_tricks.sliding_window_view(large[:, 1:], 5, axis=1).any(axis=2)
    total = np.cumsum(np.pad(x / 252, ((0, 0), (1, 0))), axis=1)
    return pd.DataFrame(dict(
        ks=[ks_distance(row, reference) for row in x],
        w1=np.abs(np.sort(x, 1) - reference).mean(1),
        acf=np.abs(lagged(size, size, 25) - lagged(np.abs(o), np.abs(o), 25)).mean(1),
        signed_acf=np.abs(lagged(x, x, 25) - lagged(o, o, 25)).mean(1),
        kurt=kurtosis(x, axis=1), skewness=skew(x, axis=1),
        after_loss=lagged(x, size, 5).mean(1),  # growth on one day with absolute growth one to five days later
        q05=100 * np.quantile(total[:, 21:] - total[:, :-21], .05, axis=1),
        calm=(blocks.std(2, ddof=1) / np.sqrt(252) < .10).mean(1),
        equal_months=(moves.std(2, ddof=1) / moves.mean(2) < .45).mean(1),
        volatility=100 * x.std(1, ddof=1) / np.sqrt(252),
        large=large.sum(1), eligible=large[:, :-5].sum(1), repeats=(follow & large[:, :-5]).sum(1), days=days,
        beyond=size.max(1) > np.abs(g).max()))


def summarize(d):
    """Medians and means over paths, with counts of large moves pooled over all paths."""
    return dict(paths=len(d), acf=d.acf.median(), acf10=d.acf.quantile(.1), acf90=d.acf.quantile(.9), signed_acf=d.signed_acf.median(),
                kurt=d["kurt"].mean(), kurt_median=d["kurt"].median(), ks=d.ks.median(), w1=d.w1.median(), calm=100 * d.calm.mean(),
                equal_months=100 * d.equal_months.mean(), large=100 * d.large.sum() / d.days.sum(), repeat=100 * d.repeats.sum() / d.eligible.sum(),
                q05=d.q05.median(), volatility=d.volatility.median(), skewness=d.skewness.median(), skewness10=d.skewness.quantile(.1), skewness90=d.skewness.quantile(.9),
                after_loss=d.after_loss.median(), after_loss10=d.after_loss.quantile(.1), after_loss90=d.after_loss.quantile(.9), beyond=100 * d.beyond.mean())


def read_paths(name, days):
    return np.fromfile(PATHS / f"{name}.bin").reshape(-1, days)


def check_scores(growth):
    """Compare the scores of the paths of the main study with the saved ones."""
    saved = pd.read_csv(STUDY / "replay-single-paths.csv", dtype={"window": str})
    saved = saved[saved.ticker == "SPY"]
    columns = ["ks", "w1", "acf", "signed_acf", "kurt", "q05", "volatility", "equal_months"]
    largest = 0.0
    for w, g in growth.items():
        for name, label in [("Observed", "Observed"), *MODELS.items()]:
            new = score(g[None, :] if name == "Observed" else read_paths(f"control-{name}-{w}", DAYS[w]), g)[columns].to_numpy()
            old = saved[(saved.window == w) & (saved.model == label)].sort_values("seed")
            old = old.assign(w1=old.w1 * 2.52)[columns].to_numpy() # saved in percent per day
            assert old.shape == new.shape
            largest = max(largest, np.abs(new - old).max())
    print(f"Largest difference from the saved scores: {largest:.1e}")
    assert largest < 1e-9

    # The study of buffer lengths saved the counts of large moves, repeats and calm months of SPY.
    counts = pd.read_csv(STUDY / "buffer-length-paths.csv").query("model == 'Observed'").iloc[0]
    new = score(growth["Training"][None, :], growth["Training"]).iloc[0]
    assert (new.large, new.eligible, new.repeats, round(new.calm * counts.blocks)) == (counts.large, counts.eligible, counts.repeats, counts.calm)


def draw_blocks(g, size, days, rng):
    """Join blocks of consecutive training days with random first days, wrapping from the last training day to the first."""
    first = rng.integers(0, len(g), (DRAWS, -(-days // size)))
    index = (first[:, :, None] + np.arange(size)).reshape(DRAWS, -1)[:, :days] % len(g)
    return g[index]


def outside_2020(g):
    """Skewness and the correlation of growth with later absolute growth without the days of 2020."""
    d = pd.read_csv(HERE.parent / "replay-review-2026-12-23/results/portfolio-observed-daily.csv", dtype={"window": str})
    year = d[d.window == "Training"].sort_values("day").year.to_numpy()
    assert len(year) == len(g)
    pairs = [(year[:-k] != 2020) & (year[k:] != 2020) for k in range(1, 6)]
    after = np.mean([np.corrcoef(g[:-k][q], np.abs(g[k:])[q])[0, 1] for k, q in enumerate(pairs, start=1)])
    return dict(skewness=skew(g[year != 2020]), after_loss=after)


if __name__ == "__main__":
    growth = observed_growth()
    check_scores(growth)
    training = growth["Training"]
    target = full_curve(np.abs(training[None, :]))
    rows = []
    for number, (w, g) in enumerate(growth.items()):
        rows.append(dict(window=w, model="Observed", block=0, **summarize(score(g[None, :], g))))
        rng = np.random.default_rng(SEED + number)
        sets = [(m, 0, read_paths(f"{m}-{w}", DAYS[w])) for m in MODELS] + [("Blocks", b, draw_blocks(training, b, DAYS[w], rng)) for b in BLOCKS]
        for model, block, x in sets:
            assert len(x) == DRAWS
            # The search criterion of the replay settings, on paths as long as the training history.
            error = np.abs(full_curve(np.abs(x)).mean(0) - target).mean() if w == "Training" else np.nan
            rows.append(dict(window=w, model=model, block=block, **summarize(score(x, g)), search_error=error))
    d = pd.DataFrame(rows)
    d.to_csv(HERE / "results/spy-blocks.csv", index=False)
    print(d.round(3).to_string(index=False))

    lengths = [dict(buffer=0, **summarize(score(training[None, :], training)))]
    lengths += [dict(buffer=n, **summarize(score(read_paths(f"length-{n}", 2263), training))) for n in LENGTHS]
    d = pd.DataFrame(lengths)
    d.to_csv(HERE / "results/buffer-length-reversal.csv", index=False)
    print(d.round(3).to_string(index=False))

    d = pd.DataFrame([dict(days="all", skewness=skew(training), after_loss=lagged(training[None, :], np.abs(training[None, :]), 5).mean()),
                      dict(days="outside 2020", **outside_2020(training))])
    d.to_csv(HERE / "results/spy-outside-2020.csv", index=False)
    print(d.round(3).to_string(index=False))
