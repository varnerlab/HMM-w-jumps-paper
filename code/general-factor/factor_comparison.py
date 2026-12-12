"""Plot historical stock fits and simulated pair-correlation errors from the saved experiments."""
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
import numpy as np
import pandas as pd


def plot_factor_comparison(data, output):
    fits = pd.read_csv(data / "explained-variance.csv").sort_values("ticker")
    fits["gain"] = 100 * (fits["economic_r2"] - fits["market_r2"])
    gains = fits.groupby("sector")["gain"]
    sectors = gains.median().sort_values(ascending=False).index

    markets = pd.read_csv(data / "markets.csv")
    index = pd.read_csv(data / "index-comparison.csv")
    baseline = index[index["model"] == "Single index"]
    markets = pd.concat([markets, baseline], ignore_index=True)
    models = [
        ("Single index", "Single index, resampled"),
        ("Market", "Single index, modeled"),
        ("Economic", "Economic, mixed"),
        ("Sector raw", "Sectors, direct"),
        ("Sectors", "Sectors, mixed"),
        ("Unmixed", "Economic + sectors, direct"),
        ("General", "General, mixed"),
    ]
    navy, blue, rust = "#172f61", "#82abc4", "#aa4928"
    fig, (fit_ax, error_ax) = plt.subplots(2, 1, figsize=(6.65, 7.5))
    fit_ax.set_position([.30, .565, .685, .36])
    error_ax.set_position([.30, .103, .685, .276])

    for ax in (fit_ax, error_ax):
        ax.spines[["left", "right", "top"]].set_visible(False)
        ax.spines["bottom"].set_color("#84909b")
        ax.set_axisbelow(True)
        ax.grid(axis="x", color="#dae0e5", linewidth=.65)
        ax.tick_params(axis="y", length=0, pad=7, labelsize=9.1)
        ax.tick_params(axis="x", length=3, color="#84909b", labelsize=9)

    # Spread nearby stock marks vertically so concentrations remain visible on the linear scale.
    rng = np.random.default_rng(42)
    for row, sector in enumerate(sectors):
        values = gains.get_group(sector)
        low, median, high = values.quantile([.10, .50, .90])
        cloud_y = row - .11 + rng.uniform(-.15, .15, size=len(values))
        fit_ax.scatter(values, cloud_y, s=9, color=blue, alpha=.68, linewidths=0)
        fit_ax.hlines(row + .20, low, high, color=navy, linewidth=1.15)
        fit_ax.plot(median, row + .20, "|", color=navy, markersize=5.4, markeredgewidth=1.5)

    fit_ax.set(yticks=np.arange(len(sectors)), yticklabels=sectors, ylim=(len(sectors)-.4, -.55),
               xlim=(-.24, 17.55), xticks=[0, 4, 8, 12, 16],
               xlabel="Gain in explained stock variance (percentage points)")
    fig.text(.006, .983, "A   Stock variation explained by economic factors beyond SPY",
             va="top", fontsize=11.5, fontweight="bold")
    stock_key = Line2D([], [], ls="none", marker="o", ms=4, color=blue)
    range_key = Line2D([], [], color=navy, linewidth=1.15, marker="|", ms=6, markeredgewidth=1.5)
    fig.legend([stock_key, range_key], ["Individual stock", "Sector median and 10th–90th percentiles"],
               ncol=2, loc="upper left", bbox_to_anchor=(.006, .956), frameon=False,
               fontsize=8.6, borderaxespad=0, handlelength=2, columnspacing=1.6)

    periods = [("Training", "2016–2024", navy, "o", -.20), ("2025", "2025", rust, "D", 0),
               ("2026", "2026 to Nov. 24", "#357662", "^", .20)]
    period_keys = []
    for window, label, color, marker, offset in periods:
        face = color if window == "Training" else "white"
        period_keys.append(Line2D([], [], color=color, lw=1.5, marker=marker, ms=5,
                                  markerfacecolor=face, label=label))
        for row, (model, _) in enumerate(models):
            sample = markets[(markets["window"] == window) & (markets["model"] == model)]
            assert len(sample) == sample["seed"].nunique() == 40
            low, median, high = sample["pair_error"].quantile([.10, .50, .90])
            error_ax.hlines(row+offset, low, high, color=color, linewidth=1.5)
            error_ax.plot(median, row+offset, marker=marker, ms=5, markerfacecolor=face,
                          markeredgecolor=color, markeredgewidth=1.1, zorder=3)

    error_ax.set(yticks=np.arange(len(models)), yticklabels=[label for _, label in models],
                 ylim=(len(models)-.45, -.55), xlim=(0, .29), xticks=[0, .04, .08, .12, .16, .20, .24, .28],
                 xlabel="Mean absolute error in stock-pair correlations")
    fig.text(.006, .444, "B   Correlation error across simulated markets",
             va="top", fontsize=11.5, fontweight="bold")
    fig.legend(handles=period_keys, ncol=3, loc="upper left", bbox_to_anchor=(.006, .416),
               frameon=False, fontsize=8.6, borderaxespad=0, handlelength=2.8, columnspacing=1.6)
    fig.savefig(output, bbox_inches="tight", pad_inches=.025)
    plt.close(fig)
