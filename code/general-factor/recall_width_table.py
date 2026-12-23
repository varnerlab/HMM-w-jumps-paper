"""Write the table that compares recall errors for SPY from results/recall-width.csv."""
from pathlib import Path
import pandas as pd

root = Path(__file__).resolve().parent
data = pd.read_csv(root / "results/recall-width.csv")
tex = [r"\begin{tabular}{@{}lrrrrr@{}}\toprule",
       r"Largest step, $w$ & Buffer (days) & Replay probability & Equal (\%) & ACF error, $|g_t|$ & Lag five, $|g_t|$ \\",
       r"\midrule"]
for row in data.itertuples():
    label = "0 (perfect recall)" if row.width == 0 else str(row.width)
    tex.append(f"{label} & {row.buffer} & {row.probability:.2f} & {row.equal_months:.1f} & "
               f"{row.clustering_error:.3f} & {row.lag5:.3f}" + r" \\")
tex.append(r"\bottomrule\end{tabular}")
target = root.parents[1] / "arxiv-paper/sections/general-factor/recall-width-rows.tex"
target.write_text("\n".join(tex) + "\n")
