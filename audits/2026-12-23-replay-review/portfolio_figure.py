"""Draw the review's portfolio comparison from the Table 4 study results.

Run python audits/2026-12-23-replay-review/portfolio_figure.py to write the SVG.
An optional file argument also saves a copy in the format of that file's suffix.
The plot needs Matplotlib in addition to the dependencies of checks.py.
"""
import contextlib
import io
from pathlib import Path
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import MultipleLocator

from checks import REPLAY, YEARS, summarize_portfolios


def portfolio_figure():
    # Use each search's own median, endpoints and rank before averaging.
    with contextlib.redirect_stdout(io.StringIO()):
        summary = summarize_portfolios(None)
    points = summary.groupby(["window", "name"])[["q05", "lower", "upper", "below_observed"]].mean()
    observed = (summary.q05 - summary.gap).groupby(summary.window).mean()

    # Match each row to a model name so the comparison remains legible in grayscale.
    models = [("Original", "Original JumpHMM", "#556572"),
              (REPLAY, "Replay", "#007268"),
              ("GARCH + reversal", "Gaussian GARCH", "#315784"),
              ("t-GARCH + reversal", "Student-t GARCH", "#62498B")]
    navy, rust = "#122E45", "#B53E12"
    plt.rcParams.update({"font.size": 9, "font.family": "DejaVu Sans", "pdf.fonttype": 42,
                         "svg.hashsalt": "portfolio-20261223", "axes.unicode_minus": True})
    fig = plt.figure(figsize=(516 / 72, 414 / 72))
    ax = fig.add_axes([.324, .065, .465, .863])
    ax.set(xlim=(-16, 0), ylim=(-.68, 28.68), yticks=[])
    ax.xaxis.set_major_locator(MultipleLocator(4))
    ax.grid(axis="x", color="#DDE5E8", lw=.7)
    ax.tick_params(axis="x", length=0, colors=navy, pad=5)
    ax.spines[:].set_visible(False)
    trans = ax.get_yaxis_transform()
    for xpos, title, align in [(-.69, "Period", "left"), (-.448, "Generator", "left"),
                               (.5, "21-day fifth percentile (%)", "center"),
                               (1.215, "Median", "right"), (1.443, "Below", "right")]:
        ax.text(xpos, 30.4, title, ha=align, va="center", transform=trans, weight="bold", color=navy)
    for i, year in enumerate(YEARS):
        y = 28 - 5 * i
        truth = observed[year]
        name = year if year != "2026" else "2026*"
        ax.text(-.69, y-.78, name, weight="bold", color=navy, transform=trans)
        ax.text(-.69, y-2.28, f"{truth:.2f}%", color=rust, transform=trans)
        ax.vlines(truth, y-3.45, y+.45, lw=1.75, color=rust, zorder=4)
        for offset, (model, label, color) in enumerate(models):
            row = points.loc[(year, model)]
            level = y - offset
            ax.text(-.448, level, label, ha="left", va="center", color=color, transform=trans)
            ax.plot([row.lower, row.upper], [level, level], lw=1.55, color=color, solid_capstyle="round")
            ax.scatter(row.q05, level, s=31, color=color, edgecolor="white", linewidth=.5, zorder=5)
            for xpos, value in [(1.215, f"{row.q05:.2f}"), (1.443, f"{100 * row.below_observed:.1f}%")]:
                ax.text(xpos, level, value, ha="right", va="center", transform=trans, color=navy)
        if i < len(YEARS)-1:
            ax.plot([-.69, 1.44], [y-4, y-4], transform=trans, clip_on=False, lw=.6, color="#DDE5E8")
    return fig


if __name__ == "__main__":
    figure = portfolio_figure()
    figure.savefig(Path(__file__).with_name("portfolio-ranges.svg"), metadata={"Date": None})
    if len(sys.argv) > 1:
        figure.savefig(sys.argv[1])
    plt.close(figure)
