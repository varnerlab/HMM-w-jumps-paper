"""Contrast SPY paths under forced-tail episodes with paths under the severity rule."""
from pathlib import Path
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
import numpy as np
import pandas as pd

NAVY, RED, TEAL, PANEL, MUTED = "#0b1f5c", "#d1332e", "#12736c", "#f2f2f2", "#6b7280"
GROUPS = [("fitted", "Fitted trigger", RED),
          ("tenfold", "Tenfold trigger", RED),
          ("severity", "Shared severity", TEAL)]


def style(ax):
    ax.set_facecolor(PANEL)
    ax.grid(color="white", linewidth=.7)
    ax.set_axisbelow(True)
    ax.tick_params(labelsize=7, length=2, color=MUTED, labelcolor=MUTED)
    for spine in ax.spines.values():
        spine.set_visible(False)


def add_key(ax, title, observed, simulated, color):
    """Name the two series and give the statistic for each beside its color."""
    handles = [Line2D([], [], color=c, linewidth=1.8) for c in (NAVY, color)]
    legend = ax.legend(handles, [f"SPY  {observed}", f"Simulated  {simulated}"], title=title,
                       loc="upper right", frameon=False, fontsize=7, title_fontsize=7, labelcolor=MUTED,
                       handlelength=1.3, handletextpad=.5, labelspacing=.3, borderaxespad=.3, alignment="left")
    legend.get_title().set_color(MUTED)


def plot_episode_rules(data, output):
    paths = pd.read_csv(data / "episode-rules-paths.csv")
    paths = paths[paths["window"] == "Training"]
    acf = pd.read_csv(data / "episode-rules-acf.csv")
    density = pd.read_csv(data / "episode-rules-density.csv")
    example = pd.read_csv(data / "episode-rules-example.csv")
    observed = paths[paths.group == "observed"].iloc[0]

    fig = plt.figure(figsize=(7.1, 7.7))
    top = fig.add_gridspec(2, 3, left=.085, right=.98, top=.945, bottom=.470, hspace=.34, wspace=.10)
    strips = fig.add_gridspec(4, 1, left=.085, right=.98, top=.395, bottom=.055, hspace=.16)

    for col, (group, title, color) in enumerate(GROUPS):
        sample = paths[paths.group == group]
        assert len(sample) == sample.seed.nunique() == 100 and (sample.episode_days > 0).all()
        ax = fig.add_subplot(top[0, col])
        style(ax)
        d = density[density.group == group]
        edges = [*d.left, d.right.iloc[-1]]
        floor = 1e-5
        ax.stairs(d.high, edges, baseline=d.low.clip(lower=floor), fill=True, color=color, alpha=.25, linewidth=0)
        ax.stairs(d["mean"].clip(lower=floor), edges, baseline=None, color=color, linewidth=1.5)
        ax.stairs(d.observed.where(d.observed > 0, floor), edges, baseline=None, color=NAVY, linewidth=1.1)
        ax.set(yscale="log", ylim=(2e-4, 5), yticks=[1e-3, 1e-2, 1e-1], xlim=(-25, 25), xticks=[-20, -10, 0, 10, 20])
        add_key(ax, "Excess kurtosis", f"{observed['kurt']:.1f}", f"{sample['kurt'].mean():.1f}", color)
        ax.minorticks_off()
        ax.set_title(title, loc="center", fontsize=8.5, fontweight="normal", color="#333333", pad=5)

        lag_ax = fig.add_subplot(top[1, col])
        style(lag_ax)
        a = acf[(acf.group == group) & (acf.lag <= 100)]
        lag_ax.vlines(a.lag, 0, a.observed, color=NAVY, linewidth=.9, alpha=.75)
        lag_ax.fill_between(a.lag, a.low, a.high, color=color, alpha=.22, linewidth=0)
        lag_ax.plot(a.lag, a["mean"], color=color, linewidth=1.8)
        lag_ax.axhline(0, color="#777777", linewidth=.6)
        # Approximate 95% bounds for the sample autocorrelation of white noise.
        bound = 1.96 / np.sqrt(len(example))
        for level in (-bound, bound):
            lag_ax.axhline(level, color="black", linewidth=.8, linestyle=(0, (4, 2.5)), zorder=4)
        lag_ax.set(ylim=(-.14, .62), yticks=[0, .2, .4, .6], xlim=(0, 101), xticks=[1, 25, 50, 75, 100])
        five = a[a.lag == 5].iloc[0]
        add_key(lag_ax, "Lag 5", f"{five.observed:.2f}", f"{five['mean']:.2f}", color)
        if col == 1:
            ax.set_xlabel("Daily growth rate (yr$^{-1}$)", fontsize=7.8)
            lag_ax.set_xlabel("Lag (trading days)", fontsize=7.8)
        if col == 0:
            ax.set_ylabel("Density", fontsize=7.8)
            lag_ax.set_ylabel("Autocorrelation of |g|", fontsize=7.8)
        else:
            ax.tick_params(which="both", labelleft=False, left=False)
            lag_ax.tick_params(labelleft=False, left=False)

    rows = [("observed", "SPY", NAVY), ("fitted", "Fitted trigger", RED),
            ("tenfold", "Tenfold trigger", RED), ("severity", "Shared severity", TEAL)]
    for row, (group, label, color) in enumerate(rows):
        ax = fig.add_subplot(strips[row])
        style(ax)
        if group != "observed":
            flag = example[f"{group}_episode"].to_numpy() > 0
            ax.fill_between(example.day, -40, 40, where=flag, step="mid", color=color, alpha=.17, linewidth=0)
        ax.plot(example.day, example[group], color=color, linewidth=.55)
        ax.set(ylim=(-36, 36), yticks=[-25, 0, 25], xlim=(0, len(example)))
        ax.text(.008, .93, label, transform=ax.transAxes, fontsize=7, va="top", color=MUTED)
        if row < len(rows) - 1:
            ax.tick_params(labelbottom=False)
        else:
            ax.set_xlabel("Trading day", fontsize=7.8)
    fig.text(.022, .225, "Growth rate (yr$^{-1}$)", rotation=90, va="center", ha="center", fontsize=7.8)
    for y, tag in [(.968, "A"), (.700, "B"), (.413, "C")]:
        fig.text(.004, y, tag, fontsize=9.5, fontweight="bold", va="top")
    fig.savefig(output)
    plt.close(fig)


if __name__ == "__main__":
    here = Path(__file__).resolve().parent
    default = here.parents[1] / "arxiv-paper" / "figs" / "general-factor" / "episode-rules.pdf"
    plt.rcParams.update({"font.family": "DejaVu Sans", "pdf.fonttype": 42})
    plot_episode_rules(here / "results", Path(sys.argv[1]) if len(sys.argv) > 1 else default)
