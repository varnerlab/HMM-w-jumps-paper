"""Plot observed SPY and two replay paths, and shade the 21-day blocks whose daily moves were of nearly equal size."""
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from episode_rules_figure import NAVY, TEAL, MUTED, style

HERE = Path(__file__).resolve().parent
NEW = HERE / "experiments/replay-review-2026-12-23/results"
OUTPUT = HERE.parents[1] / "arxiv-paper/figs/general-factor/equal-months.pdf"
LEVEL = 0.45  # largest ratio of the standard deviation of the absolute growth rates to their mean in a flagged block
SHADE = "#c77a1f"


def flagged_blocks(growth):
    """Return the first day of every complete 21-day block whose ratio is below the level."""
    size = np.abs(growth[:len(growth) // 21 * 21]).reshape(-1, 21)
    ratio = size.std(axis=1, ddof=1) / size.mean(axis=1)
    return 21 * np.flatnonzero(ratio < LEVEL)


if __name__ == "__main__":
    simulated = pd.read_csv(NEW / "spy-block-examples.csv")
    example = pd.read_csv(HERE / "results/replay-single-example.csv")
    observed = example[example.model == "Observed"]
    print(observed.columns.tolist())
    column = "growth_rate" if "growth_rate" in observed else "g"
    rows = [("A", "SPY", observed[column].to_numpy(), NAVY)]
    for letter, name, label in [("B", "median", "Replay model, a typical path"), ("C", "most", "Replay model, the path with the most shaded blocks")]:
        d = simulated[simulated.example == name].sort_values("day")
        rows.append((letter, label, d.growth_rate.to_numpy(), TEAL))

    fig, axes = plt.subplots(3, 1, figsize=(7.1, 4.6), sharex=True, sharey=True)
    fig.subplots_adjust(left=.075, right=.992, top=.955, bottom=.095, hspace=.30)
    for ax, (letter, label, growth, color) in zip(axes, rows):
        style(ax)
        starts = flagged_blocks(growth)
        for start in starts:
            ax.axvspan(start + .5, start + 21.5, color=SHADE, alpha=.35, linewidth=0, zorder=1)
        ax.plot(np.arange(1, len(growth) + 1), growth, color=color, linewidth=.45, zorder=3)
        ax.set(xlim=(0, len(growth) + 1), ylim=(-31, 31), yticks=[-25, 0, 25])
        ax.text(0, 1.04, letter, transform=ax.transAxes, fontsize=9, fontweight="bold", va="bottom")
        ax.text(.022, 1.04, label, transform=ax.transAxes, fontsize=7.5, color=MUTED, va="bottom")
        ax.text(1, 1.04, f"{len(starts)} of {len(growth) // 21} blocks shaded", transform=ax.transAxes, fontsize=7.5, color=MUTED, va="bottom", ha="right")
        print(letter, len(growth), len(starts))
    axes[1].set_ylabel(r"Growth rate (yr$^{-1}$)", fontsize=8)
    axes[2].set_xlabel("Trading day", fontsize=8)
    fig.savefig(OUTPUT)
