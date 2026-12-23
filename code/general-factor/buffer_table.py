"""Write the SPY memory-length sensitivity table from the saved per-path counts."""
from pathlib import Path
import pandas as pd

root = Path(__file__).resolve().parent
data = pd.read_csv(root / "results/buffer-length-paths.csv")
# The one-day buffer was added later with the same fit, paths and seed, and buffer_one_day.jl checks that it reproduces the ten-day rows.
one_day = pd.read_csv(root / "experiments/replay-review-2026-12-23/results/buffer-length-one-day.csv")
first_replay = data.index[data.model == "Replay"][0]
data = pd.concat([data.loc[:first_replay - 1], one_day, data.loc[first_replay:]], ignore_index=True)
cells = [("Observed", 0)] + [("Replay", n) for n in (1, 5, 10, 21, 42, 63, 126)] + [("GARCH", 0), ("t-GARCH", 0)]
assert list(data.groupby(["model", "buffer"], sort=False).size().index) == cells
labels = {"Observed": "SPY", "GARCH": "Gaussian GARCH", "t-GARCH": "Student-$t$ GARCH"}
rows = []
tex = [r"\begin{tabular}{@{}lrrrrrr@{}}\toprule",
       r"Series & Large (\%) & Repeat (\%) & Calm (\%) & Ex. kurt. & Signed & Absolute \\",
       r"\midrule"]
for (model, n), group in data.groupby(["model", "buffer"], sort=False):
    observed = model == "Observed"
    assert group.path.tolist() == list(range(1, 2 if observed else 1001))
    assert (group.days == 2263).all() and (group.blocks == 107).all()
    assert (group.repeats <= group.eligible).all() and (group.eligible <= group.large).all()
    # Pool event counts. A history with no eligible large day contributes zero to both counts.
    total = group[["days", "large", "eligible", "repeats", "calm", "blocks"]].sum()
    large = 100 * total.large / total.days
    repeat = 100 * total.repeats / total.eligible
    calm = 100 * total.calm / total.blocks
    excess = group["kurt"].mean()
    signed, absolute = group.signed_error.median(), group.magnitude_error.median()
    rows.append(dict(model=model, buffer=n, paths=len(group), **total.to_dict(), large_pct=large,
                     repeat_pct=repeat, calm_pct=calm, mean_excess_kurtosis=excess,
                     median_signed_error=signed, median_absolute_error=absolute))
    label = labels.get(model, f"Replay, {n} day{'' if n == 1 else 's'}")
    errors = "--- & ---" if observed else f"{signed:.3f} & {absolute:.3f}"
    tex.append(f"{label} & {large:.2f} & {repeat:.1f} & {calm:.1f} & {excess:.2f} & {errors}" + r" \\")
    if observed or n == 126:
        tex.append(r"\midrule")
tex.append(r"\bottomrule\end{tabular}")
pd.DataFrame(rows).to_csv(root / "results/buffer-length.csv", index=False)
target = root.parents[1] / "arxiv-paper/sections/general-factor/buffer-length-rows.tex"
target.write_text("\n".join(tex) + "\n")
