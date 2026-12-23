"""Write the tables of the appendix on additional analyses.

The results come from experiments/replay-review-2026-12-23/results, and those with earlier index lists from
experiments/index-membership-2026-12-23/results. The comparison with block resampling and the buffer lengths with the
reversal term come from experiments/peer-review-2026-12-23/results.

Usage: python additional_tables.py [NAME ...]
Without names the script writes every table. With names it writes only those tables, for example `reversal-parts`.
"""
from pathlib import Path
import sys
import pandas as pd

HERE = Path(__file__).resolve().parent
NEW = HERE / "experiments/replay-review-2026-12-23/results"
LISTS = HERE / "experiments/index-membership-2026-12-23/results"
REVIEW = HERE / "experiments/peer-review-2026-12-23/results"
TABLE = HERE.parents[1] / "arxiv-paper/sections/general-factor"
YEARS = ["2021", "2022", "2023", "2024", "2025", "2026"]
TEXT = {"fit": str, "window": str}


def row(*cells):
    return " & ".join(str(c) for c in cells) + r" \\"


def write(name, spec, headers, lines, top=None):
    body = [rf"\begin{{tabular}}{{{spec}}}\toprule", *([top] if top else []), row(*headers), r"\midrule", *lines, r"\bottomrule\end{tabular}"]
    (TABLE / f"{name}-rows.tex").write_text("\n".join(body) + "\n")


def read(pattern):
    files = sorted(NEW.glob(pattern))
    assert files, pattern
    return pd.concat([pd.read_csv(f, dtype=TEXT) for f in files], ignore_index=True)


def observed_losses():
    return pd.read_csv(NEW / "portfolio-observed.csv", dtype=TEXT).set_index("window").q05


def add_errors(d):
    """Signed error, absolute error and interval score of every row against its observed fifth percentile."""
    o = d.window.map(observed_losses())
    assert o.notna().all()
    score = d.upper - d.lower + 10 * (d.lower - o).clip(lower=0) + 10 * (o - d.upper).clip(lower=0)
    return d.assign(error=d.q05 - o, gap=(d.q05 - o).abs(), score=score)


def later(d):
    """Keep the six periods of the main comparison: five rolling fits and 2026 from the 2016-2024 fit."""
    return d[((d.fit == "fixed") & (d.window == "2026")) | (d.fit == d.window)]


def garch_starts():
    d = pd.read_csv(NEW / "spy-garch-starts.csv")
    lines = []
    for (model, method), g in d.groupby(["model", "method"], sort=False):
        if lines:
            lines.append(r"\midrule")
        first = g.iloc[0]
        label = model.replace("Student-t", "Student-$t$")
        rule = "likelihood" if method == "likelihood" else "sample variance fixed"
        lines.append(rf"\multicolumn{{6}}{{l}}{{\emph{{{label}, {rule}, $\alpha+\beta={first.persistence:.5f}$, long-run volatility {first.long_run_volatility:.1f}\%}}}} \\")
        for r in g.itertuples():
            start = "Long-run variance" if r.start == "long run" else "Sample variance"
            lines.append(row(start, f"{r.burn:,}", f"{r.volatility_median:.1f}", f"{r.kurt_mean:.1f}", f"{r.kurt_median:.1f}", f"{r.clustering:.3f}"))
    write("garch-starts", "lrrrrr", ["Starting variance", "Days discarded", r"Volatility (\%)", "Mean ex. kurt.", "Median ex. kurt.", r"ACF error, $|g_t|$"], lines)


def spy_garch():
    d = pd.read_csv(NEW / "spy-garch-set.csv")
    paths = pd.read_csv(HERE / "results/replay-single-paths.csv", dtype=TEXT)
    paths = paths[(paths.ticker == "SPY") & (paths.window == "Training")]
    o = paths[paths.model == "Observed"].iloc[0]
    lines = [row("Observed", "---", "---", "---", "---", f"{o['kurt']:.2f}", f"{o['kurt']:.2f}", f"{o.q05:.2f}"), r"\midrule"]
    for model, label in [("Replay", "Replay buffer"), ("Replay and reversal", "Replay model")]:
        p = paths[paths.model == model]
        assert len(p) == 100
        lines.append(row(label, "no" if model == "Replay" else "yes", "---", f"{p.signed_acf.median():.3f}", f"{p.acf.median():.3f}",
                         f"{p['kurt'].mean():.2f}", f"{p['kurt'].median():.2f}", f"{p.q05.median():.2f}"))
    for method, title in [("likelihood", "GARCH fitted by likelihood"), ("sample variance", "GARCH with the long-run variance fixed at the sample variance")]:
        lines += [r"\midrule", rf"\multicolumn{{8}}{{l}}{{\emph{{{title}}}}} \\"]
        for r in d[d.method == method].itertuples():
            lines.append(row(r.model.replace("Student-t", "Student-$t$"), "yes" if r.reversal else "no", f"{r.persistence:.4f}", f"{r.signed:.3f}",
                             f"{r.magnitude:.3f}", f"{r.kurt_mean:.2f}", f"{r.kurt_median:.2f}", f"{r.q05:.2f}"))
    write("spy-garch", "lcrrrrrr", ["Generator", "Reversal", r"$\alpha+\beta$", r"ACF error, $g_t$", r"ACF error, $|g_t|$", "Mean ex. kurt.", "Median ex. kurt.", "5th pct."], lines)


PARTS = [("neither", "Neither part"), ("daily only", "Daily part only"), ("slow only", "Slow part only"), ("both", "Both parts"),
         ("both, daily part without 2020", "Both, $a$ without 2020")]


def reversal_parts():
    d = later(add_errors(pd.concat([read("reversal-parts-replay-*.csv"), read("reversal-parts-garch-scores-*.csv")], ignore_index=True)))
    d = d.assign(below=100 * d.below)
    o = observed_losses()
    p = pd.read_csv(NEW / "portfolio-observed.csv", dtype=TEXT).set_index("window").loc[YEARS]
    lines = [row("Observed", *(f"{o[y]:.2f}" for y in YEARS), "---", "---", "---", f"{p.signed1.mean():.3f}", f"{p.vr21.mean():.2f}")]
    for model, label in [("Replay", "Replay"), ("Gaussian GARCH", "Gaussian GARCH"), ("Student-t GARCH", "Student-$t$ GARCH")]:
        lines += [r"\midrule", rf"\multicolumn{{12}}{{l}}{{\emph{{{label}}}}} \\"]
        for part, name in PARTS:
            g = d[(d.model == model) & (d.part == part)]
            assert g.groupby("base").window.nunique().eq(6).all(), (model, part)
            q = g.groupby("window").q05.mean()
            m = g.groupby("base")[["gap", "score", "signed1", "vr21"]].mean().mean()
            lines.append(row(name, *(f"{q[y]:.2f}" for y in YEARS), f"{m.gap:.2f}", f"{m.score:.2f}", f"{g[g.window == '2022'].below.mean():.1f}",
                             f"{m.signed1:.3f}", f"{m.vr21:.2f}"))
    write("reversal-parts", "lrrrrrrrrrrr", ["Reversal term", *YEARS, "Miss", "Score", r"2022 (\%)", "Lag 1", "VR(21)"], lines)


def reversal_settings():
    """Shared pull and decay, and the spread of the daily coefficient, for the factor coordinates and the stock residuals."""
    d = read("reversal-parts-settings-*.csv").set_index(["fit", "part", "group"])
    lines = []
    for part, title in [("both", "All training days"), ("both, daily part without 2020", "Daily coefficient $a$ from days outside 2020")]:
        lines += [*([r"\midrule"] if lines else []), rf"\multicolumn{{9}}{{l}}{{\emph{{{title}}}}} \\"]
        for fit in [*YEARS[:5], "fixed"]:
            f, u = d.loc[(fit, part, "factors")], d.loc[(fit, part, "residuals")]
            years = "2016--2024" if fit == "fixed" else f"{int(fit) - 5}--{int(fit) - 1}"
            spread = lambda x: f"${x.daily_median:.3f}$ (${x.daily_low:.3f}$ to ${x.daily_high:.3f}$)"
            lines.append(row(years, f"${f.spy:.3f}$", spread(f), f"{f['κ']:.3f}", f"{f['ρ']:.3f}", "", spread(u), f"{u['κ']:.3f}", f"{u['ρ']:.3f}"))
    top = r" & \multicolumn{4}{c}{Factor coordinates} & & \multicolumn{3}{c}{Stock residuals} \\" + "\n" + r"\cmidrule(lr){2-5}\cmidrule(lr){7-9}"
    write("reversal-settings", "lrrrrcrrr", ["Training years", "$a$, SPY", "$a$, median (10th to 90th)", r"$\gamma$", r"$\rho$", "", "$a$, median (10th to 90th)", r"$\gamma$", r"$\rho$"], lines, top)


def refit_2026():
    d = add_errors(pd.read_csv(NEW / "cases-scores-refit.csv", dtype=TEXT))
    original = add_errors(later_original())
    lines = [row("Observed", *(f"{observed_losses()[y]:.2f}" for y in ("2025", "2026", "2025", "2026", "2026")))]
    names = {"HMM-NJ": "No jumps", "Replay": "Replay", "Gaussian GARCH": "GARCH", "Student-t GARCH": "t-GARCH"}
    for reversal in (False, True):
        lines += [r"\midrule", rf"\multicolumn{{6}}{{l}}{{\emph{{{'With' if reversal else 'Without'} the reversal term}}}} \\"]
        for model, saved in names.items():
            cells = [f"{original[(original.model == saved) & (original.reversal == reversal) & (original.window == w)].q05.mean():.2f}" for w in ("2025", "2026")]
            for case, window in [("453 stocks, 2016-2024", "2025"), ("453 stocks, 2016-2024", "2026"), ("453 stocks, 2021-2025", "2026")]:
                g = d[(d.case == case) & (d.window == window) & (d.model == model) & (d.reversal == reversal)]
                assert len(g) == (10 if model == "Replay" else 1), (case, window, model, len(g))
                cells.append(f"{g.q05.mean():.2f}")
            label = {"HMM-NJ": "HMM-NJ", "Replay": "Replay model" if reversal else "Replay buffer"}.get(model, model.replace("Student-t", "Student-$t$"))
            lines.append(row(label, *cells))
    top = "\n".join([r" & \multicolumn{4}{c}{2016--2024 fit} & 2021--2025 fit \\", r"\cmidrule(lr){2-5}\cmidrule(lr){6-6}",
                     r" & \multicolumn{2}{c}{491 stocks} & \multicolumn{2}{c}{453 stocks} & 453 stocks \\", r"\cmidrule(lr){2-3}\cmidrule(lr){4-5}\cmidrule(lr){6-6}"])
    write("refit-2026", "lrrrrr", ["Generator", "2025", "2026", "2025", "2026", "2026"], lines, top)


def later_original():
    """Fifth percentiles of the original 2016-2024 fit, for one search or the mean over the 100 searches."""
    markets = pd.read_csv(HERE / "results/generator-study-portfolio-fixed.csv", dtype=TEXT)
    markets = markets[markets.model.isin(["No jumps", "GARCH", "t-GARCH"]) & (markets.window != "Training")]
    g = markets.groupby(["window", "model", "reversal"]).q05
    rows = pd.DataFrame(dict(q05=g.median(), lower=g.quantile(.1), upper=g.quantile(.9))).reset_index()
    seeds = pd.read_csv(HERE / "results/replay-seed-statistics.csv", dtype=TEXT)
    seeds = seeds[(seeds.fit == "fixed") & (seeds.model == "Replay") & (seeds.window != "Training")]
    return pd.concat([rows, seeds.groupby(["window", "model", "reversal"])[["q05", "lower", "upper"]].mean().reset_index()], ignore_index=True)


CASES = [("Factor order: economic, SPY, sectors", "order: economic, market, sectors"), ("Factor order: sectors, SPY, economic", "order: sectors, market, economic"),
         ("Symmetric square root of $C$", "order: symmetric root"), ("Emission variance matched", "matched emission variance"), ("20 states", "20 states"),
         ("Five pseudocounts per row", "transition pseudocount 5"), ("Recall steps up to 8, same $n$ and $p$", "recall width 8, same settings")]


def portfolio_changes():
    d = later(add_errors(pd.concat([pd.read_csv(f, dtype=TEXT) for f in sorted(NEW.glob("cases-scores-20*.csv")) + [NEW / "cases-scores-fixed.csv"]], ignore_index=True)))
    base = d[(d.case == "base") & (d.model == "Replay")]
    fits = add_errors(later(garch_base()))
    lines = [row("Observed", *(f"{observed_losses()[y]:.2f}" for y in YEARS), "---", "---", "---", "---", "---")]

    def add(label, g):
        assert g.groupby("base").window.nunique().eq(6).all(), label
        q = g.groupby("window").q05.mean()
        m = g.groupby("base")[["gap", "score", "clustering", "kurt", "equal"]].mean().mean()
        lines.append(row(label, *(f"{q[y]:.2f}" for y in YEARS), f"{m.gap:.2f}", f"{m.score:.2f}", f"{m.clustering:.3f}", f"{m['kurt']:.1f}", f"{m.equal:.1f}"))

    for model, title in [("Replay", "Replay model"), ("Gaussian GARCH", "Gaussian GARCH with the reversal term"), ("Student-t GARCH", "Student-$t$ GARCH with the reversal term")]:
        lines += [r"\midrule", rf"\multicolumn{{12}}{{l}}{{\emph{{{title}}}}} \\"]
        add("Settings of the main comparison", base if model == "Replay" else fits[fits.model == model])
        for label, case in CASES:
            g = d[(d.case == case) & (d.model == model)]
            if len(g):
                add(label, g)
    write("portfolio-changes", "lrrrrrrrrrrr", ["Change", *YEARS, "Miss", "Score", r"ACF error, $|g_t|$", "Ex. kurt.", r"Equal (\%)"], lines)


def garch_base():
    """The original GARCH markets with the reversal term, scored like the other cases."""
    rows = []
    for fit in ["2021", "2022", "2023", "2024", "2025", "fixed"]:
        m = pd.read_csv(HERE / f"results/generator-study-portfolio-{fit}.csv", dtype=TEXT)
        for saved, model in [("GARCH", "Gaussian GARCH"), ("t-GARCH", "Student-t GARCH")]:
            for window, g in m[(m.model == saved) & m.reversal & (m.window != "Training")].groupby("window"):
                assert len(g) == 1000
                rows.append(dict(fit=fit, window=window, model=model, base=0, q05=g.q05.median(), lower=g.q05.quantile(.1), upper=g.q05.quantile(.9),
                                 clustering=g.magnitude.median(), kurt=g.excess_kurtosis.mean(), equal=100 * g.equal_months.mean()))
    return pd.DataFrame(rows)


ROSTER_MODELS = [("HMM-NJ", False, "HMM-NJ"), ("Replay", False, "Replay buffer"), ("Gaussian GARCH", False, "Gaussian GARCH"), ("Student-t GARCH", False, "Student-$t$ GARCH"),
                 ("HMM-NJ", True, "HMM-NJ"), ("Replay", True, "Replay model"), ("Gaussian GARCH", True, "Gaussian GARCH"), ("Student-t GARCH", True, "Student-$t$ GARCH")]


def roster_misses():
    """Miss and interval score of every portfolio and generator, averaged over the six later periods."""
    d = later(read("rosters-scores-*.csv"))
    truth = d[d.model == "Observed"].set_index(["window", "roster"]).q05
    d = d[d.model != "Observed"]
    o = pd.Series([truth[k] for k in zip(d.window, d.roster)], index=d.index)
    d = d.assign(gap=(d.q05 - o).abs(), score=d.upper - d.lower + 10 * (d.lower - o).clip(lower=0) + 10 * (o - d.upper).clip(lower=0))
    m = d.groupby(["model", "reversal", "roster"])[["gap", "score"]].mean()
    assert d.groupby(["model", "reversal", "roster"]).window.nunique().eq(6).all()
    return m


def rosters():
    m = roster_misses()
    lines, previous = [], None
    reference = m.gap["Replay", True]
    for model, reversal, label in ROSTER_MODELS:
        if reversal != previous:
            lines += [*([r"\midrule"] if lines else []), rf"\multicolumn{{8}}{{l}}{{\emph{{{'With' if reversal else 'Without'} the reversal term}}}} \\"]
            previous = reversal
        g = m.loc[(model, reversal)]
        stocks = g.loc[1:20]
        change = (reference.loc[1:20] - stocks.gap)
        wins = "---" if (model, reversal) == ("Replay", True) else f"{(change < 0).sum()}"
        lines.append(row(label, f"{g.gap[0]:.2f}", f"{stocks.gap.median():.2f}", f"{stocks.gap.min():.2f}--{stocks.gap.max():.2f}", wins,
                         f"{g.gap[-1]:.2f}", f"{stocks.score.median():.2f}", f"{g.score[-1]:.2f}"))
    top = r" & \multicolumn{5}{c}{Miss} & \multicolumn{2}{c}{Score} \\" + "\n" + r"\cmidrule(lr){2-6}\cmidrule(lr){7-8}"
    write("rosters", "lrrrrrrr", ["Generator", "Main 44", "Other 20, median", "Range", "Replay smaller", "All 453", "Other 20, median", "All 453"], lines, top)


def joint_cutoffs():
    d = read("rosters-joint-*.csv")
    d = later(d)
    lines, previous = [], None
    o = d[d.model == "Observed"].set_index(["window", "statistic"])["median"]
    lines.append(row("Observed", *(f"{o[y, 'joint']:.2f}" for y in YEARS), f"{o['2026', 'own']:.2f}", f"{o['2026', 'single']:.2f}", f"{o['2022', 'drawdown']:.1f}", f"{o['2026', 'drawdown']:.1f}"))
    for model, reversal, label in ROSTER_MODELS:
        if reversal != previous:
            lines += [r"\midrule", rf"\multicolumn{{11}}{{l}}{{\emph{{{'With' if reversal else 'Without'} the reversal term}}}} \\"]
            previous = reversal
        g = d[(d.model == model) & (d.reversal == reversal)].set_index(["window", "statistic"])["median"]
        lines.append(row(label, *(f"{g[y, 'joint']:.2f}" for y in YEARS), f"{g['2026', 'own']:.2f}", f"{g['2026', 'single']:.2f}", f"{g['2022', 'drawdown']:.1f}", f"{g['2026', 'drawdown']:.1f}"))
    top = r" & \multicolumn{6}{c}{Joint losses, training cutoffs (\%)} & Own cutoffs & One stock & \multicolumn{2}{c}{Drawdown (\%)} \\" + "\n" + r"\cmidrule(lr){2-7}\cmidrule(lr){8-8}\cmidrule(lr){9-9}\cmidrule(lr){10-11}"
    write("joint-cutoffs", "lrrrrrrrrrr", ["Generator", *YEARS, "2026", "2026", "2022", "2026"], lines, top)


SPY = [("Replay model", "Replay model of the main comparison"), ("One slot, same probability", "One-day buffer, same $p$"), None,
       ("Matched emission variance", "Emission variance matched"), ("20 states", "20 states"), ("50 states", "50 states"),
       ("Transition pseudocount 1.0 per row", "One pseudocount per row"), ("Transition pseudocount 5.0 per row", "Five pseudocounts per row"),
       ("Transition pseudocount 20.0 per row", "Twenty pseudocounts per row"), None,
       *((f"Recall width {w}, same settings", f"Recall steps up to {w}, same $n$ and $p$") for w in (3, 5, 8, 12)), None,
       *((f"Recall width {w}", f"Recall steps up to {w}, new $n$ and $p$") for w in (3, 5, 8, 12))]


def spy_sensitivity():
    d = pd.read_csv(NEW / "spy-sensitivity.csv", dtype=TEXT)
    d = d[d.window == "Training"].set_index("variant")
    first = d.iloc[0]
    lines = [row("Observed", "---", "---", "---", "---", f"{first.observed_kurt:.2f}", "---", "0.9", f"{first.observed_q05:.2f}"), r"\midrule"]
    for entry in SPY:
        if entry is None:
            lines.append(r"\midrule")
            continue
        r = d.loc[entry[0]]
        lines.append(row(entry[1], f"{r.n:.0f}", f"{r.p:.2f}", f"{r.ks:.3f}", f"{r.magnitude:.3f}", f"{r.kurt_mean:.2f}", f"{r['kurt']:.2f}", f"{r.equal:.1f}", f"{r.q05:.2f}"))
    write("spy-sensitivity", "lrrrrrrrr", ["Version", "$n$", "$p$", "KS", r"ACF error, $|g_t|$", "Mean ex. kurt.", "Median ex. kurt.", r"Equal (\%)", "5th pct."], lines)


def observed_resampling():
    d = pd.read_csv(NEW / "observed-resampling.csv")
    lines = []
    for comparator, g in d.groupby("comparator", sort=False):
        g = g.set_index("block")
        name = comparator.replace("Student-t", "Student-$t$").replace(" with reversal", ", reversal term").replace(" with a constant mean", ", constant mean")
        lines.append(row(name, f"{g.difference.iloc[0]:.2f}", *(f"${g.low[b]:.2f}$ to ${g.high[b]:.2f}$" for b in (10, 20, 40))))
    top = r" & & \multicolumn{3}{c}{95\% range by block length} \\" + "\n" + r"\cmidrule(lr){3-5}"
    write("observed-resampling", "lrrrr", ["Replay model minus", "Difference", "10 dates", "20 dates", "40 dates"], lines, top)


def simple_estimates():
    d = pd.read_csv(NEW / "simple-estimates.csv", dtype=TEXT).set_index("window").loc[YEARS]
    s = pd.read_csv(NEW / "observed-shuffles.csv", dtype=TEXT).set_index("window").loc[YEARS]
    miss = lambda x: f"{(x - d.observed).abs().mean():.2f}"
    five = d.index != "2026"
    # The replay miss averages the misses of the 100 searches, so it differs slightly from the miss of the average medians.
    seeds = pd.read_csv(HERE / "results/replay-seed-statistics.csv", dtype=TEXT)
    seeds = seeds[(seeds.model == "Replay") & seeds.reversal & seeds.period.isin(YEARS)]
    gap = (seeds.q05 - seeds.period.map(d.observed)).abs()
    cells = lambda x: ["---" if pd.isna(v) else f"{v:.2f}" for v in x]
    lines = [row("Observed", *cells(d.observed), "---", "---"), r"\midrule",
             row("Replay model", *cells(d.replay), f"{gap.mean():.2f}", f"{gap[seeds.period != '2026'].mean():.2f}"),
             row("Median training year", *cells(d.annual), miss(d.annual), f"{(d.annual - d.observed).abs()[five].mean():.2f}"),
             row("Blocks of training days", *cells(d.blocks), "---", f"{(d.blocks - d.observed).abs()[five].mean():.2f}"), r"\midrule",
             row("Observed days shuffled, median", *cells(s["median"]), "---", "---"),
             row("Observed days shuffled, 10th percentile", *cells(s.lower), "---", "---"),
             row("Observed days shuffled, 90th percentile", *cells(s.upper), "---", "---")]
    write("simple-estimates", "lrrrrrrrr", ["Estimate", *YEARS, "Miss", "Miss, 2021--2025"], lines)


def index_lists():
    """Observed losses and misses when the stocks come from index lists published before each test year."""
    d = pd.read_csv(LISTS / "scores.csv", dtype={"test_year": str})
    q = d[d.model == "Observed"].pivot(index=["list", "portfolio"], columns="test_year", values="q05")
    lines = []
    for name, label in [("paper", "November 2026"), ("yearly", "Before each year"), ("november", "November 2021")]:
        x = q.loc[name]
        x = x.assign(six=x[YEARS].mean(axis=1, skipna=False), five=x[YEARS[1:]].mean(axis=1))
        for kind, values in [("main", x.loc[0]), ("median of 20 others", x.loc[1:20].median(skipna=False))]:
            lines.append(row(f"{label}, {kind}", *["---" if pd.isna(v) else f"{v:.2f}" for v in values]))
        if name != "november":
            lines.append(r"\midrule")
    write("index-lists-observed", "lrrrrrrrr", ["Index list and portfolio", *YEARS, "Mean", "Mean, 2022--2026"], lines)

    m = pd.read_csv(LISTS / "summary.csv").set_index(["list", "years", "reversal", "model"])
    lines, previous = [], None
    for model, reversal, label in [("Original JumpHMM", False, "Original JumpHMM"), *ROSTER_MODELS[:4], ("Original JumpHMM", True, "Original JumpHMM"), *ROSTER_MODELS[4:]]:
        if reversal != previous:
            lines += [*([r"\midrule"] if lines else []), rf"\multicolumn{{11}}{{l}}{{\emph{{{'With' if reversal else 'Without'} the reversal term}}}} \\"]
            previous = reversal
        paper, yearly, november = (m.loc[(name, years, reversal, model)] for name, years in [("paper", "2021-2026"), ("yearly", "2021-2026"), ("november", "2022-2026")])
        wins = lambda x: "---" if (model, reversal) == ("Replay", True) else x.replay_smaller_others
        lines.append(row(label, f"{paper.miss:.2f}", f"{paper.other_median:.2f}", f"{yearly.miss:.2f}", f"{yearly.other_median:.2f}", f"{yearly.other_low:.2f}--{yearly.other_high:.2f}",
                         wins(yearly), f"{yearly.score:.2f}", f"{november.miss:.2f}", f"{november.other_median:.2f}", wins(november)))
    top = (r" & \multicolumn{2}{c}{November 2026 list} & \multicolumn{5}{c}{Lists from before each year} & \multicolumn{3}{c}{November 2021 list, 2022--2026} \\"
           + "\n" + r"\cmidrule(lr){2-3}\cmidrule(lr){4-8}\cmidrule(lr){9-11}")
    write("index-lists", "lrrrrrrrrrr", ["Generator", "Main", "Others", "Main", "Others", "Range", "Replay smaller", "Score", "Main", "Others", "Replay smaller"], lines, top)


def spy_blocks():
    """SPY paths of each model and blocks of consecutive training days, scored in every period."""
    d = pd.read_csv(REVIEW / "spy-blocks.csv", dtype=TEXT)
    names = {"HMM-NJ": "HMM-NJ", "Buffer": "Replay buffer", "Replay": "Replay model", "GARCH": "Gaussian GARCH", "t-GARCH": "Student-$t$ GARCH"}
    periods = {"Training": "2016--2024 training (2,263 days)", "2025": "2025 (249 days)", "2026": "2026 through November 24 (225 days)"}
    lines = []
    for w, period in periods.items():
        lines += [*([r"\midrule"] if lines else []), rf"\multicolumn{{12}}{{l}}{{\emph{{{period}}}}} \\"]
        for r in d[d.window == w].itertuples():
            observed = r.model == "Observed"
            label = "Observed" if observed else f"Blocks of {r.block} days" if r.model == "Blocks" else names[r.model]
            errors = ["---"] * 2 if observed else [f"{r.acf:.3f}", f"{r.signed_acf:.3f}"]
            lines.append(row(label, *errors, f"{r.kurt:.1f}", f"{r.kurt_median:.1f}", "---" if observed else f"{r.ks:.3f}", f"{r.calm:.1f}", f"{r.equal_months:.1f}",
                             f"{r.repeat:.1f}", f"{r.q05:.2f}", f"{round(r.skewness, 2) + 0:.2f}", f"{round(r.after_loss, 3) + 0:.3f}")) # adding zero removes the sign of -0.00
    top = r" & \multicolumn{2}{c}{ACF error} & \multicolumn{2}{c}{Ex. kurt.} & & & & & & & \\" + "\n" + r"\cmidrule(lr){2-3}\cmidrule(lr){4-5}"
    write("spy-blocks", "lrrrrrrrrrrr", ["Generator", "$|g_t|$", "$g_t$", "Mean", "Median", "KS", r"Calm (\%)", r"Equal (\%)", r"Repeat (\%)", "5th pct.", "Skew.", "After loss"], lines, top)


def buffer_reversal():
    """Large SPY moves at each buffer length when the replay model includes the reversal term."""
    lines = []
    for r in pd.read_csv(REVIEW / "buffer-length-reversal.csv").itertuples():
        observed = r.buffer == 0
        errors = ["---"] * 2 if observed else [f"{r.signed_acf:.3f}", f"{r.acf:.3f}"]
        label = "SPY" if observed else f"Replay model, {r.buffer} day{'' if r.buffer == 1 else 's'}"
        lines.append(row(label, f"{r.large:.2f}", f"{r.repeat:.1f}", f"{r.calm:.1f}", f"{r.equal_months:.1f}", f"{r.volatility:.1f}", f"{r.kurt:.2f}", *errors))
        if observed:
            lines.append(r"\midrule")
    write("buffer-reversal", "lrrrrrrrr", ["Series", r"Large (\%)", r"Repeat (\%)", r"Calm (\%)", r"Equal (\%)", r"Vol. (\%)", "Ex. kurt.", "Signed", "Absolute"], lines)


WRITERS = {"spy-blocks": spy_blocks, "buffer-reversal": buffer_reversal, "index-lists": index_lists, "reversal-settings": reversal_settings, "observed-resampling": observed_resampling, "simple-estimates": simple_estimates, "garch-starts": garch_starts, "spy-garch": spy_garch, "reversal-parts": reversal_parts, "refit-2026": refit_2026, "portfolio-changes": portfolio_changes,
           "rosters": rosters, "joint-cutoffs": joint_cutoffs, "spy-sensitivity": spy_sensitivity}

if __name__ == "__main__":
    for name in sys.argv[1:] or WRITERS:
        WRITERS[name]()
        print("wrote", name)
