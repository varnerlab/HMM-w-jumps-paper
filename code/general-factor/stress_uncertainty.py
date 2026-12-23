"""Uncertainty in observed four-asset losses and paired full-panel model errors."""
import numpy as np
import pandas as pd
from validation_tables import DATA, SPY_WINDOWS, group, row, write

DRAWS = 2000
ROLLING_MARKETS = 1000  # ROLLING_REPLICATIONS in rolling.jl
MODELS = [("Observed", "Observed"), ("Single index", "Index, resampled"),
          ("Market", "Index, modeled"), ("General", "General factors"),
          ("Gaussian copula", "Gaussian copula"), ("Student-t copula", "Student-$t$ copula"),
          ("Vine copula", "Vine copula")]


def holding_period_log_changes(g, horizon):
    daily = np.log(np.exp(g / 252).mean(axis=1))
    # Attach each realized holding period to its last day, retaining its original history.
    return pd.Series(100 * daily).rolling(horizon).sum().to_numpy()


def observed_scores(g, changes, cutoff):
    breaches = (g < np.quantile(g, .05, axis=0)).sum(axis=1)
    joint = 100 * np.mean(breaches * (breaches-1)) / 12
    changes = changes[np.isfinite(changes)]
    return [joint, np.quantile(changes, .05), 100 * np.mean(changes < cutoff)]


def bootstrap_observed():
    daily = pd.read_csv(DATA/"four-asset-daily.csv")
    saved = pd.read_csv(DATA/"four-asset.csv").query("model == 'Observed'").set_index("window")
    cols = ["joint", "stress_q05", "stress_rate"]
    records = []
    for wi, window in enumerate(SPY_WINDOWS):
        frame = daily[daily.window == window].sort_values("day")
        g = frame[["SPY", "NVDA", "JNJ", "JPM"]].to_numpy()
        horizon = int(saved.loc[window,"holding_days"])
        changes = holding_period_log_changes(g, horizon)
        if window == "Training":
            cutoff = np.nanquantile(changes, .05)
        values = observed_scores(g, changes, cutoff)
        np.testing.assert_allclose(values, saved.loc[window,cols].to_numpy(float), atol=1e-10)
        for block in (10, 20, 40):
            rng = np.random.default_rng(39000 + 100*wi + block)
            scores = []
            for _ in range(DRAWS):
                starts = rng.integers(len(g), size=(len(g)+block-1)//block)
                indices = ((starts[:,None] + np.arange(block)) % len(g)).ravel()[:len(g)]
                scores.append(observed_scores(g[indices], changes[indices], cutoff))
            lower, upper = np.quantile(scores, [.025, .975], axis=0)
            for metric, value, lo, hi in zip(cols, values, lower, upper):
                records.append(dict(window=window, holding_days=horizon, block=block, metric=metric, value=value, low=lo, high=hi))
    frame = pd.DataFrame(records)
    frame.to_csv(DATA/"observed-block-intervals.csv", index=False)
    return frame


def paired_errors():
    frame = pd.read_csv(DATA/"index-comparison.csv")
    samples = []
    for wi, window in enumerate(SPY_WINDOWS):
        matched = frame[frame.window==window].pivot(index="seed", columns="model", values="pair_error")
        assert len(matched) == 40 and matched.notna().all().all()
        diff = (matched["General"] - matched["Market"]).to_numpy()
        rng = np.random.default_rng(41000+wi)
        draws = rng.choice(diff, (DRAWS, len(diff)), replace=True)
        lo, hi = np.quantile(np.median(draws, axis=1), [.025,.975])
        samples.append(dict(window=window, value=np.median(diff), low=lo, high=hi))
    frame = pd.DataFrame(samples)
    frame.to_csv(DATA/"paired-factor-intervals.csv", index=False)
    return frame


def interval_row(label, score, digits):
    return row(label, *[f"{x:.{digits}f}" for x in (score.value, score.low, score.high)])


def interval_table(observed, paired):
    horizon, = observed.holding_days.unique()
    panel = pd.read_csv(DATA/"observed-panel-intervals.csv", dtype={"window":str})
    rows = []
    for window in SPY_WINDOWS:
        title = {"Training":"2016--2024", "2026":"2026 through November 24"}.get(window, window)
        if rows:
            rows.append(r"\midrule")
        rows.append(group(title,4))
        scores = observed[(observed.block == 20) & (observed.window == window)].set_index("metric")
        for metric, label in [("joint", r"Daily joint losses (\%)"), ("stress_q05", rf"{horizon}-day fifth percentile (\%)"),
                              ("stress_rate", rf"{horizon}-day changes below training cutoff (\%)")]:
            rows.append(interval_row(label, scores.loc[metric], 2))
        if window != "Training":
            sectors = panel[(panel.block == 20) & (panel.window == window)].set_index("metric")
            for metric, label in [("within", "491 stocks, within-sector correlation"),
                                  ("across", "491 stocks, across-sector correlation"),
                                  ("joint", r"491 stocks, daily joint losses (\%)")]:
                rows.append(interval_row(label, sectors.loc[metric], 2 if metric=="joint" else 3))
        rows.append(interval_row("Paired difference in stock correlation error", paired.set_index("window").loc[window], 3))
    write("uncertainty", ["Measure","Estimate","2.5th pct.","97.5th pct."], rows)


def rolling_table():
    frame = pd.read_csv(DATA/"rolling-four-asset.csv")
    horizon, = frame.holding_days.unique()
    rows = []
    for key, heading in [("pair_error","Mean absolute correlation error over six pairs"),
                         ("stress_q05",rf"Fifth percentile of {horizon}-day portfolio log changes (\%)")]:
        if rows:
            rows.append(r"\midrule")
        rows.append(group(heading,6))
        for model, label in MODELS:
            if key=="pair_error" and model=="Observed":
                continue
            draws = frame[frame.model==model].groupby("year_test")
            assert (draws.size() == (1 if model=="Observed" else ROLLING_MARKETS)).all()
            rows.append(row(label, *[f"{x:.{3 if key=='pair_error' else 2}f}" for x in draws[key].median()]))
    write("rolling", ["Four-asset series","2021","2022","2023","2024","2025"], rows)


if __name__ == "__main__":
    interval_table(bootstrap_observed(), paired_errors())
    rolling_table()
