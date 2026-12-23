"""Write the table that separates the one-day distribution, immediate repetition and buffer length in the 44-stock portfolio.

The scores come from portfolio_memory.jl in experiments/replay-review-2026-12-23, with jump episodes and the reversal term off.
"""
from pathlib import Path
import pandas as pd

HERE = Path(__file__).resolve().parent
SCORES = HERE / "experiments/replay-review-2026-12-23/results"
TABLE = HERE.parents[1] / "arxiv-paper/sections/general-factor/memory-rows.tex"
YEARS = ["2021", "2022", "2023", "2024", "2025", "2026"]
# Each entry is the order of the days, the variant in the results files and the label in the table.
ROWS = [("simulated", "independent, no replay", "Independent days, HMM-NJ shares"), ("simulated", "independent, replay", "Independent days, replay shares"),
        ("simulated", "no replay", "HMM-NJ, no buffer"), None,
        ("simulated", "one slot", "Replay, 1 day"), ("simulated", "fitted", "Replay, fitted lengths"), ("shuffled", "fitted", "Replay, fitted, days shuffled"), None,
        *(("simulated", f"common {n}", f"Replay, {n} days") for n in (5, 10, 21, 42, 63, 126))]


def memory_scores():
    """Read the later periods and add the observed fifth percentile of each period."""
    frames = [pd.read_csv(f, dtype={"fit": str, "window": str}) for f in sorted(SCORES.glob("portfolio-memory-*.csv")) + sorted(SCORES.glob("portfolio-independent-*.csv"))]
    d = pd.concat(frames, ignore_index=True)
    d = d[((d.fit == "fixed") & (d.window == "2026")) | (d.fit == d.window)]
    observed = {}
    for year in YEARS:
        fit = "fixed" if year == "2026" else year
        o = pd.read_csv(HERE / f"results/generator-study-portfolio-{fit}.csv", dtype={"window": str})
        observed[year] = o[(o.model == "Observed") & (o.window == year)].q05.item()
    d["gap"] = (d.q05 - d.window.map(observed)).abs()
    return d, observed


def summarize(d):
    """Average each statistic over the six periods within a search, and then over the searches."""
    keys = ["order", "variant", "base"]
    assert d.groupby(keys).window.nunique().eq(6).all()
    searches = d.groupby(keys)[["gap", "volatility", "large", "repeats", "calm", "magnitude1"]].mean()
    return searches, d.groupby(["order", "variant", "window"]).q05.mean().unstack()


if __name__ == "__main__":
    d, observed = memory_scores()
    searches, medians = summarize(d)
    means = searches.groupby(["order", "variant"]).mean()
    lines = [r"\begin{tabular}{@{}lrrrrrrrrrrrr@{}}\toprule",
             "Days and buffer & " + " & ".join(YEARS) + r" & Miss & Vol.\ (\%) & Large (\%) & Repeat (\%) & Calm (\%) & Lag 1, $|g_t|$ \\", r"\midrule",
             "Observed & " + " & ".join(f"{observed[y]:.2f}" for y in YEARS) + r" & --- & OBSERVED \\", r"\midrule"]
    # Some observed years have only a few large moves, so the observed frequencies pool the days of all six periods.
    o = pd.read_csv(SCORES / "portfolio-observed.csv", dtype={"window": str}).set_index("window").loc[YEARS]
    pooled = [100 * o.large_days.sum() / o.days.sum(), 100 * o.repeated.sum() / o.eligible.sum(), (o.calm * o.blocks).sum() / o.blocks.sum()]
    lines[3] = lines[3].replace("OBSERVED", " & ".join(f"{x:.1f}" for x in [o.volatility.mean(), *pooled]) + f" & {o.magnitude1.mean():.2f}")
    for entry in ROWS:
        if entry is None:
            lines.append(r"\midrule")
            continue
        order, variant, label = entry
        q, m = medians.loc[(order, variant)], means.loc[(order, variant)]
        cells = [*(f"{q[y]:.2f}" for y in YEARS), f"{m.gap:.2f}", f"{m.volatility:.1f}", f"{m.large:.1f}", f"{m.repeats:.1f}", f"{m.calm:.1f}", f"{m.magnitude1:.2f}"]
        lines.append(label + " & " + " & ".join(cells) + r" \\")
    lines.append(r"\bottomrule\end{tabular}")
    TABLE.write_text("\n".join(lines) + "\n")

    # The paired difference between the one-day and fitted buffers uses the same search and market seeds.
    gap = searches.gap["simulated"].unstack("variant")
    change = (gap["one slot"] - gap["fitted"]).dropna()
    print(f"One day minus fitted: {change.mean():.3f} [{change.quantile(.025):.3f}, {change.quantile(.975):.3f}], positive in {(change > 0).sum()} of {len(change)}")
    print(means.round(3).to_string())
