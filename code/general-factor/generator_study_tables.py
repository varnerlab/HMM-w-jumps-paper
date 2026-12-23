"""Write the manuscript table that compares the daily generators inside the general factor model.
Collect panel and single-asset checkpoints with replay_results.py WORK before writing the nonportfolio tables."""
import argparse
from pathlib import Path
import pandas as pd
from generator_study_summary import portfolio, portfolio_rows, panel_rows, half_year_rows, REPLAY, YEARS
from replay_results import means, SINGLE, WINDOWS

TABLE = Path(__file__).resolve().parents[2] / "arxiv-paper" / "sections" / "general-factor"
DATA = Path(__file__).resolve().parent / "results"
# Each entry is the model name in the results files, whether it has the reversal term, and its label in the table.
GENERATORS = [("Original", False, "Original JumpHMM"), ("No jumps", False, "HMM-NJ"), ("Replay", False, "Replay buffer"),
              ("GARCH", False, "Gaussian GARCH"), ("t-GARCH", False, "Student-$t$ GARCH"), ("Three-state HMM", False, "Three-state HMM"),
              ("Original", True, "Original JumpHMM"), ("No jumps", True, "HMM-NJ"), ("Replay", True, "Replay model"),
              ("Replay and jumps", True, "Replay model with jumps"), ("GARCH", True, "Gaussian GARCH"),
              ("t-GARCH", True, "Student-$t$ GARCH"), ("Three-state HMM", True, "Three-state HMM")]
# Whether each 100-state model had jump episodes. The other generators have no such mechanism.
JUMPS = {"Original": "on", "No jumps": "off", "Replay": "off", "Replay and jumps": "on"}
SUPPLEMENT = [("Replay", True, "Perfect recall"), ("Imperfect recall", True, "Imperfect recall")]


def row(*cells):
    return " & ".join(str(c) for c in cells) + r" \\"


def generator_cells(rows, model, reversal, equal_months=False):
    d = rows.loc[(model, reversal)]
    inside = f"{d.inside:.1f}" if (model, reversal) in REPLAY else f"{d.inside:.0f}"
    return [*(f"{d[y]:.2f}" for y in YEARS), f"{d.miss:.2f}", f"{d.low:.2f}--{d.high:.2f}", inside,
            f"{d.training:.2f}", f"{d.magnitude:.3f}", f"{d['kurtosis']:.1f}",
            *([f"{d.equal:.1f}"] if equal_months else [])]


def later_scores(frame):
    """Mean interval score and mean clustering error over the six later periods, computed within each search first.

    The score of a central 80% range is its width plus ten times the distance of the observed value outside the range
    (Gneiting and Raftery 2007, equation 43).
    """
    seeds = pd.read_csv(DATA / "replay-seed-statistics.csv", dtype={"fit": str, "window": str})
    observed = frame[frame.model == "Observed"].set_index("period").q05
    results = {}
    for key, d in frame[frame.model != "Observed"].groupby(["model", "reversal"], sort=False):
        if key in REPLAY:
            s = seeds[(seeds.model == key[0]) & (seeds.reversal == key[1]) & seeds.period.isin(YEARS)]
            assert len(s) == 600
        else:
            markets = d[d.period.isin(YEARS)].groupby("period")
            s = pd.DataFrame(dict(lower=markets.q05.quantile(.1), upper=markets.q05.quantile(.9), magnitude=markets.magnitude.median()))
            s = s.reset_index()
        o = s.period.map(observed)
        score = s.upper - s.lower + 10 * (s.lower - o).clip(lower=0) + 10 * (o - s.upper).clip(lower=0)
        results[key] = dict(score=score.mean(), later_magnitude=s.magnitude.mean())
    return pd.DataFrame(results).T


def write_portfolio(frame, rows):
    """Write the losses of the later periods and the clustering, kurtosis and training loss as two panels."""
    observed = frame[frame.model == "Observed"].groupby("period").q05.first()
    training = frame[(frame.model == "Observed") & (frame.period == "Training")].iloc[0]
    scores = later_scores(frame)
    losses = [row("Observed", "---", *(f"{observed[y]:.2f}" for y in YEARS), *["---"] * 4)]
    other = [row("Observed", f"{training.q05:.2f}", "---", "---", f"{training.excess_kurtosis:.1f}")]
    previous = None
    for model, reversal, label in GENERATORS:
        # Each panel lists the generators without the reversal term first.
        if reversal != previous:
            title = f"{'With' if reversal else 'Without'} the reversal term"
            losses += [r"\midrule", rf"\multicolumn{{12}}{{l}}{{\emph{{{title}}}}} \\"]
            other += [r"\midrule", rf"\multicolumn{{5}}{{l}}{{\emph{{{title}}}}} \\"]
            previous = reversal
        d, extra = rows.loc[(model, reversal)], scores.loc[(model, reversal)]
        inside = f"{d.inside:.1f}" if (model, reversal) in REPLAY else f"{d.inside:.0f}"
        losses.append(row(label, JUMPS.get(model, "---"), *(f"{d[y]:.2f}" for y in YEARS), f"{d.miss:.2f}", f"{d.low:.2f}--{d.high:.2f}",
                          inside, f"{extra.score:.2f}"))
        other.append(row(label, f"{d.training:.2f}", f"{d.magnitude:.3f}", f"{extra.later_magnitude:.3f}", f"{d['kurtosis']:.1f}"))
    tabular("generator-portfolio", ["Generator", "Jumps", *YEARS, "Miss", r"95\% range", "Inside", "Score"], losses)
    tabular("generator-training", ["Generator", "5th pct., training", r"ACF error, training", r"ACF error, later", "Ex. kurt., training"], other)


def write_recall(frame, rows):
    """Write the portfolio losses with perfect and imperfect recall."""
    observed = frame[frame.model == "Observed"].groupby("period").q05.first()
    training = frame[(frame.model == "Observed") & (frame.period == "Training")].iloc[0]
    headers = ["Generator", *YEARS, "Miss", "95\\% range", "Inside", "5th pct.", r"ACF error, $|g_t|$", "Ex. kurt.", r"Equal (\%)"]
    lines = [row("Observed", *(f"{observed[y]:.2f}" for y in YEARS), "---", "---", "---", f"{training.q05:.2f}", "---",
                 f"{training.excess_kurtosis:.1f}", f"{100 * training.equal_months:.1f}")]
    for model, reversal, label in SUPPLEMENT:
        lines.append(row(label, *generator_cells(rows, model, reversal, equal_months=True)))
    tabular("recall-portfolio", headers, lines)
    top = r" & \multicolumn{9}{c}{Later periods} & \multicolumn{4}{c}{Training, 2016--2024} \\" + "\n" + r"\cmidrule(lr){2-10}\cmidrule(lr){11-14}"
    text = (TABLE / "recall-portfolio-rows.tex").read_text().replace(r"\toprule" + "\n", r"\toprule" + "\n" + top + "\n", 1)
    (TABLE / "recall-portfolio-rows.tex").write_text(text)


SINGLE_MODELS = [("Ordinary", "HMM-NJ"), ("Replay and reversal", "Replay model"), ("GARCH", "Gaussian GARCH"), ("t-GARCH", "Student-$t$ GARCH")]
SPECIFICATIONS = [("Single index", "Single index, resampled"), ("Market", "Market only"), ("Sector raw", "Sectors, direct"),
                  ("Sectors", "Sectors, mixed"), ("Economic", "Economic only, mixed"), ("Unmixed", "Economic and sectors, direct"),
                  ("General", "General")]
# The original JumpHMM appears as published, with jump episodes and without the reversal term. HMM-NJ is the same fit with the
# episodes switched off. The other generators include the reversal term.
PANEL_GENERATORS = [("Original", False, "Original JumpHMM"), ("No jumps", False, "HMM-NJ"), ("Replay", True, "Replay model"), ("Replay and jumps", True, "Replay model with jumps"),
                    ("Imperfect recall", True, "Imperfect recall"), ("GARCH", True, "Gaussian GARCH"), ("t-GARCH", True, "Student-$t$ GARCH")]


def tabular(name, headers, lines, spec=None):
    spec = spec or "l" + "r" * (len(headers) - 1)
    body = [rf"\begin{{tabular}}{{{spec}}}\toprule", row(*headers), r"\midrule", *lines, r"\bottomrule\end{tabular}"]
    (TABLE / f"{name}-rows.tex").write_text("\n".join(body) + "\n")


def write_single():
    """Clustering error, excess kurtosis and 21-day fifth percentile of 100 paths per stock, model and period.

    SPY is left out because the ten-generator table compares its generators with a separate set of GARCH draws.
    """
    replay = means(DATA, "single")
    paths = pd.read_csv(DATA / "replay-single-paths.csv", dtype={"window": str})
    lines = []
    for ticker in ["NVDA", "JNJ", "JPM"]:
        for window, label in [("Training", "2016--2024"), ("2025", "2025"), ("2026", "2026")]:
            d = paths[(paths.ticker == ticker) & (paths.window == window)]
            observed = d[d.model == "Observed"].iloc[0]
            cells = [f"{ticker}, {label}", f"{observed['kurt']:.1f}", f"{observed.q05:.2f}"]
            for model, _ in SINGLE_MODELS:
                if model in SINGLE:
                    values = replay.loc[ticker, window, model]
                    cells += [f"{values.acf:.3f}", f"{values['kurt']:.1f}", f"{values.q05:.2f}"]
                    continue
                m = d[d.model == model]
                assert len(m) == 100
                cells += [f"{m.acf.median():.3f}", f"{m['kurt'].mean():.1f}", f"{m.q05.median():.2f}"]
            lines.append(row(*cells))
        if ticker != "JPM":
            lines.append(r"\midrule")
    top = r" & \multicolumn{2}{c}{Observed}" + "".join(rf" & \multicolumn{{3}}{{c}}{{{label}}}" for _, label in SINGLE_MODELS) + r" \\"
    rules = r"\cmidrule(lr){2-3}" + "".join(rf"\cmidrule(lr){{{4 + 3 * k}-{6 + 3 * k}}}" for k in range(len(SINGLE_MODELS)))
    headers = ["Asset and period", "Ex. kurt.", "5th pct.", *["ACF error", "Ex. kurt.", "5th pct."] * len(SINGLE_MODELS)]
    tabular("replay-single", headers, lines)
    text = (TABLE / "replay-single-rows.tex").read_text().replace(r"\toprule" + "\n", r"\toprule" + "\n" + top + "\n" + rules + "\n", 1)
    (TABLE / "replay-single-rows.tex").write_text(text)


SPY_MODELS = [("Observed", "Observed"), ("Ordinary", "HMM-NJ"), ("Replay", "Replay buffer"), ("Replay and reversal", "Replay model"),
              ("Replay, reversal and jumps", "Replay model with jumps"), ("Imperfect recall and reversal", "Imperfect recall")]


def write_spy_replay():
    """Signed and absolute autocorrelations, tail weight, 21-day losses and equal-sized months of SPY paths."""
    replay = means(DATA, "single")
    paths = pd.read_csv(DATA / "replay-single-paths.csv", dtype={"window": str})
    lines = []
    for window, label in [("Training", "2016--2024"), ("2025", "2025"), ("2026", "2026 through November 24")]:
        if lines:
            lines.append(r"\midrule")
        lines.append(rf"\multicolumn{{8}}{{l}}{{\emph{{{label}}}}} \\")
        for model, name in SPY_MODELS:
            if model in SINGLE:
                values = replay.loc["SPY", window, model]
                lines.append(row(name, f"{values.signed1:.3f}", f"{values.magnitude1:.3f}", f"{values.magnitude5:.3f}",
                                 f"{values.acf:.3f}", f"{values['kurt']:.2f}", f"{values.q05:.2f}", f"{values.equal_months:.1f}"))
                continue
            d = paths[(paths.ticker == "SPY") & (paths.window == window) & (paths.model == model)]
            assert len(d) == (1 if model == "Observed" else 100)
            error = "---" if model == "Observed" else f"{d.acf.median():.3f}"
            lines.append(row(name, f"{d.signed1.median():.3f}", f"{d.magnitude1.median():.3f}", f"{d.magnitude5.median():.3f}", error,
                             f"{d['kurt'].mean():.2f}", f"{d.q05.median():.2f}", f"{100 * d.equal_months.mean():.1f}"))
    headers = ["Generator", "Lag 1, $g_t$", "Lag 1, $|g_t|$", "Lag 5, $|g_t|$", r"ACF error, $|g_t|$", "Ex. kurt.", "5th pct.", r"Equal (\%)"]
    tabular("replay-spy", headers, lines)


def write_panel():
    """Stock-pair errors, joint losses and half-year correlations for each generator in the general model."""
    panel = panel_rows(DATA)
    blocks = half_year_rows(DATA)
    observed = blocks.loc["Observed", False]
    joint = panel.xs(("Observed", False), level=("model", "reversal")).panel_joint
    lines = [row("Observed", "---", "---", "---", f"{joint['Training']:.2f}", f"{joint['2026']:.2f}", f"{observed.spread:.3f}", "---",
                 f"{observed.lowest:.3f}", f"{observed.highest:.3f}", f"{observed.with_volatility:.2f}")]
    for model, reversal, label in PANEL_GENERATORS:
        p = panel.xs((model, reversal), level=("model", "reversal"))
        b = blocks.loc[model, reversal]
        error, share = p.pair_error, p.panel_joint
        lines.append(row(label, f"{error['Training']:.3f}", f"{error['2025']:.3f}", f"{error['2026']:.3f}", f"{share['Training']:.2f}",
                         f"{share['2026']:.2f}", f"{b.spread:.3f}", f"{b.spread10:.3f}--{b.spread90:.3f}",
                         f"{b.lowest:.3f}", f"{b.highest:.3f}", f"{b.with_volatility:.2f}"))
    headers = ["Generator", "Training", "2025", "2026", "Training", "2026", "Spread", "10th--90th", "Lowest", "Highest", "With vol."]
    tabular("generator-panel", headers, lines)
    top = (r" & \multicolumn{3}{c}{Pair error} & \multicolumn{2}{c}{Joint losses (\%)} & \multicolumn{5}{c}{Half-year mean correlation, training} \\" + "\n"
           + r"\cmidrule(lr){2-4}\cmidrule(lr){5-6}\cmidrule(lr){7-11}")
    text = (TABLE / "generator-panel-rows.tex").read_text().replace(r"\toprule" + "\n", r"\toprule" + "\n" + top + "\n", 1)
    (TABLE / "generator-panel-rows.tex").write_text(text)


def write_specifications():
    """Pair error and error of the average correlation matrix for each specification with the two JumpHMM generators."""
    files = {"Single index": "Market", "Market": "Market", "Sector raw": "Sector-raw", "Sectors": "Sectors", "Economic": "Economic",
             "Unmixed": "Unmixed", "General": "General"}
    replay = means(DATA, "spec")
    lines = []
    for model, label in SPECIFICATIONS:
        markets = pd.read_csv(DATA / f"specs-original-{files[model]}-markets.csv", dtype={"window": str})
        averages = pd.read_csv(DATA / f"specs-original-{files[model]}-averages.csv", dtype={"window": str})
        m = markets[markets.model == model]
        a = averages[averages.model == model].set_index("window").average_error
        assert len(m) == 120
        cells = [label, *(f"{m[m.window == w].pair_error.median():.3f}" for w in WINDOWS), f"{a['Training']:.3f}"]
        cells += [f"{replay.loc[(w, model), 'pair_error']:.3f}" for w in WINDOWS]
        cells.append(f"{replay.loc[('Training', model), 'average_error']:.3f}")
        lines.append(row(*cells))
    headers = ["Specification", *["Training", "2025", "2026", "Average"] * 2]
    tabular("specs-generators", headers, lines)
    top = r" & \multicolumn{4}{c}{Original JumpHMM} & \multicolumn{4}{c}{Replay model} \\" + "\n" + r"\cmidrule(lr){2-5}\cmidrule(lr){6-9}"
    text = (TABLE / "specs-generators-rows.tex").read_text().replace(r"\toprule" + "\n", r"\toprule" + "\n" + top + "\n", 1)
    (TABLE / "specs-generators-rows.tex").write_text(text)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--portfolio-only", action="store_true", help="write only the generator and recall portfolio tables")
    args = parser.parse_args()
    results = portfolio()
    rows, _ = portfolio_rows(results)
    write_portfolio(results, rows)
    write_recall(results, rows)
    if not args.portfolio_only:
        write_single()
        write_spy_replay()
        write_panel()
        write_specifications()
