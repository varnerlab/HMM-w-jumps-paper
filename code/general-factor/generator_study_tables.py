"""Write the manuscript table that compares the daily generators inside the general factor model.
Run after generator_study.jl and continuous_study.jl. The medians and misses match generator_study_summary.py."""
from pathlib import Path
import numpy as np
import pandas as pd
from generator_study_summary import portfolio, YEARS

TABLE = Path(__file__).resolve().parents[2] / "arxiv-paper" / "sections" / "general-factor"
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


def generator_cells(frame, observed, model, reversal, equal_months=False):
    d = frame[(frame.model == model) & (frame.reversal == reversal)]
    # A fresh generator for each row, so a row has the same range in every table it appears in.
    rng = np.random.default_rng(11)
    draws = {y: d[d.period == y].q05.to_numpy() for y in YEARS}
    assert all(len(x) == 1000 for x in draws.values())
    medians = [np.median(draws[y]) for y in YEARS]
    miss = np.mean([abs(m - observed[y]) for m, y in zip(medians, YEARS)])
    # Resample the markets of each year to see how much the average miss depends on the particular 1,000 markets.
    repeats = [np.mean([abs(np.median(rng.choice(x, len(x))) - observed[y]) for y, x in draws.items()]) for _ in range(400)]
    low, high = np.quantile(repeats, [.025, .975])
    inside = sum(np.quantile(x, .1) <= observed[y] <= np.quantile(x, .9) for y, x in draws.items())
    training = d[d.period == "Training"]
    return [*(f"{m:.2f}" for m in medians), f"{miss:.2f}", f"{low:.2f}--{high:.2f}", f"{inside}",
            f"{training.q05.median():.2f}", f"{training.magnitude.median():.3f}", f"{training.excess_kurtosis.mean():.1f}",
            *([f"{100 * training.equal_months.mean():.1f}"] if equal_months else [])]


def write(name, generators, frame, equal_months=False):
    observed = frame[frame.model == "Observed"].groupby("period").q05.first()
    training = frame[(frame.model == "Observed") & (frame.period == "Training")].iloc[0]
    main = name == "generator-portfolio"
    first = 3 if main else 2  # the column of the first later period
    headers = ["Generator", *(["Jumps"] if main else []), *YEARS, "Miss", "95\\% range", "Inside", "5th pct.", r"ACF error, $|g_t|$", "Ex. kurt."]
    extra = [f"{100 * training.equal_months:.1f}"] if equal_months else []
    if equal_months:
        headers.append(r"Equal (\%)")
    training_columns = len(headers) - first - 8
    lines = [r"\begin{tabular}{l" + "r" * (len(headers) - 1) + r"}\toprule",
             " &" * (first - 1) + rf" \multicolumn{{9}}{{c}}{{Later periods}} & \multicolumn{{{training_columns}}}{{c}}{{Training, 2016--2024}} \\",
             rf"\cmidrule(lr){{{first}-{first + 8}}}\cmidrule(lr){{{first + 9}-{len(headers)}}}", row(*headers), r"\midrule",
             row("Observed", *(["---"] if main else []), *(f"{observed[y]:.2f}" for y in YEARS), "---", "---", "---", f"{training.q05:.2f}", "---",
                 f"{training.excess_kurtosis:.1f}", *extra)]
    previous = None
    for model, reversal, label in generators:
        if reversal != previous and main:
            lines += [r"\midrule", rf"\multicolumn{{{len(headers)}}}{{l}}{{\emph{{{'With' if reversal else 'Without'} the reversal term}}}} \\"]
            previous = reversal
        lines.append(row(label, *([JUMPS.get(model, "---")] if main else []), *generator_cells(frame, observed, model, reversal, equal_months)))
    lines.append(r"\bottomrule\end{tabular}")
    (TABLE / f"{name}-rows.tex").write_text("\n".join(lines) + "\n")


SINGLE_MODELS = [("Ordinary", "HMM-NJ"), ("Replay and reversal", "Replay model"), ("GARCH", "Gaussian GARCH"), ("t-GARCH", "Student-$t$ GARCH")]
SPECIFICATIONS = [("Single index", "Single index, resampled"), ("Market", "Market only"), ("Sector raw", "Sectors, direct"),
                  ("Sectors", "Sectors, mixed"), ("Economic", "Economic only, mixed"), ("Unmixed", "Economic and sectors, direct"),
                  ("General", "General")]
# The original JumpHMM appears as published, with jump episodes and without the reversal term. HMM-NJ is the same fit with the
# episodes switched off. The other generators include the reversal term.
PANEL_GENERATORS = [("Original", False, "Original JumpHMM"), ("No jumps", False, "HMM-NJ"), ("Replay", True, "Replay model"), ("Replay and jumps", True, "Replay model with jumps"),
                    ("Imperfect recall", True, "Imperfect recall"), ("GARCH", True, "Gaussian GARCH"), ("t-GARCH", True, "Student-$t$ GARCH")]
DATA = Path(__file__).resolve().parent / "results"


def tabular(name, headers, lines, spec=None):
    spec = spec or "l" + "r" * (len(headers) - 1)
    body = [rf"\begin{{tabular}}{{{spec}}}\toprule", row(*headers), r"\midrule", *lines, r"\bottomrule\end{tabular}"]
    (TABLE / f"{name}-rows.tex").write_text("\n".join(body) + "\n")


def write_single():
    """Clustering error, excess kurtosis and 21-day fifth percentile of 100 paths per stock, model and period.

    SPY is left out because the ten-generator table compares its generators with a separate set of GARCH draws.
    """
    paths = pd.read_csv(DATA / "replay-single-paths.csv", dtype={"window": str})
    lines = []
    for ticker in ["NVDA", "JNJ", "JPM"]:
        for window, label in [("Training", "2016--2024"), ("2025", "2025"), ("2026", "2026")]:
            d = paths[(paths.ticker == ticker) & (paths.window == window)]
            observed = d[d.model == "Observed"].iloc[0]
            cells = [f"{ticker}, {label}", f"{observed['kurt']:.1f}", f"{observed.q05:.2f}"]
            for model, _ in SINGLE_MODELS:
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
    paths = pd.read_csv(DATA / "replay-single-paths.csv", dtype={"window": str})
    lines = []
    for window, label in [("Training", "2016--2024"), ("2025", "2025"), ("2026", "2026 through November 24")]:
        if lines:
            lines.append(r"\midrule")
        lines.append(rf"\multicolumn{{8}}{{l}}{{\emph{{{label}}}}} \\")
        for model, name in SPY_MODELS:
            d = paths[(paths.ticker == "SPY") & (paths.window == window) & (paths.model == model)]
            assert len(d) == (1 if model == "Observed" else 100)
            error = "---" if model == "Observed" else f"{d.acf.median():.3f}"
            lines.append(row(name, f"{d.signed1.median():.3f}", f"{d.magnitude1.median():.3f}", f"{d.magnitude5.median():.3f}", error,
                             f"{d['kurt'].mean():.2f}", f"{d.q05.median():.2f}", f"{100 * d.equal_months.mean():.1f}"))
    headers = ["Generator", "Lag 1, $g_t$", "Lag 1, $|g_t|$", "Lag 5, $|g_t|$", r"ACF error, $|g_t|$", "Ex. kurt.", "5th pct.", r"Equal (\%)"]
    tabular("replay-spy", headers, lines)


def write_panel():
    """Stock-pair errors, joint losses and half-year correlations for each generator in the general model."""
    panel = pd.read_csv(DATA / "generator-study-panel.csv", dtype={"window": str})
    blocks = pd.read_csv(DATA / "correlation-blocks.csv")
    observed = blocks[blocks.model == "Observed"].iloc[0]
    joint = panel[panel.model == "Observed"].set_index("window").panel_joint
    lines = [row("Observed", "---", "---", "---", f"{joint['Training']:.2f}", f"{joint['2026']:.2f}", f"{observed.spread:.3f}", "---",
                 f"{observed.lowest:.3f}", f"{observed.highest:.3f}", f"{observed.with_volatility:.2f}")]
    for model, reversal, label in PANEL_GENERATORS:
        p = panel[(panel.model == model) & (panel.reversal == reversal)]
        b = blocks[(blocks.model == model) & (blocks.reversal == reversal)]
        assert len(b) == 40 and all(len(p[p.window == w]) == 40 for w in ("Training", "2025", "2026"))
        error = p.groupby("window").pair_error.median()
        share = p.groupby("window").panel_joint.median()
        lines.append(row(label, f"{error['Training']:.3f}", f"{error['2025']:.3f}", f"{error['2026']:.3f}", f"{share['Training']:.2f}",
                         f"{share['2026']:.2f}", f"{b.spread.median():.3f}", f"{b.spread.quantile(.1):.3f}--{b.spread.quantile(.9):.3f}",
                         f"{b.lowest.median():.3f}", f"{b.highest.median():.3f}", f"{b.with_volatility.median():.2f}"))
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
    lines = []
    for model, label in SPECIFICATIONS:
        cells = [label]
        for generator in ("original", "replay"):
            markets = pd.read_csv(DATA / f"specs-{generator}-{files[model]}-markets.csv", dtype={"window": str})
            averages = pd.read_csv(DATA / f"specs-{generator}-{files[model]}-averages.csv", dtype={"window": str})
            m = markets[markets.model == model]
            a = averages[averages.model == model].set_index("window").average_error
            assert len(m) == 120
            cells += [f"{m[m.window == w].pair_error.median():.3f}" for w in ("Training", "2025", "2026")] + [f"{a['Training']:.3f}"]
        lines.append(row(*cells))
    headers = ["Specification", *["Training", "2025", "2026", "Average"] * 2]
    tabular("specs-generators", headers, lines)
    top = r" & \multicolumn{4}{c}{Original JumpHMM} & \multicolumn{4}{c}{Replay model} \\" + "\n" + r"\cmidrule(lr){2-5}\cmidrule(lr){6-9}"
    text = (TABLE / "specs-generators-rows.tex").read_text().replace(r"\toprule" + "\n", r"\toprule" + "\n" + top + "\n", 1)
    (TABLE / "specs-generators-rows.tex").write_text(text)


if __name__ == "__main__":
    results = portfolio()
    write("generator-portfolio", GENERATORS, results)
    write("recall-portfolio", SUPPLEMENT, results, equal_months=True)
    write_single()
    write_spy_replay()
    write_panel()
    write_specifications()
