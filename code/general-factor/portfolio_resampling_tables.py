"""Summarize whole-market refits and the historical block-length sensitivity."""
import numpy as np
import pandas as pd

from validation_tables import DATA, group, row, write

WINDOWS = {"2025": "2025", "2026": "2026 through November 24"}
BASKET = [("signed1", r"Lag one, $g_t$", 3),
          ("magnitude1", r"Lag one, $|g_t|$", 3),
          ("signed", r"ACF error, $g_t$", 3),
          ("magnitude", r"ACF error, $|g_t|$", 3),
          ("excess_kurtosis", "Excess kurtosis", 2),
          ("joint", r"Daily joint losses (\%)", 2),
          ("q05", r"21-day fifth percentile (\%)", 2),
          ("below", r"Below training cutoff (\%)", 2)]


def refits_table(fixed):
    fits = pd.read_csv(DATA/"portfolio-refits.csv", dtype={"window": str})
    panel = pd.read_csv(DATA/"markets.csv", dtype={"window": str})
    rows = []
    for w, label in WINDOWS.items():
        if rows:
            rows.append(r"\midrule")
        rows.append(group(label, 8))
        current = fits[fits.window == w]
        assert current.refit.nunique() == 100 and set(current.block) == {21}
        assert not current.duplicated(["refit", "seed"]).any()
        assert (current.groupby("refit").seed.nunique() == 40).all()
        for key, title, digits in [("panel_joint", r"491 stocks, daily joint losses (\%)", 2), *BASKET]:
            if key == "panel_joint":
                source, col = panel, "joint"
            else:
                source, col = fixed, key
            original = source[source.window == w].groupby("model")[col]
            observed = original.get_group("Observed").item()
            values = original.get_group("General")
            groups = current.groupby("refit")[key]
            if key == "excess_kurtosis":
                point, per_fit = values.mean(), groups.mean()
            else:
                point, per_fit = values.median(), groups.median()
            assert np.isfinite(per_fit).all()
            lo, med, hi = per_fit.quantile([.1, .5, .9])
            rows.append(row(title, *[f"{v:.{digits}f}" for v in [observed, point, per_fit.min(), lo, med, hi, per_fit.max()]]))
    write("portfolio-refits", ["Measure", "Observed", "Fixed", "Min.", "10th pct.", "Median", "90th pct.", "Max."], rows)


def history_table(fixed):
    blocks = pd.read_csv(DATA/"portfolio-history-blocks.csv", dtype={"fit_window": str, "window": str})
    rows = []
    for w, label in WINDOWS.items():
        if rows:
            rows.append(r"\midrule")
        rows.append(group(label, 6))
        sample = blocks[(blocks.fit_window == "fixed") & (blocks.window == w)]
        for key, title, digits in BASKET:
            original = fixed[fixed.window == w].groupby("model")[key]
            observed = original.get_group("Observed").item()
            general = original.get_group("General")
            by_block = sample.groupby("block")[key]
            assert by_block.count().to_dict() == {10: 40, 21: 40, 42: 40}
            if key == "excess_kurtosis":
                values = [observed, general.mean(), *by_block.mean()]
            else:
                values = [observed, general.median(), *by_block.median()]
            rows.append(row(title, *[f"{v:.{digits}f}" for v in values]))
    write("portfolio-history", ["Measure", "Observed", "General", "10 days", "21 days", "42 days"], rows)


if __name__ == "__main__":
    fixed = pd.read_csv(DATA/"sector-portfolio-fixed.csv", dtype={"window": str})
    refits_table(fixed)
    history_table(fixed)
