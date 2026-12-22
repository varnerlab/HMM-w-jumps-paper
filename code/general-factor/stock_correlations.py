"""Draw the stock-pair correlations in the sector-ordered heatmaps."""
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd


def plot_stock_correlations(data_dir, output):
    stocks = pd.read_csv(data_dir / "universe.csv").sort_values(["sector", "ticker"])
    # The simulated correlations come from the replay model, averaged over 40 markets for each pair.
    pairs = pd.read_csv(data_dir / "observed-stock-correlations.csv.gz").rename(columns={"correlation": "observed"})
    for key, specification in [("direct", "Unmixed"), ("general", "General")]:
        simulated = pd.read_csv(data_dir / f"specs-replay-{specification}-pairs.csv.gz").rename(columns={"correlation": key})
        pairs = pairs.merge(simulated, on=["first", "second"], validate="one_to_one")
    tickers = pd.Index(stocks.ticker)
    i = tickers.get_indexer(pairs["first"])
    j = tickers.get_indexer(pairs["second"])
    n = len(tickers)
    assert (i >= 0).all() and (j >= 0).all() and (i != j).all()
    assert len(pairs) == n * (n - 1) // 2

    # Both axes follow the lecture's sector order, with tickers alphabetical within each sector.
    counts = stocks.groupby("sector", sort=False).size()
    labels = {"Communication Services": "Comm. services", "Consumer Discretionary": "Cons. discr.",
              "Consumer Staples": "Cons. staples", "Energy": "Energy", "Financials": "Financials",
              "Health Care": "Health care", "Industrials": "Industrials", "Information Technology": "Info. tech.",
              "Materials": "Materials", "Real Estate": "Real estate", "Utilities": "Utilities"}
    centers = (counts.cumsum() - (counts + 1) / 2).to_numpy()
    boundaries = counts.cumsum().to_numpy()[:-1] - .5
    models = [("observed", "A   Observed"), ("direct", "B   Direct draws"), ("general", "C   Mixed draws")]
    values = pairs[[key for key, _ in models]].to_numpy()
    # Fewer than 0.2 percent of the pairs lie beyond each end of the color scale.
    low, high = 0., .8
    assert (values < low).mean() < .002 and (values > high).mean() < .002

    fig, axes = plt.subplots(1, 3, figsize=(7.1, 2.95))
    fig.subplots_adjust(left=.122, right=.995, top=.905, bottom=.185, wspace=.05)
    for ax, (key, title) in zip(axes, models):
        matrix = np.full((n, n), np.nan)
        matrix[i, j] = matrix[j, i] = pairs[key].to_numpy()
        np.fill_diagonal(matrix, 1.)
        assert np.isfinite(matrix).all()
        image = ax.imshow(matrix, cmap="viridis", vmin=low, vmax=high, interpolation="none", origin="upper")
        for edge in boundaries:
            ax.axhline(edge, color="white", linewidth=.35, alpha=.8)
            ax.axvline(edge, color="white", linewidth=.35, alpha=.8)
        ax.tick_params(length=0, pad=2.5, labelsize=7)
        ax.set_xticks([])
        ax.set_yticks(centers, [labels[s] for s in counts.index] if ax is axes[0] else [""] * len(counts))
        for spine in ax.spines.values():
            spine.set_visible(False)
        ax.set_title(title, loc="left", fontsize=10, fontweight="bold", pad=4)
    middle = axes[1].get_position()
    bar = fig.colorbar(image, cax=fig.add_axes([middle.x0, .125, middle.width, .026]),
                       orientation="horizontal", extend="both")
    bar.set_ticks(np.arange(low, high + .01, .2))
    bar.set_label("Pearson correlation", fontsize=8.5, labelpad=1)
    bar.ax.tick_params(length=2, labelsize=7.5)
    bar.outline.set_visible(False)
    fig.savefig(output, dpi=600)
    plt.close(fig)
