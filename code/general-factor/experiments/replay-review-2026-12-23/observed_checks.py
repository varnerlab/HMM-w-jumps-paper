"""Check the observed portfolio losses: resampled end dates, shuffled days and two simple estimates.

Usage: python experiments/replay-review-2026-12-23/observed_checks.py
The simulated markets stay fixed. Writes observed-resampling.csv, observed-shuffles.csv and simple-estimates.csv in results.
"""
from pathlib import Path
import numpy as np
import pandas as pd

HERE = Path(__file__).resolve().parent
STUDY = HERE.parents[1] / "results"
YEARS = ["2021", "2022", "2023", "2024", "2025", "2026"]
TEXT = {"fit": str, "window": str}
SHUFFLES = 10000
RESAMPLES = 20000 # with 2,000 the endpoints of the ranges moved by up to 0.2 points between seeds
daily = {w: d.sort_values("day").log_change.to_numpy() for w, d in pd.read_csv(HERE / "results/portfolio-observed-daily.csv", dtype=TEXT).groupby("window")}


def holdings(x):
    """Overlapping 21-day log changes in percent, ordered by end date."""
    total = np.r_[0, np.cumsum(x)]
    return 100 * (total[21:] - total[:-21])


def medians():
    """Median simulated fifth percentile by period: one row per search for replay and one row for every other generator."""
    seeds = pd.read_csv(STUDY / "replay-seed-statistics.csv", dtype=TEXT)
    seeds = seeds[(seeds.model == "Replay") & seeds.reversal & seeds.period.isin(YEARS)]
    result = {"Replay model": seeds.pivot(index="base", columns="period", values="q05")[YEARS].to_numpy()}
    frames = {y: pd.read_csv(STUDY / f"generator-study-portfolio-{'fixed' if y == '2026' else y}.csv", dtype=TEXT) for y in YEARS}
    for name, model, reversal in [("Original JumpHMM", "Original", False), ("Gaussian GARCH with a constant mean", "GARCH", False), ("Student-t GARCH with a constant mean", "t-GARCH", False),
                                   ("Gaussian GARCH with reversal", "GARCH", True), ("Student-t GARCH with reversal", "t-GARCH", True)]:
        result[name] = np.array([[f[(f.window == y) & (f.model == model) & (f.reversal == reversal)].q05.median() for y, f in frames.items()]])
    return result


if __name__ == "__main__":
    rng = np.random.default_rng(20261223)
    simulated = medians()
    changes = {y: holdings(daily[y]) for y in YEARS}
    observed = np.array([np.quantile(changes[y], .05) for y in YEARS])
    miss = lambda truth, name: np.abs(simulated[name] - truth).mean(axis=1).mean()

    # Average the errors within each search and then over searches, for every resampled set of six values.
    resampled_miss = lambda targets, name: np.abs(simulated[name][None] - targets[:, None]).mean(axis=2).mean(axis=1)

    # Resample blocks of consecutive end dates, wrapping from the end of a period to its start.
    rows = []
    for block in (10, 20, 40):
        targets = np.empty((RESAMPLES, len(YEARS)))
        for j, y in enumerate(YEARS):
            x = changes[y]
            starts = rng.integers(len(x), size=(RESAMPLES, -(-len(x) // block)))
            days = (starts[..., None] + np.arange(block)).reshape(RESAMPLES, -1)[:, :len(x)] % len(x)
            targets[:, j] = np.quantile(x[days], .05, axis=1)
        for name in list(simulated)[1:]:
            gaps = resampled_miss(targets, "Replay model") - resampled_miss(targets, name)
            rows.append(dict(block=block, comparator=name, difference=miss(observed, "Replay model") - miss(observed, name),
                             low=np.quantile(gaps, .025), high=np.quantile(gaps, .975)))
    pd.DataFrame(rows).to_csv(HERE / "results/observed-resampling.csv", index=False)
    print(pd.DataFrame(rows).round(3).to_string(index=False))

    # Shuffle the observed trading days of each period, with a separate random stream.
    rng = np.random.default_rng(20261224)
    rows = []
    for w in ["Training", *YEARS]:
        q = [np.quantile(holdings(rng.permutation(daily[w])), .05) for _ in range(SHUFFLES)]
        rows.append(dict(window=w, observed=np.quantile(holdings(daily[w]), .05), median=np.median(q), lower=np.quantile(q, .1), upper=np.quantile(q, .9)))
    pd.DataFrame(rows).to_csv(HERE / "results/observed-shuffles.csv", index=False)
    print(pd.DataFrame(rows).round(2).to_string(index=False))

    # Two estimates without a model of daily growth: blocks of 21 training days, and the median annual value of the fitting years.
    blocks = pd.read_csv(STUDY / "portfolio-history-blocks.csv", dtype={"fit_window": str, "window": str})
    blocks = blocks[(blocks.block == 21) & (blocks.fit_window == blocks.window) & (blocks.seed > 0)]
    training = pd.read_csv(HERE / "results/portfolio-observed-daily.csv", dtype=TEXT)
    training = training[training.window == "Training"].sort_values("day")
    annual = {int(y): np.quantile(holdings(d.log_change.to_numpy()), .05) for y, d in training.groupby("year")}
    rows = []
    for j, y in enumerate(YEARS):
        # The partial year 2026 uses the nine training years, and each earlier year uses the five years before it.
        years = range(2016, 2025) if y == "2026" else range(int(y) - 5, int(y))
        q = blocks[blocks.window == y].q05
        rows.append(dict(window=y, observed=observed[j], replay=simulated["Replay model"][:, j].mean(), annual=np.median([annual[v] for v in years]),
                         blocks=q.median() if len(q) else np.nan, blocks_lower=q.quantile(.1), blocks_upper=q.quantile(.9), block_markets=len(q),
                         blocks_below=(q < observed[j]).mean() if len(q) else np.nan))
    d = pd.DataFrame(rows)
    d["blocks_score"] = d.blocks_upper - d.blocks_lower + 10 * (d.blocks_lower - d.observed).clip(lower=0) + 10 * (d.observed - d.blocks_upper).clip(lower=0)
    d.to_csv(HERE / "results/simple-estimates.csv", index=False)
    print(d.round(2).to_string(index=False))
    five = d.window != "2026"
    replay = np.abs(simulated["Replay model"] - observed)
    print("Annual median, six periods:", (d.annual - d.observed).abs().mean())
    print("Blocks and replay, 2021-2025:", (d.blocks - d.observed).abs()[five].mean(), replay[:, :5].mean(axis=1).mean(), "block score", d.blocks_score[five].mean())
