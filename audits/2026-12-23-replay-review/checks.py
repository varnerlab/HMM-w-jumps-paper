"""Reproduce the reviewer diagnostics without refitting the full simulation study.

Run python audits/2026-12-23-replay-review/checks.py from the paper checkout.
Requires Python 3.11+, NumPy, pandas and SciPy. The optional price checks also
need h5py and the original practicum snapshot. No manuscript files are written.
"""
from pathlib import Path
from datetime import date
from hashlib import sha256
import os
import tomllib

import numpy as np
import pandas as pd
from scipy.stats import kurtosis, laplace, t

ROOT = Path(__file__).resolve().parents[2]
STUDY = ROOT / "code/general-factor"
DATA = STUDY / "results"
YEARS = [str(y) for y in range(2021, 2027)]
REPLAY = "Replay + reversal"
FULL = ["Original", "No jumps", "Replay", REPLAY, "GARCH + reversal",
        "t-GARCH + reversal", "Three-state HMM + reversal", "Imperfect recall + reversal"]
RUN = tomllib.loads((DATA / "run.toml").read_text())


def read(name):
    return pd.read_csv(DATA / (name + ".csv"), dtype={"fit": str, "window": str})


def show(title, frame):
    print("\n" + title)
    print(frame.to_string(float_format=lambda v: f"{v:.5f}"))


def q05(daily_log):
    return np.quantile(np.convolve(100 * daily_log, np.ones(21), mode="valid"), 0.05)


def raw_prices():
    """Recover each observed portfolio target from the archived level data."""
    default = ROOT.parent / "CHEME-4660-5660-Practicum-Fall-2026/data"
    folder = Path(os.environ.get("JUMPHMM_PRICE_DATA", default))
    if not (folder / "prices.jld2").exists():
        print("No practicum snapshot. Skipping raw price check.")
        return
    import h5py

    for name, expected in RUN["input_sha256"].items():
        filename = (STUDY if name.startswith("fred-") else folder) / name
        assert sha256(filename.read_bytes()).hexdigest() == expected
    with h5py.File(folder / "prices.jld2", "r") as data:
        ticks = list(data["tickers"].asstr()[:])
        quotes = data["close"][:].T
        dates = [date.fromordinal(int(v)) for v in data["dates"][:]["instant"]["periods"]["value"]]
    y = np.array([d.year for d in dates])
    positions = [ticks.index(s) for s in read("sector-portfolio-holdings").ticker]
    assert len(set(positions)) == 44
    yearly, checks, holdings = {}, [], {}
    rng = np.random.default_rng(36566)
    shuffled = []
    for window in ["Training", *map(str, range(2016, 2027))]:
        period = y <= 2024 if window == "Training" else y == int(window)
        prices = quotes[period]
        log_r = np.log((prices[1:, positions] / prices[:-1, positions]).mean(axis=1))
        market = np.log(prices[1:, ticks.index("SPY")] / prices[:-1, ticks.index("SPY")])
        yearly[window] = q05(log_r)
        if window in ["Training", "2025", "2026"]:
            np.testing.assert_allclose(market * 100, spy_data()[window], atol=1e-10)
        if window == "Training" or window in YEARS:
            checks.append([window, len(log_r), len(log_r) - 20, yearly[window], q05(market)])
            holdings[window] = np.convolve(100 * log_r, np.ones(21), mode="valid")
            # Whole-date permutations commute with rebalancing at the same weights every day.
            scores = [q05(rng.permutation(log_r)) for _ in range(1000)]
            shuffled.append([window, yearly[window], *np.quantile(scores, [.1, .5, .9])])
    show("Observed fifth percentiles of 21-day log changes (%)",
         pd.DataFrame(checks, columns=["Window", "Days", "Holdings", "Portfolio", "SPY"]))
    show("Observed portfolio fifth percentiles before and after 1,000 date permutations",
         pd.DataFrame(shuffled, columns=["Window", "Observed", "P10", "Median", "P90"]))
    return yearly, holdings


def date_sensitivity(holdings, both):
    """Change observed targets together for all methods, holding fitted simulations fixed."""
    results = []
    for block in [10, 20, 40]:
        rng = np.random.default_rng(20261223 + block)
        errors = {key: np.zeros(2000) for key in FULL}
        for w in YEARS:
            x = holdings[w]
            # Only completed holdings enter. No 21-day sum crosses a resampling boundary.
            starts = rng.integers(len(x), size=(2000, (len(x) + block - 1) // block))
            idx = (starts[:, :, None] + np.arange(block)) % len(x)
            target = np.quantile(x[idx.reshape(2000, -1)[:, :len(x)]], .05, axis=1)
            for key in FULL:
                estimates = both[(both.window == w) & (both.name == key)].q05.to_numpy()
                errors[key] += np.abs(target[:, None] - estimates).mean(axis=1) / 6
        for key in ["Original", "GARCH + reversal", "t-GARCH + reversal"]:
            contrast = errors[REPLAY] - errors[key]
            results.append([block, key, *np.quantile(contrast, [.025, .5, .975])])
    show("Resampled observed targets, replay miss minus comparator miss",
         pd.DataFrame(results, columns=["Block", "Comparator", "2.5%", "Median", "97.5%"]))


def spy_data():
    prices = pd.concat([read("spy-daily"), read("spy-2026-daily")])
    return {w: g.daily_percent.to_numpy() for w, g in prices.groupby("window")}


def summarize_portfolios(yearly):
    # The 2025 evaluation from the nine-year fit is distinct from the rolling comparison.
    draws = pd.concat([read(f"{kind}-study-portfolio-{fit}") for kind in ["generator", "continuous"]
                       for fit in [*YEARS[:-1], "fixed"]], ignore_index=True)
    training = draws[(draws.window == "Training") & (draws.fit == "fixed")]
    k = training[(training.model == "t-GARCH") & training.reversal].excess_kurtosis
    print("Student-t GARCH with reversal, training portfolio mean, median, maximum, top ten share",
          k.mean(), k.median(), k.max(), k.nlargest(10).sum() / k.sum())
    show("Training portfolio, market medians", training[training.model.isin(["Observed", "No jumps"])]
         .groupby(["model", "reversal"])[["vr21", "signed1", "magnitude"]].median())
    draws = draws[(draws.fit == draws.window) | ((draws.fit == "fixed") & (draws.window == "2026"))]
    truth = draws[draws.model == "Observed"].set_index("window").q05.loc[YEARS]
    if yearly:
        np.testing.assert_allclose(truth, [yearly[w] for w in YEARS], atol=1e-9)
    rows = read("replay-seed-statistics")
    show("Replay by period and fit, means of search statistics",
         rows[rows.model == "Replay"].groupby(["reversal", "period"])[
             ["q05", "absolute_error", "lower", "upper", "vr21", "volatility", "magnitude", "signed1"]].mean())
    rows = rows[rows.period.isin(YEARS)].copy()
    assert rows.groupby(["model", "reversal", "period"]).base.nunique().eq(100).all()
    # Start with the market-level data for each generator without a replay search.
    fixed = draws[draws.model.isin(["Original", "No jumps", "Three-state HMM", "GARCH", "t-GARCH"])]
    groups = fixed.groupby(["model", "reversal", "window"])
    assert groups.seed.nunique().eq(1000).all()
    med = groups[["q05", "magnitude", "signed1", "volatility", "vr21"]].median()
    med["lower"] = groups.q05.quantile(.1)
    med["upper"] = groups.q05.quantile(.9)
    med["below_observed"] = (fixed.q05 < fixed.window.map(truth)).groupby(
        [fixed.model, fixed.reversal, fixed.window]).mean()
    both = pd.concat([rows, med.reset_index().assign(base=0)], ignore_index=True)
    both["name"] = both.model + np.where(both.reversal, " + reversal", "")
    both["gap"] = both.q05 - both.window.map(truth)
    both["miss"] = both.gap.abs()
    both["width"] = both.upper - both.lower
    # Gneiting and Raftery (2007), section 6.2. The outside penalty is 2 / 0.20.
    y = both.window.map(truth)
    outside = np.maximum(0, np.maximum(both.lower - y, y - both.upper))
    both["score80"] = both.width + 10 * outside
    both["inside80"] = (outside == 0).astype(int)
    per_year = both.groupby(["name", "window"])[["gap", "miss", "width", "score80", "inside80",
                                               "magnitude", "volatility", "signed1", "vr21"]].mean()
    overview = per_year.groupby("name").mean()
    overview.inside80 *= 6
    show("Six-period averages and number inside the central 80% range", overview)
    show("Signed errors in log percentage points (positive means too mild)",
         per_year.gap.unstack().loc[FULL])
    show("Fraction of simulated fifth percentiles below the 2022 observation",
         both[both.window == "2022"].groupby("name").below_observed.mean().loc[FULL])
    errors = per_year.miss.unstack().loc[FULL]
    show("Average miss after omitting the named year", pd.DataFrame(
        {w: errors.drop(columns=w).mean(axis=1) for w in YEARS}))
    search_losses = both.groupby(["name", "base"]).miss.mean().unstack(0)
    for name in ["GARCH + reversal", "t-GARCH + reversal", "Replay and jumps + reversal",
                 "Imperfect recall + reversal"]:
        other = search_losses[name].dropna().to_numpy()
        print("Searches with a smaller miss than replay plus reversal", name,
              np.sum(other < search_losses[REPLAY].dropna().to_numpy()))
    show("Observed magnitudes and dependence",
         draws[draws.model == "Observed"].set_index("window").loc[YEARS, ["volatility", "signed1", "vr21"]])
    # Compare on five years so that all generators have 1,000 markets per evaluation period.
    blocks = read("portfolio-history-blocks")
    blocks = blocks[(blocks.block == 21) & (blocks.fit_window.astype(str) == blocks.window)]
    assert blocks.groupby("window").seed.nunique().eq(1000).all()
    block_gap = blocks.groupby("window").q05.median() - truth.iloc[:5]
    print("Five-year historical block miss", block_gap.abs().mean())
    print("Five-year replay miss", per_year.loc[REPLAY].loc[YEARS[:-1], "miss"].mean())
    if yearly:
        # A retrospective benchmark for a typical annual statistic, with the same training years.
        annual = [np.median([yearly[str(v)] for v in
                             (range(2016, 2025) if w == "2026" else range(int(w)-5, int(w)))]) for w in YEARS]
        comparison = pd.DataFrame({"observed": truth, "median of annual percentiles": annual})
        comparison["miss"] = (comparison.iloc[:, 0] - comparison.iloc[:, 1]).abs()
        show("Historical annual median control", comparison)
        print("Six-period mean absolute error of annual median control", comparison.miss.mean())
    return both


def state_check():
    """Check the one-day mixture on SPY before reversal using Algorithms 1 and 2."""
    g = spy_data()["Training"] * 2.52
    center = np.median(g)
    edges = laplace.ppf(np.linspace(0, 1, 101), loc=center, scale=np.abs(g - center).mean())
    s = np.searchsorted(edges[1:-1], g, side="right")
    counts = np.zeros((100, 100))
    np.add.at(counts, (s[:-1], s[1:]), 1)
    print("Observed transitions, occupied cells, min/median/max row counts",
          int(counts.sum()), np.count_nonzero(counts), np.quantile(counts.sum(1), [0, .5, 1]))
    assert counts.sum(1).min() > 1
    transition = counts / counts.sum(1, keepdims=True)
    mu = np.array([g[s == k].mean() for k in range(100)])
    sd = np.array([g[s == k].std(ddof=1) for k in range(100)])
    sd[sd < 1e-12] = g.std(ddof=1)

    def stationary(kernel):
        a = kernel.T - np.eye(100)
        a[-1] = 1
        prob = np.linalg.solve(a, np.eye(100)[-1])
        assert min(prob) > 0 and np.allclose(prob @ kernel, prob)
        return prob

    base = stationary(transition)
    mirror = .5 * (np.eye(100) + np.eye(100)[::-1])
    replay = stationary(.2 * transition + .8 * mirror)
    print("State probability total variation at p = 0 versus 0.8", np.abs(base - replay).sum()/2)
    for p, prob in [(0, base), (.8, replay)]:
        # The unshifted emission can cross a bin boundary before the mean correction.
        inside = t.cdf((edges[1:] - mu) / sd, 5) - t.cdf((edges[:-1] - mu) / sd, 5)
        loc = mu - (prob - base) @ mu
        exceed = t.cdf((-5.04 - loc) / sd, 5) + t.sf((5.04 - loc) / sd, 5)
        print("p, fraction outside source bin before shift, daily chance of |log change| > 2%",
              p, 1 - prob @ inside, prob @ exceed)
        for scale in [1, np.sqrt(3/5)]:
            centered = loc - prob @ loc
            variance = (scale * sd)**2 * 5/3
            # The standardized Student-t with five degrees of freedom has fourth moment 9.
            m4 = prob @ (centered**4 + 6 * centered**2 * variance + 9 * variance**2)
            m2 = prob @ (centered**2 + variance)
            print("scale multiplier, annualized volatility (%), stationary excess kurtosis",
                  scale, np.sqrt(m2/252)*100, m4/m2**2-3)


def single_and_panel():
    p = read("replay-single-paths")
    stats = p[p.ticker == "SPY"].groupby(["window", "model"]).agg(
        acf=("acf", "median"), signed=("signed_acf", "median"), excess=("kurt", "mean"),
        q05=("q05", "median"), vr21=("vr21", "median"), lag5=("magnitude5", "median"))
    show("SPY separate simulation batch, first search only", stats)
    # Compare the median discrepancy of individual paths with the discrepancy of the mean.
    first = p[(p.ticker == "SPY") & (p.window == "Training") & (p.model == "Replay and reversal")]
    param = read("parametric-validation")
    table = param[(param.window == "Training") & (param.model != "Laplace iid")]
    x = pd.concat([first, table], ignore_index=True)
    x["error"] = (x["kurt"] - kurtosis(spy_data()["Training"])).abs()
    show("Training SPY excess kurtosis in the modal replay fit and Table 3 GARCH paths",
         x.groupby("model").agg(mean=("kurt", "mean"), median=("kurt", "median"),
                                median_absolute_error=("error", "median"), maximum=("kurt", "max")))
    blocks = p[(p.ticker == "SPY") & (p.window == "Training")].copy()
    blocks["equal"] = np.rint(107 * blocks.equal_months).astype(int)
    show("Counts of low-dispersion months per training path, first search",
         blocks.groupby("model").equal.agg(median="median", p05=lambda x: x.quantile(.05),
                                          p95=lambda x: x.quantile(.95), at_most_one=lambda x: (x <= 1).sum()))
    samples = pd.read_csv(DATA / "replay-search-statistics.csv.gz")
    modal = samples.query('ticker == "SPY" and window == "Training" and model == "Replay and reversal"')
    show("Distinct training estimates across replay searches", modal.groupby("statistic").value.nunique())
    show("Search counts by mean excess kurtosis", modal[modal.statistic == "kurt"].value.value_counts())
    results = read("replay-search-summary")
    show("SPY search averages", results[(results.ticker == "SPY") & (results.model == "Replay and reversal")]
         .pivot(index="statistic", columns="window", values="mean"))
    show("SPY buffer only, search averages", results[(results.ticker == "SPY") & (results.model == "Replay")]
         .pivot(index="statistic", columns="window", values="mean"))
    show("General factor model with replay, search averages",
         results[(results.study == "spec") & (results.model == "General")]
         .pivot(index="statistic", columns="window", values="mean"))
    source = read("generator-study-panel")
    show("Observed panel diagnostics", source[source.model == "Observed"].set_index("window")[
        ["panel_joint", "stock_magnitude1", "stock_kurt"]])
    curve = read("replay-single-acf")
    for model in ["Ordinary", "Replay and reversal"]:
        estimated = curve[curve.model == model]
        for name in ["observed", "center"]:
            mask = estimated[name].abs() < 1.96 / np.sqrt(2263)
            print(model, name, "first lag inside and last outside",
                  estimated.x[mask].min(), estimated.x[~mask].max())
    episode = read("episode-incidence")
    show("SPY episode controls, Table S8", episode[(episode.ticker == "SPY") & (episode.model == "Episodes")]
         .groupby(["window", "states"]).agg(kept=("candidate", "size"), drawn=("candidate", "max"),
                                            least_forced=("forced_days", "min")))
    candidates = read("spy-pareto-paths")
    show("Tables 3 and S10 episode batches", candidates[candidates.model.isin(["Unconditional", "Episode"])]
         .groupby(["window", "model"]).agg(drawn=("candidate", "max"), retained=("seed", "size"),
                                             with_episode=("forced", lambda s: (s > 0).sum()), acf=("acf", "median")))
    pairs = read("explained-variance")
    pairs["gain"] = pairs.economic_r2 - pairs.market_r2
    show("Figure 4 sector medians and median gains in percentage points",
         100 * pairs.groupby("sector")[["market_r2", "economic_r2", "gain"]].median())
    training = spy_data()["Training"] * 2.52
    print("Figure 3 values outside the axis limits", training[np.abs(training) > 25])
    for window, x in spy_data().items():
        print("SPY window, observations, excess kurtosis, lag 1, magnitude lag 5", window, len(x),
              kurtosis(x), np.corrcoef(x[1:], x[:-1])[0, 1], np.corrcoef(abs(x[5:]), abs(x[:-5]))[0, 1])
    b = read("buffer-length-paths")
    sums = b.groupby(["model", "buffer"])[["large", "days", "repeats", "eligible", "calm", "blocks"]].sum()
    show("Table S29 pooled rates (%)", 100 * pd.DataFrame(dict(large=sums.large/sums.days,
         repeat=sums.repeats/sums.eligible, calm=sums.calm/sums.blocks)))
    for name in ["garch-fit", "garch-t-fit"]:
        row = read(name).iloc[0]
        persist = row.alpha + row.beta
        print(name, "persistence, implied annualized unconditional volatility (%)",
              persist, np.sqrt(252 * row.omega / (1 - persist)))


def garch_sensitivity():
    """Compare two mean and variance specifications using the Table 3 seed schedule."""
    y = spy_data()["Training"]
    saved = read("parametric-validation")
    # Factor coordinate 1 is centered SPY divided by its sample standard deviation.
    fits = read("factor-generator-garch")
    rows = []
    for student in [False, True]:
        name = "t-GARCH" if student else "GARCH"
        for targeted in [False, True]:
            if targeted:
                row = fits[(fits.series == 1) & (fits.method == "targeted") &
                           (fits.student == student)].iloc[0]
                np.testing.assert_allclose(row.scale, y.std() / y.std(ddof=1))
                omega = row.omega * y.var(ddof=1)
                mu = y.mean() + row.mu * y.std(ddof=1)
            else:
                row = read("garch-t-fit" if student else "garch-fit").iloc[0]
                omega, mu = row.omega, row.mu
            variance = omega / (1 - row.alpha - row.beta)
            if targeted:
                np.testing.assert_allclose(variance, y.var())
            shocks = []
            for seed in range(15661, 15761):
                rng = np.random.default_rng(seed)
                z = (rng.standard_t(row.nu, len(y) + 1000) * np.sqrt((row.nu-2)/row.nu)
                     if student else rng.standard_normal(len(y) + 1000))
                shocks.append(z)
            innovations = []
            for z in np.array(shocks).T:
                e = np.sqrt(variance) * z
                innovations.append(e)
                variance = omega + row.alpha * e**2 + row.beta * variance
            x = np.array(innovations[1000:]).T + mu
            k = kurtosis(x, axis=1)

            def curve(values):
                a = np.abs(np.atleast_2d(values))
                corr = []
                for lag in range(1, 26):
                    left, right = a[:, :-lag], a[:, lag:]
                    left = left - left.mean(axis=1, keepdims=True)
                    right = right - right.mean(axis=1, keepdims=True)
                    corr.append((left * right).mean(axis=1) / (left.std(axis=1) * right.std(axis=1)))
                return np.array(corr).T

            acf = np.abs(curve(x) - curve(y)).mean(axis=1)
            if not targeted:
                ref = saved[(saved.window == "Training") & (saved.model == name)].sort_values("seed")
                np.testing.assert_allclose(k, ref["kurt"].to_numpy(), atol=1e-8)
                np.testing.assert_allclose(acf, ref.acf.to_numpy(), atol=1e-8)
            rows.append([name, targeted, row.alpha + row.beta, np.median(acf), np.mean(k),
                         np.median(k), np.max(k), np.median(x.std(axis=1, ddof=1)) * np.sqrt(252)])
    show("SPY sensitivity to targeting both sample mean and variance, no reversal",
         pd.DataFrame(rows, columns=["Model", "Targeted", "Persistence", "ACF", "Mean k",
                                     "Median k", "Max k", "Median vol (%)"]))


if __name__ == "__main__":
    package = ROOT.parent / "JumpHMM.jl/src"
    if package.exists():
        hashes = RUN["package_sha256"]
        differences = [name for name, digest in hashes.items()
                       if not (package / name).exists() or sha256((package / name).read_bytes()).hexdigest() != digest]
        print("Package sources checked", len(hashes), "differences", differences)
    snapshot = raw_prices()
    both = summarize_portfolios(snapshot[0] if snapshot else None)
    if snapshot:
        date_sensitivity(snapshot[1], both)
    state_check()
    single_and_panel()
    garch_sensitivity()
