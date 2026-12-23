"""Compare the replay model with GARCH on every criterion for SPY and 44 stocks from 11 sectors.

Usage: python sector_stocks_table.py [WORK]
With WORK, first combine its per-asset files into results/sector-stocks.csv. Then write sector-wins-rows.tex, which counts the
stocks with a smaller replay error, and sector-counts-rows.tex, which gives the counts within each sector.
"""
import sys
from pathlib import Path
import numpy as np
import pandas as pd
from generator_study_tables import DATA, TABLE, row

FORMS = ["constant mean", "daily part", "reversal term"]
GARCH = [f"{shock} GARCH, {form}" for shock in ("Gaussian", "Student-t") for form in FORMS]
# Each measure gives its column, whether it is already an error, the decimals in the table and its label.
MEASURES = [("kurt", False, 1, "Excess kurtosis"), ("signed_acf", True, 3, "Autocorrelation, $g_t$"), ("acf", True, 3, "Autocorrelation, $|g_t|$"),
            ("q05", False, 2, "21-day fifth percentile"), ("ks", True, 3, "KS distance"), ("equal_months", False, 1, "Equal-sized blocks")]


def errors():
    """Error of every asset, period, model and measure. The two later periods are averaged after taking errors."""
    d = pd.read_csv(DATA / "sector-stocks.csv", dtype={"period": str})
    d["equal_months"] *= 100
    observed = d[d.model == "Observed"].set_index(["ticker", "period"])
    d = d[d.model != "Observed"]
    # Average each replay statistic over the searches before taking its error.
    names = [m[0] for m in MEASURES]
    means = d.groupby(["ticker", "sector", "period", "model"], sort=False)[names].mean().reset_index()
    key = pd.MultiIndex.from_frame(means[["ticker", "period"]])
    for name, is_error, _, _ in MEASURES:
        if not is_error:
            means[name] = np.abs(means[name].to_numpy() - observed[name].loc[key].to_numpy())
    means["later"] = means.period != "Training"
    return means.groupby(["later", "ticker", "sector", "model"], sort=False)[names].mean()


def median_table(e):
    """Median error over the 44 stocks for every model and measure."""
    stocks = e[e.index.get_level_values("ticker") != "SPY"]
    return stocks.groupby(["later", "model"]).median()


def write_rows(name, spec, headers, lines, top):
    body = [rf"\begin{{tabular}}{{{spec}}}\toprule", top, row(*headers), r"\midrule", *lines, r"\bottomrule\end{tabular}"]
    (TABLE / f"{name}-rows.tex").write_text("\n".join(body) + "\n")


def wins(e, tickers):
    """Number of the listed assets for which the replay model has the smaller error."""
    e = e[e.index.get_level_values("ticker").isin(tickers)].reset_index("sector", drop=True)
    replay = e.xs("Replay", level="model")
    return {(later, model, name): int((replay.loc[later, name] < e.xs(model, level="model").loc[later, name]).sum())
            for later in (False, True) for model in ["HMM-NJ", *GARCH] for name, *_ in MEASURES}


if __name__ == "__main__":
    if len(sys.argv) > 1:
        files = sorted(Path(sys.argv[1]).glob("sector-[0-9][0-9].csv"))
        assert len(files) == 45
        d = pd.concat([pd.read_csv(f, dtype={"period": str}) for f in files], ignore_index=True)
        assert len(d) == 45 * 324 and np.isfinite(d.select_dtypes("number")).all().all()
        d.to_csv(DATA / "sector-stocks.csv", index=False, float_format="%.6g")
    e = errors()
    tickers = list(dict.fromkeys(e.index.get_level_values("ticker")))
    holdings = pd.read_csv(DATA / "sector-portfolio-holdings.csv")
    first = holdings.groupby("sector", sort=False).ticker.first().tolist()
    stocks = [t for t in tickers if t != "SPY"]
    names = [m[0] for m in MEASURES]

    # Panel A counts all 44 stocks and the first stock of each sector, for every comparison model.
    lines = []
    for title, group in [("44 stocks, four per sector", stocks), ("11 stocks, the first of each sector", first)]:
        if lines:
            lines.append(r"\midrule")
        lines.append(rf"\multicolumn{{13}}{{l}}{{\emph{{{title}}}}} \\")
        count = wins(e, group)
        for model in ["HMM-NJ", *GARCH]:
            label = model.replace("Student-t", "Student-$t$").replace("daily part", "first-order autoregression")
            lines.append(row(label, *(count[later, model, name] for later in (False, True) for name in names)))
    top = r" & \multicolumn{6}{c}{Training, 2016--2024} & \multicolumn{6}{c}{Later periods} \\" + "\n" + r"\cmidrule(lr){2-7}\cmidrule(lr){8-13}"
    headers = ["Replay closer than", *["Kurt.", "$g_t$", "$|g_t|$", "5th pct.", "KS", "Equal"] * 2]
    write_rows("sector-wins", "l" + "r" * 12, headers, lines, top)

    # Panel B gives the counts within each sector against Student-t GARCH with a constant mean.
    lines = []
    for sector, group in holdings.groupby("sector", sort=False).ticker:
        count = wins(e, group.tolist())
        lines.append(row(sector, ", ".join(group), *(count[later, "Student-t GARCH, constant mean", name] for later in (False, True) for name in ["kurt", "acf", "q05"])))
    top = r" & & \multicolumn{3}{c}{Training, 2016--2024} & \multicolumn{3}{c}{Later periods} \\" + "\n" + r"\cmidrule(lr){3-5}\cmidrule(lr){6-8}"
    write_rows("sector-counts", "llrrrrrr", ["Sector", "Stocks", *["Kurt.", "$|g_t|$", "5th pct."] * 2], lines, top)
