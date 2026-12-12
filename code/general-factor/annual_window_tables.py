"""Build the annual-window comparisons and the separate 2026 sensitivity table."""
import numpy as np
import pandas as pd

from validation_tables import DATA, TABLE, group, row, write


def annual_tables(markets):
    daily = [r"\begin{tabular}{lrrrrrrrr}\toprule",
             row("", r"\multicolumn{3}{c}{Median across stocks}", r"\multicolumn{5}{c}{44-stock portfolio}"),
             r"\cmidrule(lr){2-4}\cmidrule(lr){5-9}",
             row("History", r"$\rho_g$", r"$\rho_{|g|}$", "Ex. kurt.",
                 r"$\rho_g$", r"$\rho_{|g|}$", "Ex. kurt.", r"Error $g$", r"Error $|g|$")]
    risk = []
    summaries = []
    daily_metrics = ["stock_signed", "stock_magnitude", "stock_kurt", "basket_signed",
                     "basket_magnitude", "basket_kurt", "signed_error", "magnitude_error"]
    metrics = daily_metrics + ["joint_pct", "q05_pct", "holding_w1"]
    for year, sample in markets.groupby("test_year"):
        daily.extend([r"\midrule", group(str(year), 9)])
        risk.append(group(f"{year} ({sample.stocks.iloc[0]} stocks)", 6))
        observed = sample[sample.window == "Observed"].iloc[0]
        for window, paths in sample.groupby("window", sort=False):
            med = paths[metrics].median()
            values = [f"{med[k]:.2f}" if "kurt" in k else f"{med[k]:.3f}" for k in daily_metrics]
            is_data = window == "Observed"
            if is_data:
                values[-2:] = ["---", "---"]
            daily.append(row(window, *values))
            def central(key):
                lo, hi = paths[key].quantile([.1, .9])
                return "---" if is_data else f"[{lo:.2f}, {hi:.2f}]"
            risk.append(row(window, f"{med.joint_pct:.2f}", central("joint_pct"), f"{med.q05_pct:.2f}",
                            central("q05_pct"), "---" if is_data else f"{med.holding_w1:.2f}"))
            for key in metrics:
                v = paths[key]
                summaries.append(dict(year=year, window=window, metric=key, histories=len(v),
                                      observed=observed[key], median=v.median(), q10=None if is_data else v.quantile(.1),
                                      q90=None if is_data else v.quantile(.9),
                                      count_below=None if is_data else (v < observed[key]).sum()))
        expanding = sample[sample.window == "Expanding"].set_index("seed").sort_index()
        recent = sample[sample.window == "Five-year"].set_index("seed").sort_index()
        assert expanding.index.equals(recent.index) and len(recent) == recent.index.nunique() == 200
        draws = np.random.default_rng(year).integers(0, len(recent), size=(10000, len(recent)))
        cells = ["Five-year minus expanding"]
        for key in ["joint_pct", "q05_pct", "holding_w1"]:
            x, y = expanding[key].to_numpy(), recent[key].to_numpy()
            cells.append(f"{np.median(y)-np.median(x):+.2f}")
            if key != "holding_w1":
                delta = np.median(y[draws], axis=1) - np.median(x[draws], axis=1)
                lo, hi = np.quantile(delta, [.025, .975])
                cells.append(f"[{lo:+.2f}, {hi:+.2f}]")
        risk.extend([row(*cells), r"\midrule"])
    daily.append(r"\bottomrule\end{tabular}")
    (TABLE/"annual-daily-rows.tex").write_text("\n".join(daily)+"\n")
    write("annual-risk", ["History", "Joint losses", "Interval", "21-day 5th pct.",
                          "Interval", r"$W_1$"], risk[:-1])
    pd.DataFrame(summaries).to_csv(DATA/"annual-window-summary.csv", index=False)


def refresh_table():
    scores = pd.read_csv(DATA/"portfolio-refresh-summary.csv").set_index(["window","model"])
    full = [("2016--2024", "Expanding", "Frozen"), ("2016--2025", "Expanding", "Full update"),
            ("2020--2024", "Five-year", "Frozen"), ("2020--2025", "Window control", "2020-25"),
            ("2021--2024", "Window control", "2021-24"), ("2021--2025", "Five-year", "Full update")]
    rows = [group("Full fits by training period", 4)]
    obs = scores.loc[("Observed", "Observed"), "median_joint_pct"]
    rows.append(row("Observed in 2026", f"{obs:.2f}", "---", "---"))
    for label, window, model in full:
        fit = scores.loc[(window, model)]
        rows.append(row(label, f"{fit.median_joint_pct:.2f}", f"{fit.q10_joint_pct:.2f}", f"{fit.q90_joint_pct:.2f}"))
    rows.extend([r"\midrule", group("Partial updates from 2020--2024 to 2021--2025", 4)])
    for model, label in [("Transitions only","State transitions"), ("Emissions only","Emissions"),
                         ("Transitions and emissions","State transitions and emissions"),
                         ("Stock exposures only","Stock exposures"), ("Common factor covariance only","Common factor mean and covariance"),
                         ("Factor map only","Stock exposures and common factor moments")]:
        fit = scores.loc[("Five-year", model)]
        rows.append(row(label, f"{fit.median_joint_pct:.2f}", f"{fit.q10_joint_pct:.2f}", f"{fit.q90_joint_pct:.2f}"))
    write("refresh-joint", ["History or component updated", "Median", "10th pct.", "90th pct."], rows)


if __name__ == "__main__":
    annual_tables(pd.read_csv(DATA/"annual-window-markets.csv"))
    refresh_table()
