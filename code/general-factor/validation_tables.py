"""Tabulate the direct comparisons on the practicum panel, including Gaussian and Student-t GARCH benchmarks."""
from pathlib import Path

import numpy as np
import pandas as pd
from replay_results import means
from scipy.stats import chi2, jarque_bera, kurtosis, laplace, norm, skew
from scipy.optimize import minimize
from scipy.signal import lfilter
from scipy.special import gammaln

ROOT = Path(__file__).resolve().parent
DATA = ROOT / "results"
TABLE = ROOT.parents[1] / "arxiv-paper" / "sections" / "general-factor"
WINDOWS = ["Training", "2025"]
SPY_WINDOWS = [*WINDOWS, "2026"]
ANNUAL_RATE_PER_DAILY_PERCENT = 252 / 100
SINGLE_ASSET_PATHS = 100
SINGLE_ASSET_SEEDS = range(15661, 15661 + SINGLE_ASSET_PATHS)


def spy_daily():
    return pd.concat([pd.read_csv(DATA/name, dtype={"window": str})
                      for name in ("spy-daily.csv", "spy-2026-daily.csv")], ignore_index=True)


def garch_fit(daily_percent, student=False):
    """Fit a constant-mean GARCH(1,1) with unit-variance innovations."""
    def likelihood(params):
        mu, omega, alpha, beta = params[:4]
        innovation = daily_percent - mu
        history = omega + alpha * innovation[:-1] ** 2
        variance = np.r_[daily_percent.var(), lfilter([1], [1, -beta], history, zi=[beta * daily_percent.var()])[0]]
        if student:
            nu = params[4]
            normalizer = gammaln(nu/2) - gammaln((nu+1)/2) + .5*np.log(np.pi*(nu-2))
            tail = (nu+1) * np.log1p(innovation**2 / ((nu-2)*variance))
            return len(daily_percent)*normalizer + .5*np.sum(np.log(variance) + tail)
        return .5 * np.sum(np.log(variance) + innovation ** 2 / variance)

    stationary = {"type": "ineq", "fun": lambda x: .99999 - x[2] - x[3]}
    fits = []
    for a, b, df in [(.05, .92, 5), (.1, .8, 9), (.15, .83, 16)]:
        start = [daily_percent.mean(), daily_percent.var() * (1-a-b), a, b]
        bounds = [(None, None), (1e-8, None), (0, .99999), (0, .99999)]
        if student:
            start.append(df)
            bounds.append((2.05, 200))
        fit = minimize(likelihood, start, method="SLSQP", constraints=[stationary],
                       bounds=bounds,
                       options={"maxiter": 500, "ftol": 1e-9})
        if fit.success and np.isfinite(fit.fun) and stationary["fun"](fit.x) >= -1e-8:
            fits.append(fit)
    if not fits:
        raise RuntimeError("No stationary GARCH fit converged")
    return min(fits, key=lambda f: f.fun).x


def acf(x):
    return lag_correlations(np.abs(x))


def lag_correlations(x):
    return np.array([np.corrcoef(x[:-k], x[k:])[0, 1] for k in range(1, 26)])


def path_score(g, observed, observed_acf, observed_signed, window, model, seed):
    ordered = np.sort(g)
    union = np.union1d(ordered, observed)
    gap = np.searchsorted(ordered, union, side="right") - np.searchsorted(observed, union, side="right")
    centered = g - g.mean()
    return dict(ticker="SPY", window=window, model=model, states=0, seed=seed,
                ks=np.abs(gap).max()/len(g), w1=np.abs(ordered-observed).mean(),
                acf=np.abs(acf(g)-observed_acf).mean(),
                signed_acf=np.abs(lag_correlations(g)-observed_signed).mean(),
                kurt=np.mean(centered**4)/np.mean(centered**2)**2-3)


def garch_scores():
    prices = spy_daily()
    training = prices[prices.window == "Training"].daily_percent.to_numpy()
    rows = []
    for model, student, file in [("GARCH", False, "garch-fit.csv"), ("t-GARCH", True, "garch-t-fit.csv")]:
        params = garch_fit(training, student)
        mu, omega, alpha, beta = params[:4]
        labels = ["mu", "omega", "alpha", "beta", "nu"][:len(params)]
        pd.DataFrame([dict(zip(labels, params))]).to_csv(DATA/file, index=False)
        for window in SPY_WINDOWS:
            y = prices.loc[prices.window == window, "daily_percent"].to_numpy()
            observed, observed_acf, observed_signed = np.sort(y), acf(y), lag_correlations(y)
            for seed in SINGLE_ASSET_SEEDS:
                rng = np.random.default_rng(seed)
                variance = omega / (1 - alpha - beta)
                innovation = np.empty(len(y) + 1000)
                if student:
                    nu = params[4]
                    z = rng.standard_t(nu, len(innovation)) * np.sqrt((nu-2)/nu)
                else:
                    z = rng.standard_normal(len(innovation))
                for day, shock in enumerate(z):
                    innovation[day] = np.sqrt(variance) * shock
                    variance = omega + alpha * innovation[day]**2 + beta * variance
                g = mu + innovation[1000:]
                rows.append(path_score(g, observed, observed_acf, observed_signed, window, model, seed))
                if not student:
                    rng = np.random.default_rng(seed)
                    location = np.median(training)
                    draws = rng.laplace(location, np.mean(np.abs(training-location)), len(y))
                    rows.append(path_score(draws, observed, observed_acf, observed_signed, window, "Laplace iid", seed))
    frame = pd.DataFrame(rows)
    frame.to_csv(DATA/"parametric-validation.csv", index=False)
    return frame


def row(*cells):
    return " & ".join(str(c) for c in cells) + r" \\"


def group(name, columns):
    return rf"\multicolumn{{{columns}}}{{l}}{{\emph{{{name}}}}} \\"


def write(name, headers, rows):
    spec = "l" + "r" * (len(headers)-1)
    entries = [rf"\begin{{tabular}}{{{spec}}}\toprule",row(*headers),r"\midrule",*rows,r"\bottomrule\end{tabular}"]
    (TABLE/f"{name}-rows.tex").write_text("\n".join(entries)+"\n")


def interval(s, digits):
    return f"{s.quantile(.1):.{digits}f} to {s.quantile(.9):.{digits}f}"


def panels(windows, count, render):
    rows = []
    for w in windows:
        if rows:
            rows.append(r"\midrule")
        rows += [group("2016--2024" if w=="Training" else w,count), *render(w)]
    return rows


def spy_description():
    daily = spy_daily()
    samples = [daily.loc[daily.window.eq(w), "daily_percent"].to_numpy() for w in SPY_WINDOWS]
    train = samples[0]
    center = np.median(train)
    laws = [norm(loc=train.mean(),scale=train.std(ddof=0)),
            laplace(loc=center,scale=np.abs(train-center).mean())]
    rows = []
    def values(label, observed, fitted, digits):
        rows.append(row(label, *[f"{x:.{digits}f}" for x in [*observed, *fitted]]))
    values(r"Mean growth rate (yr$^{-1}$)", [x.mean()*ANNUAL_RATE_PER_DAILY_PERCENT for x in samples],
           [f.mean()*ANNUAL_RATE_PER_DAILY_PERCENT for f in laws], 3)
    values(r"Annualized volatility (\%)", [x.std(ddof=1)*np.sqrt(252) for x in samples],
           [f.std()*np.sqrt(252) for f in laws], 2)
    values("Skewness", [skew(x) for x in samples], [0,0], 2)
    values("Excess kurtosis", [kurtosis(x) for x in samples], [0,3], 2)
    values(r"1st percentile (yr$^{-1}$)", [np.quantile(x,.01)*ANNUAL_RATE_PER_DAILY_PERCENT for x in samples],
           [f.ppf(.01)*ANNUAL_RATE_PER_DAILY_PERCENT for f in laws], 2)
    values(r"Lag-one correlation of $g_t$", [lag_correlations(x)[0] for x in samples], [0,0], 3)
    values(r"Lag-one correlation of $|g_t|$", [acf(x)[0] for x in samples], [0,0], 3)
    def ljung_box(x):
        a = x-x.mean()
        k = np.arange(1,21)
        corr = np.array([a[:-j] @ a[j:] for j in k])/(a@a)
        stat = len(x)*(len(x)+2)*sum(corr**2/(len(x)-k))
        return stat, chi2.sf(stat,20)
    rows.append(r"\midrule")
    for label, tests in [("Jarque--Bera", [jarque_bera(x) for x in samples]),
                         (r"Ljung--Box, $g_t$", [ljung_box(x) for x in samples]),
                         (r"Ljung--Box, $|g_t|$", [ljung_box(np.abs(x)) for x in samples])]:
        cells = []
        for stat,prob in tests:
            pv = r"$<$0.001" if prob<.001 else f"{prob:.3f}"
            cells.append(f"{stat:,.1f} ({pv})")
        rows.append(row(label, *cells, "---", "---"))
    write("observed",["Statistic","2016--2024","2025","2026","Gaussian","Laplace"],rows)


def spy_comparison(single, direct):
    models = [("Resample","Resamp."),("Gaussian iid","Gaussian"),("Laplace iid","Laplace"),
              ("GARCH",r"\shortstack{GARCH\\Gaussian}"),("t-GARCH",r"\shortstack{GARCH\\Student-$t$}"),("GRU","GRU"),("Semi-Markov",r"\shortstack{Semi-\\Markov}"),
              ("Ordinary","HMM-NJ"),("Unconditional","HMM-WJ"),("Replay and reversal",r"\shortstack{HMM\\replay}")]
    replay = means(DATA, "single")
    periods = ["2016--2024 training (2,263 days)", "2025 (249 days)", "2026 through November 24 (225 days)"]
    rows = []
    for w, period in zip(SPY_WINDOWS,periods):
        if rows:
            rows.append(r"\midrule")
        rows.append(group(period,1+len(models)))
        observed, = direct.loc[(direct.window==w)&(direct.model=="Observed"), "kurt"]
        rows.append(row("SPY excess kurtosis", rf"\multicolumn{{{len(models)}}}{{c}}{{{observed:.2f}}}"))
        columns = []
        for name, _ in models:
            if name in ("Ordinary","Unconditional"):
                data = direct[(direct.window==w)&(direct.model==name)]
                assert data.candidate.max()==SINGLE_ASSET_PATHS
                if name=="Ordinary":
                    assert data.forced.eq(0).all()
            elif name=="Replay and reversal":
                values = replay.loc["SPY", w, name]
                columns.append([f"{values['kurt']:.2f}", f"{values.signed_acf:.3f}", f"{values.acf:.3f}",
                                f"{values.acf10:.3f}", f"{values.acf90:.3f}", f"{values.w1:.3f}", f"{values.ks:.3f}"])
                continue
            else:
                data = single[(single.ticker=="SPY")&(single.window==w)&(single.model==name)]
            assert len(data)==SINGLE_ASSET_PATHS and data.seed.is_unique
            columns.append([f"{data['kurt'].mean():.2f}",f"{data.signed_acf.median():.3f}",f"{data.acf.median():.3f}",
                            f"{data.acf.quantile(.1):.3f}",f"{data.acf.quantile(.9):.3f}",
                            f"{ANNUAL_RATE_PER_DAILY_PERCENT*data.w1.median():.3f}",f"{data.ks.median():.3f}"])
        for name, cells in zip(["Mean excess kurtosis",r"ACF error, $g_t$",r"ACF error, $|g_t|$","~~10th percentile",
                                "~~90th percentile",r"Wasserstein (yr$^{-1}$)","KS distance"],zip(*columns)):
            rows.append(row(name,*cells))
    write("benchmarks", ["Measure",*[label for _,label in models]], rows)




FACTOR_MODELS = [
    ("Single index", r"\shortstack[r]{Single index\\(resampled)}"),
    ("Market", r"\shortstack[r]{Single index\\(modeled)}"),
    ("General", r"\shortstack[r]{General\\factor model}"),
]


def add_temporal_errors(portfolio, curves):
    keys = ["window", "ticker", "lag"]
    observed = curves[curves.model == "Observed"][keys + ["signed", "magnitude"]]
    compared = curves.merge(observed, on=keys, suffixes=("", "_observed"), validate="many_to_one")
    for column in ["signed", "magnitude"]:
        compared[column] = (compared[column] - compared[column + "_observed"]).abs()
    groups = ["window", "model", "seed"]
    errors = compared.groupby(groups)[["signed", "magnitude"]].mean().reset_index()
    return portfolio.merge(errors, on=groups, validate="one_to_one")


def write_spy_acf_table(single, four):
    sources = [(single, "Ordinary", "Jumps disabled"),
               (single, "Episode", "Realized episode"),
               (single, "Unconditional", "Jumps enabled, all draws"),
               (four, "Marginals in time order", "Before copula reordering"),
               (four, "Gaussian copula", "Gaussian copula"),
               (four, "Student-t copula", "Student-$t$ copula"),
               (four, "Vine copula", "Vine copula"),
               (four, "General", "General factor model")]
    records = []
    for window in SPY_WINDOWS:
        if records:
            records.append(r"\midrule")
        heading = {"Training": "2016--2024", "2025": "2025", "2026": "2026 through November 24"}[window]
        records.append(group(heading, 8))
        for data, model, label in [(single, "Observed", "Observed"), *sources]:
            paths = data[(data.ticker == "SPY") & (data.window == window) & (data.model == model)]
            values = paths.groupby("lag")[["signed", "magnitude"]].median()
            measures = [f"{values.loc[k, series]:.3f}" for series in ["signed", "magnitude"] for k in [1,5,25]]
            excess = paths.loc[paths.lag == 1, "excess_kurtosis"].mean()
            records.append(row(label, *measures, f"{excess:.2f}"))
    lines = [r"\begin{tabular}{lrrrrrrr}\toprule",
             row("", r"\multicolumn{3}{c}{Signed growth $g_t$}", r"\multicolumn{3}{c}{Magnitude $|g_t|$}", ""),
             r"\cmidrule(lr){2-4}\cmidrule(lr){5-7}",
             row("SPY series", "Lag 1", "Lag 5", "Lag 25", "Lag 1", "Lag 5", "Lag 25", "Ex. kurt."),
             *records, r"\bottomrule\end{tabular}"]
    (TABLE / "paired-acf-rows.tex").write_text("\n".join(lines) + "\n")


def write_four_asset_table(portfolio):
    horizon, = portfolio.holding_days.unique()
    copulas = [("Gaussian copula", "Gaussian"), ("Student-t copula", "Student-$t$"), ("Vine copula", "Vine")]
    models = [("Observed", "Observed"), *FACTOR_MODELS, *copulas]
    entries = [
        r"\begin{tabular}{@{}lrrrrrrr@{}}\toprule",
        row("", "", r"\multicolumn{3}{c}{Factor models}", r"\multicolumn{3}{c}{Copulas}"),
        r"\cmidrule(lr){3-5}\cmidrule(lr){6-8}",
        row("Measure", *[label for _, label in models]),
    ]
    periods = [("Training", "2016--2024 training"), ("2025", "2025 out of sample"),
               ("2026", "2026 out of sample through November 24")]
    for window, heading in periods:
        entries.extend([r"\midrule", group(heading, 8)])
        samples = portfolio.loc[portfolio.window == window].groupby("model")
        for name, _ in models:
            draws = samples.get_group(name)
            assert len(draws) == draws.seed.nunique() == (1 if name == "Observed" else 40)
        medians = samples[["pair_error", "signed", "magnitude", "stock_ks", "joint", "stress_q05", "stress_rate"]].median()
        for label, key, digits in [("Correlation error", "pair_error", 3),
                                   (r"ACF error, $g_t$", "signed", 3), (r"ACF error, $|g_t|$", "magnitude", 3),
                                   ("Stock KS distance", "stock_ks", 3),
                                   (r"Joint losses (\%)", "joint", 2),
                                   (rf"{horizon}-day 5th pct. (\%)", "stress_q05", 2),
                                   (r"Below training cutoff (\%)", "stress_rate", 2)]:
            cells = ["---" if name == "Observed" and key not in ("joint", "stress_q05", "stress_rate") else f"{medians.loc[name, key]:.{digits}f}"
                     for name, _ in models]
            entries.append(row(label, *cells))
    entries.append(r"\bottomrule\end{tabular}")
    (TABLE / "four-rows.tex").write_text("\n".join(entries) + "\n")


# The stock fidelity table uses the original markets and the replay search summaries.
# Each column names its generator, the file that holds its markets and its model label in that file.
PANEL_COLUMNS = [("original", "Market", "Single index", r"\shortstack[r]{Single index\\(resampled)}"),
                 ("original", "Market", "Market", r"\shortstack[r]{Single index\\(modeled)}"),
                 ("original", "General", "General", r"\shortstack[r]{General\\factor model}"),
                 ("replay", "General", "General", r"\shortstack[r]{General model\\with replay}")]


def write_stock_panel_table():
    replay = means(DATA, "spec")
    entries = []
    for window, heading in zip(SPY_WINDOWS, ["2016--2024 training", "2025 out of sample", "2026 through November 24"]):
        if entries:
            entries.append(r"\midrule")
        entries.append(group(heading, len(PANEL_COLUMNS)))
        columns = []
        for generator, file, name, _ in PANEL_COLUMNS:
            if generator == "replay":
                values = replay.loc[window, name]
                columns.append([f"{values.pair_error:.3f}", f"{values.ks:.3f}", f"{values.ks90:.3f}",
                                f"{values.ratio:.2f}", f"{values.ratio10:.2f}--{values.ratio90:.2f}"])
                continue
            markets = pd.read_csv(DATA/f"specs-{generator}-{file}-markets.csv", dtype={"window": str})
            stocks = pd.read_csv(DATA/f"specs-{generator}-{file}-stocks.csv", dtype={"window": str})
            market = markets[(markets.window == window) & (markets.model == name)]
            stock = stocks[(stocks.window == window) & (stocks.model == name)]
            assert len(market) == market.seed.nunique() == 40 and len(stock) == stock.ticker.nunique() == 491
            ratios = stock.variance_ratio
            columns.append([f"{market.pair_error.median():.3f}", f"{stock.ks.median():.3f}",
                            f"{stock.ks.quantile(.9):.3f}", f"{ratios.median():.2f}",
                            f"{ratios.quantile(.1):.2f}--{ratios.quantile(.9):.2f}"])
        measures = ["Correlation error", "Stock KS distance, median", "Stock KS distance, 90th percentile",
                    "Variance ratio, median", "Variance ratio, 10th--90th percentiles"]
        entries.extend(row(label, *values) for label, values in zip(measures, zip(*columns)))
    write("fidelity", ["Measure", *[label for *_, label in PANEL_COLUMNS]], entries)


def main():
    obs = pd.read_csv(DATA/"observed-series.csv")
    single = pd.concat([pd.read_csv(DATA/"single-validation.csv"),pd.read_csv(DATA/"gru-validation.csv"),pd.read_csv(DATA/"spy-2026-benchmarks.csv",dtype={"window":str}),garch_scores()],ignore_index=True)
    details = pd.read_csv(DATA/"factor-fits.csv").merge(pd.read_csv(DATA/"explained-variance.csv"),
                      on=["ticker","sector"],validate="one_to_one")
    assert len(details)==491
    details["gain"] = 100*(details.economic_r2-details.market_r2)
    small = pd.read_csv(DATA/"four-asset.csv")
    cross = pd.read_csv(DATA/"stock-validation.csv")
    pairs = pd.read_csv(DATA/"index-comparison.csv")
    def descriptive(w):
        data=obs[obs.window==w]
        return [row(d.ticker,f"{d.volatility:.2f}",f"{d.skew:.2f}",f"{d.kurt:.2f}",
                    f"{ANNUAL_RATE_PER_DAILY_PERCENT*d.q01:.2f}",f"{d.abs1:.3f}") for d in data.itertuples()]
    obs = obs.loc[obs.ticker != "SPY"]
    write("observed-stocks",["Asset",r"Vol. (\%)","Skewness","Excess kurtosis",r"1st pct. (yr$^{-1}$)",r"$|g|$ corr."],
          panels(WINDOWS,6,descriptive))
    spy_description()
    direct = pd.read_csv(DATA/"spy-pareto-paths.csv")
    selected, = pd.read_csv(DATA/"spy-pareto-confirmation.csv").query("selected").itertuples(index=False)
    fitted = direct[direct.model=="Unconditional"]
    assert fitted.epsilon.eq(selected.epsilon).all() and fitted.duration.eq(selected.duration).all()
    spy_comparison(single, direct)
    controls = [("Ordinary", "Jumps disabled, Student-$t$"),
                ("Gaussian episodes", "Episodes, Gaussian"),
                ("Episodes", "Episodes, Student-$t$")]
    score_headers = ["Generator", "Clustering error", "10th--90th pct.", r"$W_1$ (yr$^{-1}$)", "KS distance", "Mean ex. kurt."]

    def compare(w, methods):
        rows = []
        for model,label in methods:
            data = single[(single.ticker=="SPY") & (single.window==w) & (single.model==model)
                          & single.states.isin([0,8,100])]
            assert len(data)==SINGLE_ASSET_PATHS and data.seed.is_unique
            rows.append(row(label, f"{data.acf.median():.3f}", interval(data.acf,3),
                            f"{ANNUAL_RATE_PER_DAILY_PERCENT*data.w1.median():.3f}", f"{data.ks.median():.3f}", f"{data['kurt'].mean():.2f}"))
        return rows

    write("spy-controls",score_headers,panels(WINDOWS,len(score_headers),lambda w: compare(w,controls)))

    # Compute each gain for the same ticker before summarizing across stocks.
    fits = [("SPY","market_r2"),("SPY + four economic factors","economic_r2"),
            ("SPY + economic + 11 sector factors","full_r2")]
    fit_rows = []
    previous = None
    for label, column in fits:
        explained = 100 * details[column]
        gain = "---" if previous is None else f"{(explained-previous).median():.1f}"
        fit_rows.append(row(label, f"{explained.median():.1f}", f"{explained.quantile(.05):.1f}",
                            f"{explained.quantile(.95):.1f}", gain))
        previous = explained
    write("fits",["Factors",r"Median (\%)",r"5th pct. (\%)",r"95th pct. (\%)","Gain (pp)"],fit_rows)

    index_rows = []
    for label,column in [(r"Intercept (yr$^{-1}$)","market_intercept"),("SPY loading","market_beta"),
                         (r"2016--2024 $R^2$","market_r2"),(r"2025 $R^2$, fixed coefficients","holdout_market_r2")]:
        distribution = details[column]
        if column == "market_intercept":
            distribution = distribution * ANNUAL_RATE_PER_DAILY_PERCENT
        index_rows.append(row(label,*[f"{v:.3f}" for v in [distribution.mean(), distribution.quantile(.05),
                            distribution.median(),distribution.quantile(.95)]]))
    write("single-index-fits",["Stock-level estimate","Mean","5th pct.","Median","95th pct."],index_rows)

    write_stock_panel_table()

    def states(w):
        rows=[]
        for n in [40,60,100,200]:
            values=[]
            for m in ["Ordinary","Episodes"]:
                data=single[(single.ticker=="SPY")&(single.window==w)&(single.states==n)&(single.model==m)]
                assert len(data)==SINGLE_ASSET_PATHS and data.seed.is_unique
                values.extend([f"{data.ks.median():.3f}",f"{data.acf.median():.3f}",f"{data['kurt'].mean():.2f}"])
            rows.append(row(n,*values))
        return rows
    write("resolution",["States","KS (O)","ACF (O)","Kurt. (O)","KS (E)","ACF (E)","Kurt. (E)"],panels(WINDOWS,7,states))
    def tickers(w):
        rows=[]
        for ticker in ["NVDA","JNJ","JPM"]:
            target=obs[(obs.ticker==ticker)&(obs.window==w)].iloc[0]
            for m in ["Ordinary","Episodes"]:
                d=single[(single.ticker==ticker)&(single.window==w)&(single.model==m)]
                assert len(d)==SINGLE_ASSET_PATHS and d.seed.is_unique
                rows.append(row(ticker,m,f"{target['kurt']:.2f}",f"{d['kurt'].mean():.2f}",f"{d.ks.median():.3f}",f"{d.acf.median():.3f}"))
        return rows
    write("tickers",["Stock","Generator","Obs. kurt.","Mean sim. kurt.","KS","ACF error"],panels(WINDOWS,6,tickers))
    curves = pd.read_csv(DATA / "four-asset-acf.csv.gz", dtype={"window": str})
    spy_curves = pd.read_csv(DATA / "single-spy-acf.csv.gz", dtype={"window": str})
    write_spy_acf_table(spy_curves, curves)
    write_four_asset_table(add_temporal_errors(small, curves))

    rows=[]
    for sector, d in details.groupby("sector"):
        rows.append(row(sector,len(d),f"{d.market_r2.median():.3f}",f"{d.economic_r2.median():.3f}",
                        f"{d.gain.median():.2f}",f"{d.full_r2.median():.3f}"))
    write("sectors",["Sector","Stocks",r"Market $R^2$",r"+ Econ. $R^2$","Gain (pp)",r"Full $R^2$"],rows)


if __name__ == "__main__":
    main()
