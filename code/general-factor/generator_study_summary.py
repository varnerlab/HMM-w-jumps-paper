"""Print the generator comparison on the 44-stock portfolio, the 491-stock panel and the half-year correlations."""
from pathlib import Path
import numpy as np
import pandas as pd

DATA = Path(__file__).resolve().parent / "results"
FITS = ["fixed", *map(str, range(2021, 2026))]
YEARS = ["2021", "2022", "2023", "2024", "2025", "2026"]
SPECIFICATIONS = ["Market", "Sector-raw", "Sectors", "Economic", "Unmixed", "General"]


def label(frame):
    frame["name"] = frame.model + np.where(frame.reversal, " + reversal", "")
    return frame


def portfolio():
    files = [DATA/f"{study}-study-portfolio-{fit}.csv" for study in ("generator", "continuous") for fit in FITS]
    frame = label(pd.concat([pd.read_csv(f, dtype={"fit": str, "window": str}) for f in files if f.exists()]))
    # The year 2025 has two fits. The rolling comparison uses the one on the preceding five years.
    frame["period"] = np.where((frame.fit == "fixed") & (frame.window == "2025"), "2025 (2016-24 fit)", frame.window)
    return frame


def loss_table(frame):
    observed = frame[frame.model == "Observed"].set_index("period").q05
    simulated = frame[frame.model != "Observed"]
    rng = np.random.default_rng(11)
    rows = []
    for name, d in simulated.groupby("name", sort=False):
        draws = {y: d[d.period == y].q05.to_numpy() for y in YEARS}
        gap = {y: np.median(x) - observed[y] for y, x in draws.items()}
        repeats = [np.mean([abs(np.median(rng.choice(x, len(x))) - observed[y]) for y, x in draws.items()]) for _ in range(400)]
        inside = sum(np.quantile(x, .1) <= observed[y] <= np.quantile(x, .9) for y, x in draws.items())
        rows.append(dict(name=name, **{y: np.median(x) for y, x in draws.items()}, miss=np.mean(np.abs(list(gap.values()))),
                         low=np.quantile(repeats, .025), high=np.quantile(repeats, .975), too_deep=np.mean(list(gap.values())),
                         inside=inside, worse_2022=np.mean(draws["2022"] < observed["2022"]),
                         training=np.median(d[d.period == "Training"].q05), long_2025=np.median(d[d.period == "2025 (2016-24 fit)"].q05)))
    print("Observed", observed.round(2).to_dict())
    print(pd.DataFrame(rows).set_index("name").round(2).to_string())


def shape_table(frame, periods, title):
    columns = ["excess_kurtosis", "signed1", "magnitude1", "signed", "magnitude", "volatility", "within_error", "across_error",
               "joint", "vr21", "vr63", "calm", "typical", "rough"]
    medians = frame[frame.period.isin(periods)].groupby(["name", "period"], sort=False)[columns].median()
    kurt = frame[frame.period.isin(periods)].groupby(["name", "period"], sort=False).excess_kurtosis.mean()
    medians["excess_kurtosis"] = kurt
    print("\n" + title)
    print(medians.groupby("name", sort=False).mean().round(3).to_string())


def panel():
    frame = label(pd.read_csv(DATA/"generator-study-panel.csv", dtype={"window": str}))
    columns = ["pair_error", "panel_joint", "stock_kurt", "stock_signed1", "stock_magnitude1", "stock_magnitude_error"]
    print("\n491 stocks")
    print(frame.groupby(["window", "name"], sort=False)[columns].median().round(3).to_string())


def blocks():
    frame = label(pd.read_csv(DATA/"correlation-blocks.csv"))
    observed = frame[frame.model == "Observed"].iloc[0]
    print("\nHalf-year mean correlations, observed spread", round(observed.spread, 3), "lowest", round(observed.lowest, 3),
          "highest", round(observed.highest, 3), "with SPY volatility", round(observed.with_volatility, 2))
    table = frame[frame.model != "Observed"].groupby("name", sort=False).agg(
        full=("full", "median"), spread=("spread", "median"), low=("spread", lambda s: s.quantile(.1)), high=("spread", lambda s: s.quantile(.9)),
        lowest=("lowest", "median"), highest=("highest", "median"), with_volatility=("with_volatility", "median"))
    print(table.round(3).to_string())


def specifications():
    for generator in ("original", "replay", "imperfect"):
        def read(kind):
            return pd.concat([pd.read_csv(DATA/f"specs-{generator}-{s}-{kind}.csv", dtype={"window": str}) for s in SPECIFICATIONS])
        markets, averages, stocks = read("markets"), read("averages"), read("stocks")
        keys = ["window", "model"]
        table = markets.groupby(keys)[["pair_error", "within", "across", "volatility", "joint", "stock_kurt", "stock_acf"]].median()
        table = table.join(averages.set_index(keys)).join(stocks.groupby(keys).agg(ks=("ks", "median"), ratio=("variance_ratio", "median")))
        print("\nSpecifications,", generator)
        print(table.round(3).to_string())


if __name__ == "__main__":
    pd.set_option("display.width", 250)
    results = portfolio()
    loss_table(results)
    shape_table(results, ["Training"], "Training portfolio")
    shape_table(results, YEARS, "Average over the six later periods")
    panel()
    blocks()
    specifications()
