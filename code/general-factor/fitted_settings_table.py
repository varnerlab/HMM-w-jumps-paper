"""Write the table of fitted reversal, replay and GARCH settings from the saved single-asset fits.

Reads results/replay-single-settings.csv, results/replay-search-counts.csv, results/garch-fit.csv
and results/garch-t-fit.csv, and writes arxiv-paper/sections/general-factor/fitted-settings-rows.tex.
"""
from pathlib import Path
import pandas as pd

root = Path(__file__).resolve().parent
settings = pd.read_csv(root / "results/replay-single-settings.csv")
counts = pd.read_csv(root / "results/replay-search-counts.csv")
TICKERS = ["SPY", "NVDA", "JNJ", "JPM"]

# Reversal term. Every version of a series shares one estimate of a, gamma (saved as kappa) and rho.
tex = [r"\begin{tabular}{lrrr}\toprule",
       r"Series & Lag-one coefficient $a$ & Pull $\gamma$ & Decay $\rho$ \\", r"\midrule"]
for ticker in TICKERS:
    fit = settings.loc[settings.ticker == ticker, ["a", "kappa", "rho"]].drop_duplicates()
    assert len(fit) == 1
    a, gamma, rho = fit.iloc[0]
    # The decay has no effect when the pull is zero.
    decay = "---" if gamma == 0 else f"{rho:.3f}"
    tex.append(f"{ticker} & {a:.3f} & {gamma:.3f} & {decay}" + r" \\")
tex.append(r"\bottomrule\end{tabular}\par\bigskip")

# Settings chosen by the 100 searches, with the most frequent setting first.
tex += [r"\begin{tabular}{llrrr}\toprule",
        r"Version & Series & Buffer (days) & Replay probability & Searches \\", r"\midrule"]
VERSIONS = [("Replay", "Replay buffer", ["SPY"]), ("Replay and reversal", "Replay model", TICKERS),
            ("Imperfect recall and reversal", "Imperfect recall", ["SPY"])]
for model, label, tickers in VERSIONS:
    for ticker in tickers:
        part = counts[(counts.model == model) & (counts.ticker == ticker)].sort_values("count", ascending=False)
        assert part["count"].sum() == 100
        for i, row in enumerate(part.itertuples()):
            names = f"{label} & {ticker}" if i == 0 else " & "
            tex.append(f"{names} & {row.n} & {row.p:.2f} & {row.count}" + r" \\")
tex.append(r"\bottomrule\end{tabular}\par\bigskip")

# GARCH fits to daily SPY log price changes in percentage points.
tex += [r"\begin{tabular}{lrrrrrr}\toprule",
        r"Shocks & Mean & $\omega$ & $\alpha$ & $\beta$ & $\nu$ & Fourth-moment value \\", r"\midrule"]
for label, name in [("Gaussian", "garch-fit.csv"), ("Student-$t$", "garch-t-fit.csv")]:
    fit = pd.read_csv(root / "results" / name).iloc[0]
    # The fourth moment of a unit-variance shock is 3 for a Gaussian and 3(nu-2)/(nu-4) for a Student-t.
    if "nu" in fit:
        shock, nu = 3 * (fit.nu - 2) / (fit.nu - 4), f"{fit.nu:.2f}"
    else:
        shock, nu = 3, "---"
    value = shock * fit.alpha**2 + 2 * fit.alpha * fit.beta + fit.beta**2
    tex.append(f"{label} & {fit.mu:.4f} & {fit.omega:.4f} & {fit.alpha:.4f} & {fit.beta:.4f} & {nu} & {value:.3f}" + r" \\")
tex.append(r"\bottomrule\end{tabular}")
target = root.parents[1] / "arxiv-paper/sections/general-factor/fitted-settings-rows.tex"
target.write_text("\n".join(tex) + "\n")
