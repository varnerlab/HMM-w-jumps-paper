"""Print the generator comparison on the 44-stock portfolio, the 491-stock panel and the half-year correlations."""
import argparse
from pathlib import Path
import numpy as np
import pandas as pd
from replay_results import means, PANEL, SUMMARY

DATA = Path(__file__).resolve().parent / "results"
FITS = ["fixed", *map(str, range(2021, 2026))]
YEARS = ["2021", "2022", "2023", "2024", "2025", "2026"]
SPECIFICATIONS = ["Market", "Sector-raw", "Sectors", "Economic", "Unmixed", "General"]
BASES = range(5660, 5760)
LONG_2025 = "2025 (2016-24 fit)"
PERIODS = [*YEARS, "Training", LONG_2025]
REPLAY = [("Replay", False), ("Replay", True), ("Replay and jumps", True), ("Imperfect recall", True)]
SHAPE = ["excess_kurtosis", "signed1", "magnitude1", "signed", "magnitude", "volatility", "within_error", "across_error",
         "joint", "vr21", "vr63", "calm", "typical", "rough"]
BOOT = [f"resampled_q05_{i}" for i in range(1, 5)]


def label(frame):
    frame["name"] = frame.model + np.where(frame.reversal, " + reversal", "")
    return frame


def read_markets(files):
    """Keep the extra 2025 evaluation separate from the six later periods."""
    frame = pd.concat([pd.read_csv(f, dtype={"fit": str, "window": str}) for f in files], ignore_index=True)
    frame["period"] = np.where((frame.fit == "fixed") & (frame.window == "2025"), LONG_2025, frame.window)
    return frame


def resampled_medians(draws, rng, count):
    """Retain the original order of the draws, one resample per year in each repeat."""
    return np.array([[np.median(rng.choice(draws[y], 1000)) for y in YEARS] for _ in range(count)])


def period_statistics(markets):
    """Reduce each set of 1,000 markets before averaging over searches."""
    groups = markets.groupby("period", sort=False)
    if set(groups.groups) != set(PERIODS) or not groups.size().eq(1000).all() or not groups.seed.nunique().eq(1000).all():
        raise ValueError("Expected 1,000 distinct market seeds per period")
    stats = groups[["q05", *SHAPE]].median()
    stats[["excess_kurtosis", "equal_months"]] = groups[["excess_kurtosis", "equal_months"]].mean()
    stats["lower"] = groups.q05.quantile(.1)
    stats["upper"] = groups.q05.quantile(.9)
    stats[["fit", "window"]] = groups[["fit", "window"]].first()
    return stats


def collect(work, original):
    """Write compact search statistics and settings from the six checkpoints per seed."""
    rng = {key: np.random.default_rng(11) for key in REPLAY}
    reference = original[original.model == "Observed"].set_index("period").q05
    keys = ["model", "reversal", "period", "seed"]
    expected = original[original.model.isin(["Replay", "Replay and jumps", "Imperfect recall"])]
    expected = expected.set_index(keys).sort_index().index
    results, settings = [], []
    for base in BASES:
        markets = read_markets([work / f"markets-{fit}-{base}.csv" for fit in FITS])
        if not markets.set_index(keys).sort_index().index.equals(expected):
            raise ValueError(f"Unexpected market keys for search {base}")
        for key, d in markets.groupby(["model", "reversal"]):
            stats = period_statistics(d)
            draws = {y: d[d.period == y].sort_values("seed").q05.to_numpy() for y in YEARS}
            stats.loc[YEARS, BOOT] = resampled_medians(draws, rng[key], 4).T
            stats["below_observed"] = (d.q05 < d.period.map(reference)).groupby(d.period).mean()
            stats["absolute_error"] = (stats.q05 - reference).abs()
            stats["inside"] = (stats.lower <= reference.loc[stats.index]) & (reference.loc[stats.index] <= stats.upper)
            results.append(stats.reset_index().assign(base=base, model=key[0], reversal=key[1]))
        for fit in FITS:
            s = pd.read_csv(work / f"settings-{fit}-{base}.csv", dtype={"fit": str})
            counts = s.groupby("search").position.nunique().to_dict()
            if (len(s) != 180 or not s.fit.eq(fit).all() or not s.base.eq(base).all()
                    or counts != {"replay": 60, "both": 60, "imperfect": 60}):
                raise ValueError(f"Incomplete settings for {fit}, search {base}")
            settings.append(s)
    frame = pd.concat(results, ignore_index=True)
    first = ["base", "fit", "window", "period", "model", "reversal"]
    frame[first + [c for c in frame if c not in first]].to_csv(DATA / "replay-seed-statistics.csv", index=False)
    pd.concat(settings, ignore_index=True).to_csv(DATA / "replay-seed-settings.csv", index=False)


def portfolio():
    """Read all market scores for the original comparison."""
    return read_markets([DATA / f"{study}-study-portfolio-{fit}.csv"
                         for study in ("generator", "continuous") for fit in FITS])


def portfolio_rows(frame):
    """Compute each table cell within a search, then average the cells across searches."""
    seeds = pd.read_csv(DATA / "replay-seed-statistics.csv", dtype={"fit": str, "window": str})
    observed = frame[frame.model == "Observed"].set_index("period")
    target = observed.loc[YEARS, "q05"].to_numpy()
    rows, shapes = [], [observed.reset_index()]
    for key, d in frame[frame.model != "Observed"].groupby(["model", "reversal"], sort=False):
        model, reversal = key
        if key in REPLAY:
            stats = seeds[(seeds.model == model) & (seeds.reversal == reversal)]
            order = pd.MultiIndex.from_product([BASES, PERIODS], names=["base", "period"])
            stats = stats.set_index(["base", "period"], verify_integrity=True).loc[order].reset_index()
            later = stats[stats.period.isin(YEARS)]
            # Each row of samples contains six year medians from the same search and repeat.
            samples = np.vstack([group[BOOT].to_numpy().T for _, group in later.groupby("base")])
            if samples.shape != (400, 6) or not np.isfinite(samples).all():
                raise ValueError(f"Incomplete resamples for {key}")
            worse = stats.loc[stats.period == "2022", "below_observed"].mean()
        else:
            stats = period_statistics(d).reset_index().assign(model=model, reversal=reversal)
            later = stats.set_index("period").loc[YEARS]
            draws = {y: d[d.period == y].q05.to_numpy() for y in YEARS}
            samples = resampled_medians(draws, np.random.default_rng(11), 400)
            worse = np.mean(draws["2022"] < observed.loc["2022", "q05"])
        shapes.append(stats)
        medians = later.q05.to_numpy().reshape(-1, len(YEARS))
        lower = later.lower.to_numpy().reshape(medians.shape)
        upper = later.upper.to_numpy().reshape(medians.shape)
        misses = np.abs(medians - target).mean(axis=1)
        inside = ((lower <= target) & (target <= upper)).sum(axis=1)
        low, high = np.quantile(np.abs(samples - target).mean(axis=1), [.025, .975])
        training = stats[stats.period == "Training"]
        rows.append(dict(model=model, reversal=reversal, **dict(zip(YEARS, medians.mean(axis=0))),
                         miss=misses.mean(), low=low, high=high, too_deep=(medians - target).mean(),
                         inside=inside.mean(), width=(upper - lower).mean(), worse_2022=worse,
                         training=training.q05.mean(), long_2025=stats[stats.period == LONG_2025].q05.mean(),
                         magnitude=training.magnitude.mean(), kurtosis=training.excess_kurtosis.mean(),
                         equal=100 * training.equal_months.mean(), minimum=misses.min(), maximum=misses.max()))
    return label(pd.DataFrame(rows)).set_index(["model", "reversal"]), label(pd.concat(shapes, ignore_index=True))


def loss_table(frame, rows):
    observed = frame[frame.model == "Observed"].set_index("period").q05
    print("Observed", observed.round(2).to_dict())
    report = rows.set_index("name").rename_axis(None)
    report["inside"] = [f"{x:.1f}" if key in REPLAY else f"{x:.0f}" for key, x in rows.inside.items()]
    print(report.to_string(float_format="{:.2f}".format, formatters={
        "magnitude": "{:.3f}".format,
        "kurtosis": "{:.1f}".format, "equal": "{:.1f}".format}))


def shape_table(frame, periods, title):
    print("\n" + title)
    print(frame[frame.period.isin(periods)].groupby("name", sort=False)[SHAPE].mean().round(3).to_string())


def panel_rows(data):
    """Combine ordinary market medians with means of search-specific medians."""
    frame = pd.read_csv(data / "generator-study-panel.csv", dtype={"window": str})
    replay = means(data, "panel").reset_index().assign(reversal=True)
    keys = ["window", "model", "reversal"]
    replay = replay.set_index(keys)
    fixed = frame[~frame.model.isin(PANEL)].groupby(keys, sort=False)[list(replay)].median()
    return pd.concat([fixed, replay], verify_integrity=True)


def half_year_rows(data):
    """Each end of the central interval is averaged separately over searches."""
    frame = pd.read_csv(data / "correlation-blocks.csv")
    replay = means(data, "half").loc["Training"].reset_index().assign(reversal=True)
    keys = ["model", "reversal"]
    groups = frame[~frame.model.isin(PANEL)].groupby(keys, sort=False)
    fixed = groups[["full", "spread", "lowest", "highest", "with_volatility"]].median()
    fixed["spread10"] = groups.spread.quantile(.1)
    fixed["spread90"] = groups.spread.quantile(.9)
    return pd.concat([fixed, replay.set_index(keys)], verify_integrity=True)


def panel():
    print("\n491 stocks")
    print(panel_rows(DATA).round(3).to_string())


def blocks():
    print("\nHalf-year mean correlations")
    print(half_year_rows(DATA).round(3).to_string())


def original_specifications(kind):
    """Read the original JumpHMM comparison, including the resampled single index."""
    return pd.concat([pd.read_csv(DATA / f"specs-original-{s}-{kind}.csv", dtype={"window": str})
                      for s in SPECIFICATIONS])


def specifications():
    markets = original_specifications("markets")
    averages = original_specifications("averages")
    stocks = original_specifications("stocks")
    keys = ["window", "model"]
    table = markets.groupby(keys)[["pair_error", "within", "across", "volatility", "joint", "stock_kurt", "stock_acf"]].median()
    table = table.join(averages.set_index(keys)).join(stocks.groupby(keys).agg(ks=("ks", "median"), ratio=("variance_ratio", "median")))
    print("\nSpecifications, original")
    print(table.round(3).to_string())
    print("\nSpecifications, replay")
    print(means(DATA, "spec").round(3).to_string(na_rep="---"))


if __name__ == "__main__":
    pd.set_option("display.width", 250)
    parser = argparse.ArgumentParser()
    parser.add_argument("--collect", type=Path, metavar="WORK", help="reduce the portfolio checkpoints before reporting")
    args = parser.parse_args()
    results = portfolio()
    if args.collect:
        collect(args.collect, results)
    rows, shapes = portfolio_rows(results)
    loss_table(results, rows)
    shape_table(shapes, ["Training"], "Training portfolio")
    shape_table(shapes, YEARS, "Average over the six later periods")
    if (DATA / SUMMARY).exists():
        panel()
        blocks()
        specifications()
    else:
        print("Run replay_results.py WORK after both search studies to include panel statistics.")
