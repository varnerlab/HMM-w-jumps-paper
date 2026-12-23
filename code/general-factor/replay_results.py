"""Collect complete replay checkpoints. Run replay_results.py WORK after both Julia studies.

For a first-seed reproduction use WORK --check SCRATCH_RESULTS. The compact files
contain the scalar estimates, four resamples per search, 95% ranges, settings and
heatmap means and ranges. The five full pair vectors per search stay compressed
in WORK/panel-BASE, in the upper-triangle order of the sorted stock tickers.
"""
import argparse
import gzip
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
import pandas as pd

DATA = Path(__file__).resolve().parent / "results"
BASES = range(5660, 5760)
WINDOWS = ("Training", "2025", "2026")
TICKERS = ("SPY", "NVDA", "JNJ", "JPM")
SEARCHES = ("Replay", "Replay and reversal", "Imperfect recall and reversal")
SINGLE = (*SEARCHES, "Replay, reversal and jumps")
PANEL = ("Replay", "Replay and jumps", "Imperfect recall")
FACTORS = {"Market": 1, "Sector raw": 12, "Sectors": 12, "Economic": 5, "Unmixed": 16, "General": 16}
HEATMAPS = ("Unmixed", "General")
INDEX = ["study", "ticker", "window", "model", "statistic"]
REPEATS = ["value", "draw1", "draw2", "draw3", "draw4"]
SUMMARY = "replay-search-summary.csv"
PAIRS = "replay-search-pairs.npz"


def read(folder, kind):
    return pd.read_csv(folder / f"{kind}.csv", dtype={"window": str}, float_precision="round_trip")


def means(data, study):
    """Read one set of cell means, keyed by the labels in the original study."""
    frame = pd.read_csv(data / SUMMARY, dtype={"window": str}, keep_default_na=False, float_precision="round_trip")
    keys = ["window", "model"]
    if study == "single":
        keys.insert(0, "ticker")
    return frame[frame.study == study].pivot(index=keys, columns="statistic", values="mean")


def check_grid(frame, dimensions):
    """Require exactly one row per expected combination, independent of file order."""
    expected = pd.MultiIndex.from_product(dimensions.values(), names=list(dimensions))
    actual = pd.MultiIndex.from_frame(frame[list(dimensions)])
    if len(actual) != len(expected) or not actual.is_unique or not actual.isin(expected).all():
        raise ValueError(f"Invalid {list(dimensions)} grid, expected {len(expected)} distinct rows")


def settings(folder, base, single):
    frame = read(folder, "settings")
    if single:
        check_grid(frame, dict(ticker=TICKERS, model=SEARCHES))
    else:
        counts = {name: 491 + nf for name, nf in FACTORS.items()}
        counts["Imperfect recall"] = counts["General"]
        if set(frame.model) != set(counts):
            raise ValueError(f"Unexpected specifications in {folder}")
        for name, group in frame.groupby("model"):
            if sorted(group.k) != list(range(1, counts[name] + 1)):
                raise ValueError(f"Incomplete settings for {name}, seed {base}")
        if frame.groupby("search")[["k", "n", "p"]].nunique().ne(1).any().any():
            raise ValueError(f"Conflicting shared settings in {folder}")
    if not frame.base.eq(base).all() or frame.isna().any().any():
        raise ValueError(f"Invalid settings in {folder}")
    return frame


def draw_statistics(frame, draws, medians, tails=None, averages=()):
    """Row zero uses all draws once. Each subsequent row indexes a sample with replacement."""
    columns = list(medians) + list(averages)
    values = frame[columns].to_numpy()[draws]
    result = dict(zip(medians, np.median(values[:, :, :len(medians)], axis=1).T))
    if averages:
        result.update(zip(averages, values[:, :, len(medians):].mean(axis=1).T))
    if tails:
        result[tails + "10"], result[tails + "90"] = np.quantile(
            values[:, :, columns.index(tails)], [.1, .9], axis=1)
    return result


def single_statistics(folder, base):
    """Pair the four generators on the same path numbers within each asset and period."""
    paths = read(folder, "paths")
    if len(paths) != len(WINDOWS) * len(TICKERS) * len(SINGLE) * 100:
        raise ValueError(f"Expected 4,800 paths in {folder}")
    rng = np.random.default_rng(11 + base - BASES.start)
    for period, window in enumerate(WINDOWS):
        frame = paths[paths.window == window]
        first = 88001 + 100 * period
        check_grid(frame, dict(ticker=TICKERS, model=SINGLE, seed=range(first, first + 100)))
        for ticker in TICKERS:
            draws = np.vstack([np.arange(100), rng.integers(100, size=(4, 100))])
            for model, group in frame[frame.ticker == ticker].groupby("model"):
                stats = draw_statistics(group.sort_values("seed"), draws,
                                        ["acf", "signed_acf", "ks", "w1", "signed1", "magnitude1", "magnitude5",
                                         "q05", "vr21"], "acf", ["kurt", "equal_months"])
                stats["w1"] *= 252 / 100  # daily percent to annual units
                stats["equal_months"] *= 100  # percent of 21-day blocks
                yield ("single", ticker, window, model), stats


def market_samples(samples, window, first):
    """Recover the same four sets of market indices used for stocks and matrices in Julia."""
    selected = samples[samples.window == window].sort_values("repeat", kind="stable")
    if not np.array_equal(selected.repeat, np.repeat(np.arange(1, 5), 40)):
        raise ValueError(f"Incomplete bootstrap samples for {window}")
    indices = selected.seed.to_numpy().reshape(4, 40) - first
    if indices.min() < 0 or indices.max() >= 40:
        raise ValueError(f"Unexpected market seeds for {window}")
    return np.vstack([np.arange(40), indices])


def specification_statistics(folder, tickers):
    """The Julia checkpoint has already taken each stock's median over the sampled markets."""
    dimensions = dict(window=WINDOWS, model=(*FACTORS, "Single index"), repeat=range(5))
    averages = read(folder, "averages")
    stocks = read(folder, "stocks")
    check_grid(averages, dimensions)
    check_grid(stocks, dict(**dimensions, ticker=tickers))
    columns = ["average_error", "average_within", "average_across"]
    markets = averages.set_index(list(dimensions))[columns]
    groups = stocks.groupby(list(dimensions))
    markets["ks"] = groups.ks.median()
    markets["ks90"] = groups.ks.quantile(.9)
    markets["ratio"] = groups.variance_ratio.median()
    markets["ratio10"] = groups.variance_ratio.quantile(.1)
    markets["ratio90"] = groups.variance_ratio.quantile(.9)
    return markets.sort_index()


def panel_statistics(folder, tickers):
    samples = read(folder, "samples")
    markets, panel, half = (read(folder, name) for name in ("markets", "panel", "half"))
    if (len(panel), len(markets), len(samples)) != (360, 840, 480):
        raise ValueError(f"Unexpected market or bootstrap counts in {folder}")
    specs = specification_statistics(folder, tickers)
    blocks = read(folder, "blocks")
    sector = blocks[(blocks["first"] == "Real Estate") & (blocks.second == "Utilities")]
    check_grid(sector, dict(window=WINDOWS, model=(*FACTORS, "Single index"), repeat=range(5)))
    if not panel.reversal.all() or not half.reversal.all():
        raise ValueError(f"Found a panel draw without reversal in {folder}")
    for period, window in enumerate(WINDOWS):
        first = 5661 + 1000 * period
        seeds = range(first, first + 40)
        draws = market_samples(samples, window, first)
        group = panel[panel.window == window]
        check_grid(group, dict(model=PANEL, seed=seeds))
        for model, frame in group.groupby("model"):
            stats = draw_statistics(frame.sort_values("seed"), draws, ["pair_error", "panel_joint", "stock_kurt",
                                    "stock_signed1", "stock_magnitude1", "stock_magnitude_error"])
            yield ("panel", "", window, model), stats
        if window == "Training":
            check_grid(half, dict(model=PANEL, seed=seeds))
            for model, frame in half.groupby("model"):
                stats = draw_statistics(frame.sort_values("seed"), draws,
                                        ["full", "spread", "lowest", "highest", "with_volatility"], "spread")
                yield ("half", "", window, model), stats

        group = markets[markets.window == window]
        check_grid(group, dict(model=(*FACTORS, "Single index"), seed=seeds))
        for model, frame in group.groupby("model"):
            stats = draw_statistics(frame.sort_values("seed"), draws, ["pair_error", "within", "across",
                                    "volatility", "joint", "stock_kurt", "stock_acf"], "pair_error")
            summary = specs.loc[(window, model)]
            stats.update({key: summary[key].to_numpy() for key in summary})
            if window == "Training" and model in HEATMAPS:
                block = sector[(sector.window == window) & (sector.model == model)]
                stats["real_estate_utilities"] = block.sort_values("repeat").correlation.to_numpy()
            yield ("spec", "", window, model), stats


def pair_statistics(work, bases, model, count):
    """Average per-search matrices and take pairwise quantiles over all four resamples per search."""
    total = np.zeros(count)
    samples = np.empty((4 * len(bases), count))
    for i, base in enumerate(bases):
        with gzip.open(work / f"panel-{base}" / f"pairs-{model}.f64.gz", "rb") as stream:
            values = np.frombuffer(stream.read(), dtype=np.float64).reshape(5, count)
        if not np.isfinite(values).all():
            raise ValueError(f"Nonfinite correlations for {model}, seed {base}")
        total += values[0]
        samples[4*i:4*i+4] = values[1:]
    # Bound the extra memory for order statistics independently of the pair count.
    result = np.empty((3, count))
    result[0] = total / len(bases)
    for start in range(0, count, 4096):
        chunk = slice(start, start + 4096)
        result[1:, chunk] = np.quantile(samples[:, chunk], [.025, .975], axis=0)
    return result


def heatmaps(data):
    """Recover each named stock pair and its two mean correlations from the compact archive."""
    with np.load(data / PAIRS) as archive:
        tickers = archive["tickers"]
        j, i = np.tril_indices(len(tickers), -1)  # Julia visits column j, then rows i < j
        return pd.DataFrame({"first": tickers[i], "second": tickers[j],
                             "direct": archive["Unmixed"][0], "general": archive["General"][0]})


def report_settings(settings):
    """Count each chosen setting, retaining ties in grid order."""
    counts = settings.groupby(["ticker", "model", "n", "p"]).size().rename("count").reset_index()
    counts = counts.sort_values(["ticker", "model", "count", "n", "p"], ascending=[True, True, False, True, True])
    report = []
    for (ticker, model), group in counts.groupby(["ticker", "model"]):
        first = group.iloc[0]
        limit = 2 if ticker != "SPY" and first["count"] < 60 else 1
        report.append(group.head(limit))
        if ticker == "SPY" and model == "Replay and reversal" and (first.n, first.p) != (10, .8):
            print("Redraw the SPY replay figure with the most frequent setting.")
    print(pd.concat(report).to_string(index=False))
    return counts


def collect(work, output, check=False):
    """Reject missing seeds before publishing anything. A check writes only to a separate folder."""
    if check and output.resolve() == DATA.resolve():
        raise ValueError("Use a scratch results directory for the one-seed check")
    bases = [BASES.start] if check else BASES
    for base in bases:
        for study in ("panel", "single"):
            folder = work / f"{study}-{base}"
            if not folder.is_dir():
                raise FileNotFoundError(folder)
    tickers = sorted(read(DATA, "universe").ticker)
    if len(set(tickers)) != len(tickers) or len(tickers) != 491:
        raise ValueError("Expected 491 stocks")
    rows, panel_settings, single_settings = [], [], []
    for base in bases:
        panel = work / f"panel-{base}"
        single = work / f"single-{base}"
        panel_settings.append(settings(panel, base, False))
        single_settings.append(settings(single, base, True))
        for records in (panel_statistics(panel, tickers), single_statistics(single, base)):
            for key, stats in records:
                for statistic, values in stats.items():
                    rows.append((base, *key, statistic, *values))

    frame = pd.DataFrame(rows, columns=["base", *INDEX, *REPEATS])
    groups = frame.groupby(INDEX, sort=True)
    if (frame.duplicated(["base", *INDEX]).any() or not groups.size().eq(len(bases)).all()
            or not np.isfinite(frame[REPEATS]).all().all()):
        raise ValueError("Incomplete or repeated replay statistics")
    # Order the samples by statistic, search and repeat. Never stack markets before reducing a search.
    ordered = frame.sort_values([*INDEX, "base"])
    samples = ordered[REPEATS[1:]].to_numpy().reshape(-1, 4 * len(bases))
    summary = groups.value.mean().rename("mean").to_frame()
    summary["low"], summary["high"] = np.quantile(samples, [.025, .975], axis=1)
    summary["searches"] = len(bases)
    summary["resamples"] = samples.shape[1]
    assets = pd.concat(single_settings, ignore_index=True)
    counts = report_settings(assets)
    count = len(tickers) * (len(tickers) - 1) // 2
    pairs = {model: pair_statistics(work, bases, model, count) for model in HEATMAPS}

    output.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory(dir=output) as temp:
        stage = Path(temp)
        frame.to_csv(stage / "replay-search-statistics.csv.gz", index=False)
        summary.to_csv(stage / SUMMARY)
        assets.to_csv(stage / "replay-search-single.csv", index=False)
        counts.to_csv(stage / "replay-search-counts.csv", index=False)
        pd.concat(panel_settings).to_csv(stage / "replay-search-panel.csv.gz", index=False)
        np.savez_compressed(stage / PAIRS, tickers=np.array(tickers), rows=["mean", "low", "high"], **pairs)
        size = sum(path.stat().st_size for path in stage.iterdir())
        if size >= 20_000_000:
            raise ValueError(f"Compact files require {size} bytes")
        for path in stage.iterdir():
            path.replace(output / path.name)
    print(f"Collected {len(summary):,} scalar statistics and {count:,} pairs per matrix "
          f"from {len(bases)} search seed{'s' if len(bases) > 1 else ''} in {size:,} bytes.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work", type=Path)
    parser.add_argument("--check", type=Path, metavar="SCRATCH_RESULTS")
    args = parser.parse_args()
    collect(args.work, args.check or DATA, check=args.check is not None)
