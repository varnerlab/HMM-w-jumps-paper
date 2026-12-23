"""Contrast SPY with simulated paths without and with a replay buffer."""
from pathlib import Path
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from episode_rules_figure import NAVY, RED, TEAL, MUTED, style, add_key

# Neither model has jump episodes. HMM-NJ has no buffer, and the replay model has the buffer and the reversal term.
MODELS = [("Ordinary", "HMM-NJ", RED), ("Replay and reversal", "Replay model", TEAL)]


# Share of 21-day blocks by the ratio of the standard deviation of the absolute growth rates to their mean.
DISPERSION = "experiments/replay-review-2026-12-23/results/spy-dispersion.csv"


def plot_replay(data, output):
    paths = pd.read_csv(data/"replay-single-paths.csv", dtype={"window": str})
    paths = paths[(paths.ticker == "SPY") & (paths.window == "Training")]
    observed = paths[paths.model == "Observed"].iloc[0]
    tables = {name: pd.read_csv(data/f"replay-single-{name}.csv") for name in ("density", "signed-acf", "acf", "months", "example")}
    tables["dispersion"] = pd.read_csv(data.parent/DISPERSION)
    days = (tables["example"].model == "Observed").sum()

    fig = plt.figure(figsize=(7.1, 6.9))
    top = fig.add_gridspec(2, 5, left=.085, right=.992, top=.930, bottom=.475, hspace=.13, wspace=.30)
    strips = fig.add_gridspec(3, 1, left=.085, right=.992, top=.372, bottom=.060, hspace=.14)
    for row, (model, title, color) in enumerate(MODELS):
        sample = paths[paths.model == model]
        assert len(sample) == sample.seed.nunique() == 100
        part = {name: t[t.model == model] for name, t in tables.items()}
        axes = [fig.add_subplot(top[row, col]) for col in range(5)]
        for ax in axes:
            style(ax)

        d, floor = part["density"], 1e-5
        edges = [*d.x, d.x.iloc[-1] + 1]
        axes[0].stairs(d.high, edges, baseline=d.low.clip(lower=floor), fill=True, color=color, alpha=.25, linewidth=0)
        axes[0].stairs(d.center.clip(lower=floor), edges, baseline=None, color=color, linewidth=1.5)
        axes[0].stairs(d.observed.where(d.observed > 0, floor), edges, baseline=None, color=NAVY, linewidth=1.1)
        axes[0].set(yscale="log", ylim=(2e-4, 9), yticks=[1e-3, 1e-2, 1e-1], xlim=(-32, 32), xticks=[-25, 0, 25])
        axes[0].minorticks_off()
        add_key(axes[0], "Excess kurtosis", f"{observed['kurt']:.1f}", f"{sample['kurt'].mean():.1f}", color)

        # The signed panel has a finer scale, because its values are small at every lag.
        for ax, name, lag, limits, ticks in [(axes[1], "signed-acf", 1, (-.21, .36), [-.2, -.1, 0, .1, .2]),
                                             (axes[2], "acf", 5, (-.14, .62), [0, .2, .4, .6])]:
            a = part[name]
            ax.vlines(a.x, 0, a.observed, color=NAVY, linewidth=.8, alpha=.75)
            ax.fill_between(a.x, a.low, a.high, color=color, alpha=.22, linewidth=0)
            ax.plot(a.x, a.center, color=color, linewidth=1.6)
            # Approximate 95% bounds for the sample autocorrelation of white noise.
            for level in (-1.96/np.sqrt(days), 1.96/np.sqrt(days)):
                ax.axhline(level, color="black", linewidth=.7, linestyle=(0, (4, 2.5)), zorder=4)
            ax.set(ylim=limits, yticks=ticks, xlim=(0, 101), xticks=[1, 50, 100])
            at = a[a.x == lag].iloc[0]
            add_key(ax, f"Lag {lag}", f"{at.observed:.2f}".replace("-", "\N{MINUS SIGN}"), f"{at.center:.2f}".replace("-", "\N{MINUS SIGN}"), color)

        m = part["months"]
        axes[3].fill_between(m.x, m.low, m.high, color=color, alpha=.22, linewidth=0)
        axes[3].plot(m.x, m.center, color=color, linewidth=1.8)
        axes[3].plot(m.x, m.observed, color=NAVY, linewidth=1.3)
        axes[3].set(xscale="log", xlim=(4, 80), ylim=(0, 1.55), yticks=[0, .5, 1])
        axes[3].set_xticks([5, 10, 20, 40], ["5", "10", "20", "40"])
        axes[3].minorticks_off()
        ten = m.loc[m.x == 10, ["observed", "center"]]
        if len(ten) != 1:
            raise ValueError("Rerun replay_single.jl simulate to count blocks at exactly 10%")
        add_key(axes[3], "Below 10%", f"{ten.observed.item():.1%}", f"{ten.center.item():.1%}", color)

        # A block with a small ratio holds moves of nearly equal size.
        q = part["dispersion"]
        axes[4].fill_between(q.x, q.low, q.high, color=color, alpha=.22, linewidth=0)
        axes[4].plot(q.x, q.center, color=color, linewidth=1.8)
        axes[4].plot(q.x, q.observed, color=NAVY, linewidth=1.3)
        axes[4].axvline(.45, color="black", linewidth=.7, linestyle=(0, (4, 2.5)), ymax=1/1.55)
        axes[4].set(xlim=(.2, 1.6), xticks=[.45, 1, 1.5], ylim=(0, 1.55), yticks=[0, .5, 1])
        axes[4].set_xticks([.45, 1, 1.5], ["0.45", "1", "1.5"])
        add_key(axes[4], "Below 0.45", f"{observed['equal_months']:.1%}", f"{sample['equal_months'].mean():.1%}", color)

        # Five panels share the width of the page, so the keys use smaller type.
        for ax in axes:
            key = ax.get_legend()
            for text in [key.get_title(), *key.get_texts()]:
                text.set_fontsize(6)

        # The row name sits in the left margin, so it never meets the legend.
        box = axes[0].get_position()
        fig.text(.012, (box.y0 + box.y1) / 2, f"{title} (no jumps)", rotation=90, va="center", ha="left", fontsize=8.5, color="#333333")
        columns = [("A", "Density", "Growth rate (yr$^{-1}$)"), ("B", "Autocorr. of g", "Lag (trading days)"),
                   ("C", "Autocorr. of |g|", "Lag (trading days)"), ("D", "Share of months", "Volatility (%)"),
                   ("E", "Share of months", "SD / mean of |g|")]
        for ax, (tag, name, unit) in zip(axes, columns):
            if row == 0:
                ax.tick_params(labelbottom=False)
                place = ax.get_position()
                fig.text(place.x0, .945, tag, fontsize=9.5, fontweight="bold", va="baseline")
                fig.text(place.x0 + .024, .945, name, fontsize=7.8, va="baseline", color="#333333")
            else:
                ax.set_xlabel(unit, fontsize=7.8)

    for row, (model, label, color) in enumerate([("Observed", "SPY", NAVY), *MODELS]):
        ax = fig.add_subplot(strips[row])
        style(ax)
        x = tables["example"][tables["example"].model == model]
        ax.plot(x.day, x.growth_rate, color=color, linewidth=.55)
        ax.set(ylim=(-36, 36), yticks=[-25, 0, 25], xlim=(0, days))
        ax.text(.008, .93, label, transform=ax.transAxes, fontsize=7.5, va="top", color="#333333")
        if row < 2:
            ax.tick_params(labelbottom=False)
        else:
            ax.set_xlabel("Trading day", fontsize=7.8)
    fig.text(.020, .215, "Growth rate (yr$^{-1}$)", rotation=90, va="center", ha="center", fontsize=7.8)
    fig.text(.085, .383, "F", fontsize=9.5, fontweight="bold", va="baseline")
    fig.savefig(output)
    plt.close(fig)


if __name__ == "__main__":
    here = Path(__file__).resolve().parent
    default = here.parents[1]/"arxiv-paper"/"figs"/"general-factor"/"replay-buffer.pdf"
    plt.rcParams.update({"font.family": "DejaVu Sans", "pdf.fonttype": 42})
    plot_replay(here/"results", Path(sys.argv[1]) if len(sys.argv) > 1 else default)
