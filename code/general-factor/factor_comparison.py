"""Plot the stock variance explained by each factor block and the simulated pair-correlation errors."""
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from replay_results import means

NAVY, ORANGE, BLUE, PANEL = "#0b1f5c", "#e08a3c", "#82abc4", "#f2f2f2"
OLD, TEAL = "#6b7280", "#12736c"  # teal marks the replay model in every figure


def style(ax):
    ax.set_facecolor(PANEL)
    ax.grid(axis="x", color="white", linewidth=.9)
    ax.set_axisbelow(True)
    ax.tick_params(axis="y", length=0, labelsize=8)
    ax.tick_params(axis="x", length=2.5, labelsize=8)
    for spine in ax.spines.values():
        spine.set_visible(False)


def plot_factor_comparison(data, output):
    replay = means(data, "spec")
    fits = pd.read_csv(data / "explained-variance.csv").merge(
        pd.read_csv(data / "factor-fits.csv")[["ticker", "full_r2"]], on="ticker", validate="one_to_one")
    assert len(fits) == 491
    steps = ["market_r2", "economic_r2", "full_r2"]
    medians = 100 * fits.groupby("sector")[steps].median().sort_values("full_r2")
    assert (medians.diff(axis=1).iloc[:, 1:] >= 0).all().all()

    # Each row changes one part of the factor model in the row above it.
    models = [("Market", "Single index", "SPY,\nresampled residuals"), ("Market", "Market", "SPY,\nmodeled residuals"),
              ("Sector-raw", "Sector raw", "+ sectors,\ndirect draws"), ("Sectors", "Sectors", "+ sectors,\nmixed draws"),
              ("General", "General", "+ economic series\n(general model)")]

    fig = plt.figure(figsize=(7.1, 3.55))
    fit_ax = fig.add_axes([.140, .135, .245, .70])

    style(fit_ax)
    rows = np.arange(len(medians))
    left = np.zeros(len(medians))
    for column, label, color in zip(steps, ["SPY", "+ economic", "+ sectors"], [NAVY, ORANGE, BLUE]):
        fit_ax.barh(rows, medians[column] - left, left=left, height=.68, color=color, label=label)
        left = medians[column].to_numpy()
    names = {"Communication Services": "Comm. services", "Consumer Discretionary": "Cons. discr.",
             "Consumer Staples": "Cons. staples", "Information Technology": "Info. tech.",
             "Health Care": "Health care", "Real Estate": "Real estate"}
    fit_ax.set(yticks=rows, yticklabels=[names.get(s, s) for s in medians.index], xlim=(0, 80),
               ylim=(-.6, len(medians) - .4), xticks=[0, 20, 40, 60, 80])
    fig.text(.2625, .012, "Median variance explained (%)", ha="center", va="bottom", fontsize=8.5)
    fit_ax.legend(ncol=3, loc="lower left", bbox_to_anchor=(-.20, 1.0), frameon=False, fontsize=7.6,
                  handlelength=1, handletextpad=.4, columnspacing=1, borderaxespad=.2)

    rows = np.arange(len(models))
    for column, (window, title) in enumerate([("Training", "2016–2024"), ("2025", "2025"), ("2026", "2026")]):
        ax = fig.add_axes([.560 + .148 * column, .135, .134, .70])
        style(ax)
        # The original JumpHMM has jump episodes and no replay buffer. The replay model has a buffer and no jump episodes.
        for generator, label, color, shift in [("original", "Original JumpHMM (jumps on)", OLD, -.16), ("replay", "Replay model (no jumps)", TEAL, .16)]:
            summary = []
            for file, model, _ in models:
                if generator == "replay":
                    summary.append(replay.loc[(window, model), ["pair_error10", "pair_error", "pair_error90"]].to_numpy())
                    continue
                markets = pd.read_csv(data / f"specs-{generator}-{file}-markets.csv", dtype={"window": str})
                sample = markets[(markets["window"] == window) & (markets["model"] == model)]
                assert len(sample) == sample["seed"].nunique() == 40
                summary.append(sample["pair_error"].quantile([.10, .50, .90]).to_numpy())
            low, median, high = np.array(summary).T
            ax.hlines(rows + shift, low, high, color=color, linewidth=3, alpha=.30)
            ax.plot(median, rows + shift, color=color, marker="o", ms=4.2, linestyle="none", label=label)
        ax.set(yticks=rows, yticklabels=[label for *_, label in models] if column == 0 else [], ylim=(len(models) - .5, -.5),
               xlim=(0, .56), xticks=[0, .2, .4])
        ax.set_xticklabels(["0", ".2", ".4"])
        ax.set_title(title, loc="left", fontsize=8, fontweight="normal", pad=3)
        if column == 0:
            handles, labels = ax.get_legend_handles_labels()
    fig.legend(handles, labels, ncol=2, loc="lower left", bbox_to_anchor=(.500, .880), frameon=False, fontsize=7.6,
               handlelength=.8, handletextpad=.3, columnspacing=1, borderaxespad=0)
    fig.text(.774, .012, "Mean absolute correlation error", ha="center", va="bottom", fontsize=8.5)

    fig.text(.004, .985, "A   Variance explained by sector", va="top", fontsize=10, fontweight="bold")
    fig.text(.440, .985, "B   Error in simulated stock correlations", va="top", fontsize=10, fontweight="bold")
    fig.savefig(output)
    plt.close(fig)
