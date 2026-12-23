"""Write the manuscript table that compares the replay model with GARCH on every criterion at once.

Every entry is an error, the distance of a simulated statistic from its observed value. The rows cover stand-alone fits to SPY and
to 44 stocks from 11 sectors (sector_stocks.jl), and the 44-stock portfolio of the general factor model.
Usage: python criteria_table.py
Reads the saved results and writes criteria-rows.tex and results/criteria.csv.
"""
import pandas as pd
from generator_study_summary import portfolio, YEARS
from generator_study_tables import DATA, TABLE, row
from sector_stocks_table import MEASURES, errors, median_table, wins

# The label of each generator, its name in the stand-alone results, and its name and reversal flag in the portfolio results.
GENERATORS = [("Replay", "Replay", ("Replay", True)),
              ("Gaussian", "Gaussian GARCH, constant mean", ("GARCH", False)), ("Gaussian, reversal", "Gaussian GARCH, reversal term", ("GARCH", True)),
              ("Student", "Student-t GARCH, constant mean", ("t-GARCH", False)), ("Student, reversal", "Student-t GARCH, reversal term", ("t-GARCH", True))]
# The column of each measure in the portfolio results. The portfolio study did not save the KS distance.
PORTFOLIO = {"kurt": ("excess_kurtosis", "mean"), "signed_acf": ("signed", "median"), "acf": ("magnitude", "median"), "q05": ("q05", "median"),
             "equal_months": ("equal_months", "mean")}
TITLES = {"kurt": "Excess kurtosis", "signed_acf": "Autocorrelation of signed growth, $g_t$", "acf": "Autocorrelation of absolute growth, $|g_t|$",
          "q05": "Fifth percentile of 21-day log changes (percentage points)", "ks": "One-day distribution (KS distance)",
          "equal_months": "Blocks of nearly equal-sized moves (percentage points)"}


def portfolio_errors():
    """Errors of the 44-stock portfolio in training and in each later period. Replay errors are averaged over the 100 searches."""
    frame = portfolio()
    seeds = pd.read_csv(DATA / "replay-seed-statistics.csv", dtype={"fit": str, "window": str})
    rows = []
    for period in ["Training", *YEARS]:
        d = frame[frame.period == period]
        observed = d[d.model == "Observed"].iloc[0]
        for label, _, (model, reversal) in GENERATORS:
            for name, is_error, _, _ in MEASURES:
                if name not in PORTFOLIO:
                    continue
                column, average = PORTFOLIO[name]
                if model == "Replay":
                    s = seeds[(seeds.model == model) & (seeds.reversal == reversal) & (seeds.period == period)]
                    assert len(s) == 100
                    values = s[column]
                else:
                    markets = d[(d.model == model) & (d.reversal == reversal)]
                    values = pd.Series([markets[column].agg(average)])
                scale = 100 if name == "equal_months" else 1
                error = values if is_error else (values - observed[column]).abs()
                rows.append(("Portfolio", period, label, name, scale * values.mean(), scale * error.mean()))
    return pd.DataFrame(rows, columns=["asset", "period", "generator", "measure", "value", "error"])


if __name__ == "__main__":
    d = portfolio_errors()
    d.to_csv(DATA / "criteria.csv", index=False)
    d["later"] = d.period != "Training"
    market = d.groupby(["measure", "later", "generator"]).error.mean()
    # The portfolio errors must equal the average misses of the generator table.
    for label, miss in [("Replay", 2.19), ("Gaussian", 2.81), ("Gaussian, reversal", 2.08), ("Student", 2.29), ("Student, reversal", 1.89)]:
        assert round(market["q05", True, label], 2) == miss, (label, market["q05", True, label])

    single = errors()
    spy = single.xs("SPY", level="ticker").droplevel("sector")
    stocks = median_table(single)
    tickers = [t for t in dict.fromkeys(single.index.get_level_values("ticker")) if t != "SPY"]
    assert len(tickers) == 44
    counts = wins(single, tickers)
    lines = []
    for name, _, digits, _ in MEASURES:
        if lines:
            lines.append(r"\midrule")
        lines.append(rf"\multicolumn{{11}}{{l}}{{\emph{{{TITLES[name]}}}}} \\")
        cells = lambda value: [value(later, label, model) for later in (False, True) for label, model, _ in GENERATORS]
        lines.append(row("SPY", *cells(lambda later, label, model: f"{spy.loc[(later, model), name]:.{digits}f}")))
        lines.append(row("44 stocks, median", *cells(lambda later, label, model: f"{stocks.loc[(later, model), name]:.{digits}f}")))
        lines.append(row("Replay closer, of 44", *cells(lambda later, label, model: "---" if model == "Replay" else counts[later, model, name])))
        if name in PORTFOLIO:
            lines.append(row("Portfolio", *cells(lambda later, label, model: f"{market[name, later, label]:.{digits}f}")))
    top = [r" & \multicolumn{5}{c}{Training, 2016--2024} & \multicolumn{5}{c}{Later periods} \\", r"\cmidrule(lr){2-6}\cmidrule(lr){7-11}",
           r" & & \multicolumn{2}{c}{Gaussian GARCH} & \multicolumn{2}{c}{Student-$t$ GARCH} & & \multicolumn{2}{c}{Gaussian GARCH} & \multicolumn{2}{c}{Student-$t$ GARCH} \\",
           r"\cmidrule(lr){3-4}\cmidrule(lr){5-6}\cmidrule(lr){8-9}\cmidrule(lr){10-11}"]
    headers = ["Series", *["Replay", "constant", "reversal", "constant", "reversal"] * 2]
    body = [r"\begin{tabular}{lrrrrrrrrrr}\toprule", *top, row(*headers), r"\midrule", *lines, r"\bottomrule\end{tabular}"]
    (TABLE / "criteria-rows.tex").write_text("\n".join(body) + "\n")
    print("\n".join(lines))
