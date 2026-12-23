"""Show the stylized facts of daily SPY growth in the 2016-2024 training data."""
from pathlib import Path
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from scipy import stats
from episode_rules_figure import NAVY, MUTED, style

AMBER = "#c77700"
LAGS = 252


def autocorrelation(x, lags):
    """Sample autocorrelation with the full-series mean and sum of squared deviations at every lag."""
    y = x - x.mean()
    return np.array([(y[k:] * y[:-k]).sum() for k in range(1, lags + 1)]) / (y * y).sum()


def plot_stylized_facts(data, output):
    example = pd.read_csv(data/"replay-single-example.csv")
    g = example.loc[example.model == "Observed", "growth_rate"].to_numpy()
    published = pd.read_csv(data/"observed-series.csv").query("ticker == 'SPY' and window == 'Training'").iloc[0]
    kurtosis = stats.kurtosis(g)
    # The figure must use the same series as the table of observed statistics.
    if len(g) != published["n"] or not np.isclose(kurtosis, published["kurt"]):
        raise ValueError("The saved SPY path differs from the training data in observed-series.csv")

    fig, axes = plt.subplots(2, 2, figsize=(7.1, 5.3))
    fig.subplots_adjust(left=.085, right=.985, top=.945, bottom=.085, hspace=.42, wspace=.22)
    for ax in axes.flat:
        style(ax)
    density, quantiles, signed, magnitude = axes.flat

    x = np.linspace(-10, 10, 801)
    location = np.median(g)
    laplace = stats.laplace(location, np.abs(g - location).mean())
    gaussian = stats.norm(g.mean(), g.std())
    density.hist(g, bins=np.arange(-30, 30.5, .5), density=True, color=NAVY, alpha=.30, linewidth=0, label="SPY")
    density.plot(x, gaussian.pdf(x), color=MUTED, linewidth=1.5, linestyle=(0, (4, 2)), label="Gaussian fit")
    density.plot(x, laplace.pdf(x), color=AMBER, linewidth=1.6, label="Laplace fit")
    density.set(xlim=(-10, 10), xticks=[-10, -5, 0, 5, 10], ylim=(0, .31), yticks=[0, .1, .2, .3])
    density.legend(loc="upper right", frameon=False, fontsize=7, labelcolor=MUTED, handlelength=1.5, borderaxespad=.3)
    density.text(.02, .96, f"Excess kurtosis  {kurtosis:.1f}", transform=density.transAxes, fontsize=7, va="top", color=MUTED)

    z = np.sort((g - g.mean()) / g.std())
    q = stats.norm.ppf((np.arange(1, len(z) + 1) - .5) / len(z))
    quantiles.plot([-4, 4], [-4, 4], color=MUTED, linewidth=1.3, linestyle=(0, (4, 2)))
    quantiles.scatter(q, z, s=6, color=NAVY, linewidth=0, zorder=3)
    quantiles.text(2.55, 1.35, "Gaussian", fontsize=7, color=MUTED, ha="left", va="center")
    quantiles.set(xlim=(-4, 4), xticks=[-4, -2, 0, 2, 4], ylim=(-11.5, 9), yticks=[-10, -5, 0, 5])

    # Approximate 95% bounds for the sample autocorrelation of white noise.
    bound = 1.96 / np.sqrt(len(g))
    lags = np.arange(1, LAGS + 1)
    for ax, series in [(signed, g), (magnitude, np.abs(g))]:
        ax.vlines(lags, 0, autocorrelation(series, LAGS), color=NAVY, linewidth=1., alpha=.85)
        ax.axhline(0, color="#777777", linewidth=.6)
        for level in (-bound, bound):
            ax.axhline(level, color="black", linewidth=.7, linestyle=(0, (4, 2.5)), zorder=4)
        ax.set(xlim=(-2, LAGS + 3), xticks=[1, 50, 100, 150, 200, 250], ylim=(-.2, .5), yticks=[-.2, 0, .2, .4])

    names = [("A", "Distribution of daily growth", "Growth rate (yr$^{-1}$)", "Density"),
             ("B", "Quantiles against a Gaussian", "Gaussian quantile", "SPY quantile (standardized)"),
             ("C", "Autocorrelation of g", "Lag (trading days)", "Autocorrelation"),
             ("D", "Autocorrelation of |g|", "Lag (trading days)", "Autocorrelation")]
    for ax, (tag, name, across, up) in zip(axes.flat, names):
        ax.set_xlabel(across, fontsize=7.8)
        ax.set_ylabel(up, fontsize=7.8)
        box = ax.get_position()
        fig.text(box.x0, box.y1 + .018, tag, fontsize=9.5, fontweight="bold", va="baseline")
        fig.text(box.x0 + .024, box.y1 + .018, name, fontsize=7.8, va="baseline", color="#333333")
    fig.savefig(output)
    plt.close(fig)


if __name__ == "__main__":
    here = Path(__file__).resolve().parent
    default = here.parents[1]/"arxiv-paper"/"figs"/"general-factor"/"stylized-facts.pdf"
    plt.rcParams.update({"font.family": "DejaVu Sans", "pdf.fonttype": 42})
    plot_stylized_facts(here/"results", Path(sys.argv[1]) if len(sys.argv) > 1 else default)
