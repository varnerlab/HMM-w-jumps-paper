"""Write the table of lag-one correlations and variance ratios from results/signed-autocorrelation.csv."""
from pathlib import Path
import pandas as pd

root = Path(__file__).resolve().parent
data = pd.read_csv(root / "results/signed-autocorrelation.csv", dtype={"name": str})
SAMPLES = ["All days", "Without 2020"]
GROUPS = [("SPY", "SPY", 1), ("Portfolio", "44-stock portfolio", 1), ("Stock", "Stocks (491)", 491),
          ("Factor", "Factor coordinates (16)", 16), ("Residual", "Stock residuals (491)", 491)]
tex = [r"\begin{tabular}{@{}lrrrrrrrr@{}}\toprule",
       r" & \multicolumn{4}{c}{All training days} & \multicolumn{4}{c}{Without 2020} \\",
       r"\cmidrule(lr){2-5}\cmidrule(l){6-9}",
       r"Series & Lag one & Band & Outside & VR(21) & Lag one & Band & Outside & VR(21) \\",
       r"\midrule"]
for group, label, size in GROUPS:
    cells = []
    for sample in SAMPLES:
        part = data[(data.group == group) & (data["sample"] == sample)]
        assert len(part) == part.name.nunique() == size
        outside = int((part.lag_one.abs() > part.robust).sum())
        cells += [f"{part.lag_one.median():.3f}", rf"$\pm${part.robust.median():.3f}", str(outside), f"{part.ratio.median():.2f}"]
    tex.append(" & ".join([label, *cells]) + r" \\")
tex.append(r"\bottomrule\end{tabular}")
target = root.parents[1] / "arxiv-paper/sections/general-factor/reversal-rows.tex"
target.write_text("\n".join(tex) + "\n")
