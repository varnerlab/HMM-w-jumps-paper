"""Draw the stock-pair correlations in the sector-ordered heatmaps."""
import matplotlib.pyplot as plt
from matplotlib.colors import LinearSegmentedColormap, Normalize
from matplotlib.patches import Circle, Rectangle
import numpy as np
import pandas as pd


def plot_stock_correlations(data_dir, output):
    stocks = pd.read_csv(data_dir / "universe.csv").sort_values(["sector", "ticker"])
    pairs = pd.read_csv(data_dir / "training-stock-correlations.csv.gz")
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
    sector_labels = [labels[s] for s in counts.index]
    focus_sectors = ["Real Estate", "Utilities"]
    focus = np.flatnonzero(stocks.sector.isin(focus_sectors))
    focus_counts = counts.loc[focus_sectors]
    focus_tickers = tickers[focus]
    example = (focus_tickers.get_loc("SBAC"), focus_tickers.get_loc("CCI"))
    assert np.array_equal(focus, np.arange(focus[0], focus[-1] + 1))
    focus_centers = (focus_counts.cumsum() - (focus_counts + 1) / 2).to_numpy()
    models = [("observed", "A   Observed"), ("direct", "B   Direct factors"), ("general", "C   General factor model")]
    values = pairs[[key for key, _ in models]]
    assert ((values >= -1) & (values <= 1)).all().all()
    color_limits = Normalize(vmin=min(-.2, np.floor(values.min().min() * 5) / 5), vmax=1)
    # Keep the lecture's viridis colors for nonnegative correlations and extend the scale below zero.
    viridis = plt.get_cmap("viridis")
    stops = [(0., "#05030b")] + [(color_limits(v), viridis(v)) for v in np.linspace(0, 1, 256)]
    palette = LinearSegmentedColormap.from_list("stock correlations", stops, N=512)

    fig, axes = plt.subplots(3, 2, figsize=(7.1, 9.25))
    fig.subplots_adjust(left=.176, right=.984, top=.925, bottom=.16, hspace=.22, wspace=.30)
    for row, (key, title) in enumerate(models):
        matrix = np.full((n, n), np.nan)
        matrix[i, j] = matrix[j, i] = pairs[key].to_numpy()
        np.fill_diagonal(matrix, 1.)
        assert np.isfinite(matrix).all()
        full, detail = axes[row]
        for ax, grid in [(full, matrix), (detail, matrix[np.ix_(focus, focus)])]:
            image = ax.imshow(grid, cmap=palette, norm=color_limits, interpolation="none", origin="upper")
            ax.tick_params(length=0, pad=2.5, labelsize=8)
            for spine in ax.spines.values():
                spine.set_visible(False)
        full.set_title(title, loc="left", fontsize=10, fontweight="bold", pad=4)
        full.set_yticks(centers, sector_labels)
        full.set_xticks(centers, sector_labels, rotation=90)
        full.add_patch(Rectangle((focus[0] - .5, focus[0] - .5), len(focus), len(focus),
                                 fill=False, edgecolor="white", linewidth=.7))
        detail.set_yticks(focus_centers, [labels[s] for s in focus_sectors])
        detail.set_xticks(focus_centers, [labels[s] for s in focus_sectors])
        boundary = focus_counts.iloc[0] - .5
        detail.axhline(boundary, color="white", lw=.45)
        detail.axvline(boundary, color="white", lw=.45)
        detail.add_patch(Circle(example, radius=1.2, fill=False, edgecolor="white", linewidth=.8))
        if row < len(models) - 1:
            full.tick_params(labelbottom=False)
            detail.tick_params(labelbottom=False)

    for ax, heading in zip(axes[0], [f"All {n} stocks", "Real estate and utilities"]):
        x = ax.get_position().x0
        fig.text(x, .963, heading, ha="left", fontsize=10, fontweight="bold")
    right_column = axes[-1, 1].get_position()
    bar = fig.colorbar(image, cax=fig.add_axes([right_column.x0, .088, right_column.width, .013]),
                       orientation="horizontal")
    bar.set_ticks(np.arange(color_limits.vmin, 1.01, .2))
    bar.set_label("Pearson correlation", fontsize=9)
    bar.ax.tick_params(length=2, labelsize=8)
    bar.outline.set_visible(False)
    fig.savefig(output, bbox_inches="tight", pad_inches=.025)
    plt.close(fig)
