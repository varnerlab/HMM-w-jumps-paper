"""Draw the simulated 21-day portfolio losses of six generators beside the observed loss of each later period.

Usage: python portfolio_ranges_figure.py [OUTPUT]
Reads the saved markets of generator_study.jl and the period statistics of the 100 replay searches.
"""
from pathlib import Path
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
import numpy as np
import pandas as pd
from episode_rules_figure import NAVY, TEAL, style

HERE = Path(__file__).resolve().parent
YEARS = ["2021", "2022", "2023", "2024", "2025", "2026"]
# Each entry is the model name in the results files, whether it has the reversal term, its label and its color.
# Open circles mark the GARCH models with a constant mean, which have no reversal term.
MODELS = [("Original", False, "Original JumpHMM (jumps on, no reversal)", "#8b929c"), ("Replay", True, "Replay model", TEAL),
          ("GARCH", False, "Gaussian GARCH, constant mean", "#c77a1f"), ("t-GARCH", False, "Student-t GARCH, constant mean", "#7b4fa8"),
          ("GARCH", True, "Gaussian GARCH with reversal", "#c77a1f"), ("t-GARCH", True, "Student-t GARCH with reversal", "#7b4fa8")]


def marker(model, reversal, color):
    """Circle style of one generator. GARCH models with a constant mean have open circles and every other generator has filled circles."""
    if model in ("GARCH", "t-GARCH") and not reversal:
        return dict(marker="o", markersize=4.6, markerfacecolor="white", markeredgecolor=color, markeredgewidth=1.2)
    return dict(marker="o", markersize=5, markerfacecolor=color, markeredgecolor="white", markeredgewidth=.6)


def period_ranges(data):
    """Median, 10th and 90th percentiles, and share of markets below the observed value, for each model and period."""
    searches = pd.read_csv(data / "replay-seed-statistics.csv", dtype={"fit": str, "window": str, "period": str})
    rows, observed = [], {}
    for year in YEARS:
        # The partial year 2026 uses the 2016-2024 fit. Each earlier year uses the five years before it.
        fit = "fixed" if year == "2026" else year
        markets = pd.read_csv(data / f"generator-study-portfolio-{fit}.csv", dtype={"fit": str, "window": str})
        markets = markets[(markets.window == year) & (markets.holding_days == 21)]
        observed[year] = markets.loc[markets.model == "Observed", "q05"].item()
        for model, reversal, *_ in MODELS:
            if model == "Replay":
                # Each search has its own median, percentiles and share, and the figure shows their means.
                d = searches[(searches.fit == fit) & (searches.window == year) & (searches.model == model) & searches.reversal]
                assert d.base.nunique() == len(d) == 100
                values = d[["q05", "lower", "upper", "below_observed"]].mean().tolist()
            else:
                q = markets[(markets.model == model) & (markets.reversal == reversal)].q05
                assert len(q) == 1000
                values = [q.median(), q.quantile(.1), q.quantile(.9), (q < observed[year]).mean()]
            rows.append((year, model, reversal, *values))
    return pd.DataFrame(rows, columns=["year", "model", "reversal", "median", "lower", "upper", "below"]), observed


def plot_ranges(data, output):
    table, observed = period_ranges(data)
    fig = plt.figure(figsize=(7.1, 5.1))
    grid = fig.add_gridspec(2, 1, left=.085, right=.985, top=.835, bottom=.060, hspace=.22, height_ratios=[1.9, 1])
    top, bottom = fig.add_subplot(grid[0]), fig.add_subplot(grid[1])
    offsets = np.linspace(-.33, .33, len(MODELS))
    for ax in (top, bottom):
        style(ax)
        ax.grid(axis="x", visible=False)
        ax.set(xlim=(-.5, len(YEARS) - .5), xticks=range(len(YEARS)))

    # The observed value spans the six generators of its period.
    for i, year in enumerate(YEARS):
        top.hlines(observed[year], i - .43, i + .43, color=NAVY, linewidth=1.8, zorder=2)
    for (model, reversal, _, color), shift in zip(MODELS, offsets):
        d = table[(table.model == model) & (table.reversal == reversal)].set_index("year").loc[YEARS]
        x = np.arange(len(YEARS)) + shift
        top.vlines(x, d.lower, d.upper, color=color, linewidth=3.2, alpha=.45)
        top.plot(x, d["median"], linestyle="none", zorder=3, **marker(model, reversal, color))
        bottom.plot(x, 100 * d.below, linestyle="none", zorder=3, **marker(model, reversal, color))
    top.set(ylim=(-17, 0), yticks=[-15, -10, -5, 0], xticklabels=[])
    top.set_yticklabels(["\N{MINUS SIGN}15", "\N{MINUS SIGN}10", "\N{MINUS SIGN}5", "0"])
    top.set_ylabel("21-day fifth percentile (%)", fontsize=7.8)

    # An observed value lies inside the central range when this share falls between 10% and 90%.
    for level in (10, 90):
        bottom.axhline(level, color="black", linewidth=.7, linestyle=(0, (4, 2.5)))
    bottom.set(ylim=(0, 104), yticks=[0, 50, 100], xticklabels=[*YEARS[:-1], "2026, through Nov. 24"])
    bottom.set_ylabel("Markets with a\ndeeper loss (%)", fontsize=7.8)
    fig.align_ylabels([top, bottom])

    handles = [Line2D([], [], color=NAVY, linewidth=1.8, label="Observed")]
    handles += [Line2D([], [], color=color, linewidth=3, label=label, **marker(model, reversal, color)) for model, reversal, label, color in MODELS]
    fig.legend(handles=handles, ncol=3, loc="upper left", bbox_to_anchor=(.078, 1.0), frameon=False, fontsize=7.2, handlelength=1.6,
               columnspacing=1.6, labelcolor="#333333")
    for ax, tag, name in [(top, "A", "Observed and simulated losses"), (bottom, "B", "Share of simulated markets below the observed value")]:
        place = ax.get_position()
        fig.text(place.x0, place.y1 + .012, tag, fontsize=9.5, fontweight="bold", va="baseline")
        fig.text(place.x0 + .024, place.y1 + .012, name, fontsize=7.8, va="baseline", color="#333333")
    fig.savefig(output)
    plt.close(fig)
    return table


if __name__ == "__main__":
    plt.rcParams.update({"font.family": "DejaVu Sans", "pdf.fonttype": 42})
    default = HERE.parents[1] / "arxiv-paper" / "figs" / "general-factor" / "portfolio-ranges.pdf"
    print(plot_ranges(HERE / "results", Path(sys.argv[1]) if len(sys.argv) > 1 else default).round(3).to_string(index=False))
