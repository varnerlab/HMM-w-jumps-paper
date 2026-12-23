"""Build the 44-stock stress-test exhibits from market-level scores."""
import numpy as np
import pandas as pd

from stress_uncertainty import DRAWS, MODELS, ROLLING_MARKETS
from validation_tables import DATA, SPY_WINDOWS, TABLE, group, row, write

PORTFOLIO_MODELS = [*MODELS, ("History blocks", "Historical blocks")]
NAMES = [m for m, label in PORTFOLIO_MODELS]
HEADINGS = {"Training": "2016--2024 training", "2025": "2025", "2026": "2026 through November 24"}


def portfolio_scores(fit_window, blocks):
    fitted = pd.read_csv(DATA / f"sector-portfolio-{fit_window}.csv", dtype={"window": str})
    history = blocks[(blocks.fit_window == fit_window) & (blocks.block == 21)]
    assert set(history.window) == set(fitted.window)
    return pd.concat([fitted, history.assign(model="History blocks")], ignore_index=True)


def loss_distribution(period, count):
    observed = period.loc[period.model == "Observed", "q05"].item()
    summary = {}
    for model in NAMES[1:]:
        markets = period[period.model == model]
        assert len(markets) == markets.seed.nunique() == count
        losses = markets.q05
        assert np.isfinite(losses).all() and np.isfinite(observed)
        low, high = losses.quantile([0.1, 0.9])
        summary[model] = (low, high, int((losses < observed).sum()))
    return summary


def main_table(fixed):
    horizon, = fixed.holding_days.unique()
    rows = [r"\begin{tabular}{@{}lrrrrrrrr@{}}\toprule",
            row("", "", r"\multicolumn{3}{c}{Factor models}", r"\multicolumn{3}{c}{Copulas}", ""),
            r"\cmidrule(lr){3-5}\cmidrule(lr){6-8}",
            row("Measure", "Observed", r"\shortstack{Index\\resampled}", r"\shortstack{Index\\modeled}",
                "General", "Gaussian", "Student-$t$", "Vine", r"\shortstack{Historical\\blocks}")]
    measures = [("Within-sector correlation error","within_error",3),
                ("Across-sector correlation error","across_error",3),
                (r"Portfolio lag one, $g_t$","signed1",3), (r"Portfolio lag one, $|g_t|$","magnitude1",3),
                (r"Portfolio ACF error, $g_t$","signed",3), (r"Portfolio ACF error, $|g_t|$","magnitude",3),
                ("Portfolio excess kurtosis","excess_kurtosis",2), (r"Joint stock losses (\%)","joint",2),
                (rf"{horizon}-day portfolio 5th pct. (\%)","q05",2), (r"Below training cutoff (\%)","below",2)]
    for w in SPY_WINDOWS:
        rows.extend([r"\midrule",group(HEADINGS[w],9)])
        scores = fixed[fixed.window==w].groupby("model")
        assert set(scores.groups)==set(NAMES)
        for name, draws in scores:
            assert len(draws)==draws.seed.nunique()==(1 if name=="Observed" else 40)
        for label,key,digits in measures:
            values = scores[key].mean() if key=="excess_kurtosis" else scores[key].median()
            cells = ["---" if name=="Observed" and key in ("within_error","across_error","signed","magnitude")
                     else f"{values[name]:.{digits}f}" for name in NAMES]
            rows.append(row(label,*cells))
            if key == "q05":
                distribution = loss_distribution(fixed[fixed.window == w], 40)
                for i, title in enumerate(["Across markets, 10th pct.", "Across markets, 90th pct.",
                                           "Markets below observed (of 40)"]):
                    cells = [f"{distribution[m][i]:.2f}" if i < 2 else str(distribution[m][i])
                             for m in NAMES[1:]]
                    rows.append(row(title, "---", *cells))
    rows.append(r"\bottomrule\end{tabular}")
    (TABLE/"sector-portfolio-rows.tex").write_text("\n".join(rows)+"\n")


def basket_intervals(fixed):
    daily = pd.read_csv(DATA/"sector-portfolio-daily.csv",dtype={"window":str})
    observed = fixed[fixed.model=="Observed"].set_index("window")
    rows = []
    for i,w in enumerate(SPY_WINDOWS):
        path = daily[daily.window==w].sort_values("day").log_growth
        horizon = int(observed.loc[w,"holding_days"])
        changes = (100*path).rolling(horizon).sum().to_numpy()
        cutoff = observed.loc[w,"cutoff"]
        def scores(values):
            values = values[np.isfinite(values)]
            return np.quantile(values,.05), 100*np.mean(values<cutoff)
        q05, frequency = scores(changes)
        np.testing.assert_allclose([q05,frequency],observed.loc[w,["q05","below"]].to_numpy(float))
        rng = np.random.default_rng(44100+i)
        sample = []
        for _ in range(DRAWS):
            starts = rng.integers(len(changes), size=(len(changes)+19)//20)
            indices = ((starts[:, None] + np.arange(20)) % len(changes)).ravel()[:len(changes)]
            sample.append(scores(changes[indices]))
        low, high = np.quantile(sample,[.025,.975],axis=0)
        rows.append(dict(window=w,holding_days=horizon,windows=np.isfinite(changes).sum(),breaches=(changes<cutoff).sum(),
                         q05=q05,q05_low=low[0],q05_high=high[0],below=frequency,
                         below_low=low[1],below_high=high[1]))
    intervals = pd.DataFrame(rows)
    intervals.to_csv(DATA/"sector-portfolio-intervals.csv",index=False)
    return intervals


def sector_table(intervals):
    sleeve = pd.read_csv(DATA/"sector-portfolio-sleeves.csv",dtype={"window":str})
    holdings = pd.read_csv(DATA/"sector-portfolio-holdings.csv")
    assert holdings.ticker.nunique()==44 and holdings.sector.nunique()==11
    values = sleeve.groupby(["sector","window","model"]).q05.median()
    rows = [r"\begin{tabular}{@{}llrrrr@{}}\toprule",
            row("", "", r"\multicolumn{2}{c}{2025}",r"\multicolumn{2}{c}{2026 to Nov.\ 24}"),
            r"\cmidrule(lr){3-4}\cmidrule(lr){5-6}",
            row("Sector","Stocks","Obs.","General","Obs.","General"),r"\midrule"]
    for sector,members in holdings.groupby("sector",sort=True):
        assert len(members)==4
        cells = [f"{values[sector,w,m]:.2f}" for w in ["2025","2026"] for m in ["Observed","General"]]
        rows.append(row(sector,", ".join(members.ticker),*cells))
    rows.append(r"\bottomrule\end{tabular}")
    (TABLE/"sector-sleeves-rows.tex").write_text("\n".join(rows)+"\n")
    rows = []
    for d in intervals.itertuples():
        rows.append(row(HEADINGS[d.window],f"{d.q05:.2f}",f"{d.q05_low:.2f} to {d.q05_high:.2f}",
                        f"{d.below:.2f}",f"{d.below_low:.2f} to {d.below_high:.2f}"))
    write("sector-intervals",["Period","5th pct.","95\\% interval","Below cutoff","95\\% interval"],rows)


def roster_table(fixed):
    paths = pd.read_csv(DATA/"sector-portfolio-roster-scores.csv", dtype={"window":str})
    keys = ["window","model","seed"]
    primary = paths[paths.roster==0].set_index(keys).sort_index()
    reference = fixed.set_index(keys).loc[primary.index]
    np.testing.assert_allclose(primary.q05,reference.q05,atol=1e-10)
    scores = paths[paths.roster>0].groupby(["window","roster","model"]).q05.median().unstack()
    rows = []
    for window in ("2025","2026"):
        periods = scores.loc[window]
        assert len(periods)==20
        rows.append(group(HEADINGS[window],5))
        for model,label in MODELS[1:4]:
            gap = periods.Observed - periods[model]
            rows.append(row(label, f"{gap.median():.2f}", f"{gap.quantile(.1):.2f}",
                            f"{gap.quantile(.9):.2f}", f"{(gap>0).sum()}/20"))
    write("sector-roster",["Factor model","Median gap","10th pct.","90th pct.","Larger loss"],rows)


def rolling_table(blocks):
    years = [str(y) for y in range(2021,2026)]
    scores = pd.concat([portfolio_scores(y, blocks) for y in years])
    horizon, = scores.holding_days.unique()
    rows = []
    for label,key,digits in [("Within-sector correlation error","within_error",3),
                             ("Across-sector correlation error","across_error",3),
                             (rf"Fifth percentile of {horizon}-day portfolio log changes (\%)","q05",2)]:
        if rows:
            rows.append(r"\midrule")
        rows.append(group(label,6))
        for name,display in PORTFOLIO_MODELS:
            if name=="Observed" and key!="q05":
                continue
            sample = scores[scores.model==name].groupby("window")
            assert set(sample.groups)==set(years)
            assert (sample.seed.nunique()==(1 if name=="Observed" else ROLLING_MARKETS)).all()
            rows.append(row(display,*[f"{v:.{digits}f}" for v in sample[key].median()]))
    distributions = {year: loss_distribution(period, ROLLING_MARKETS) for year, period in scores.groupby("window")}
    rows.extend([r"\midrule", group(r"Middle 80\% of simulated fifth percentiles (\%)", 6)])
    for model, display in PORTFOLIO_MODELS[1:]:
        cells = []
        for year in years:
            low, high, _ = distributions[year][model]
            cells.append(f"$[{low:.2f},{high:.2f}]$")
        rows.append(row(display, *cells))
    rows.extend([r"\midrule", group(f"Markets with fifth percentile below observed (of {ROLLING_MARKETS:,})", 6)])
    for model, display in PORTFOLIO_MODELS[1:]:
        rows.append(row(display, *[str(distributions[y][model][2]) for y in years]))
    write("sector-rolling",["44-stock series",*years],rows)


if __name__ == "__main__":
    blocks = pd.read_csv(DATA/"portfolio-history-blocks.csv", dtype={"fit_window": str, "window": str})
    fixed = portfolio_scores("fixed", blocks)
    main_table(fixed)
    sector_table(basket_intervals(fixed))
    roster_table(fixed)
    rolling_table(blocks)
