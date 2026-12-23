"""Combine the scores of every index list and test year, and write the summary tables.

Usage: python experiments/index-membership-2026-12-23/summary.py WORK
"""
import sys
from pathlib import Path
import pandas as pd

WORK, OUT = Path(sys.argv[1]), Path(__file__).resolve().parent / "results"
MODELS = ["Original JumpHMM", "HMM-NJ", "Replay", "Gaussian GARCH", "Student-t GARCH"]

scores = pd.concat([pd.read_csv(f) for f in sorted(WORK.glob("scores-*.csv"))], ignore_index=True)
scores.to_csv(OUT / "scores.csv", index=False)
observed = scores[scores.model == "Observed"].set_index(["list", "test_year", "portfolio"]).q05
d = scores[scores.model != "Observed"].copy()
d["observed"] = observed.loc[list(zip(d.list, d.test_year, d.portfolio))].to_numpy()
d["error"] = (d.q05 - d.observed).abs()
# The score of a central 80% range is its width plus ten times the distance of the observed value outside the range.
d["score"] = d.upper - d.lower + 10 * (d.lower - d.observed).clip(lower=0) + 10 * (d.observed - d.upper).clip(lower=0)

print("Observed fifth percentile of 21-day changes: main portfolio, then median and range of the 20 others")
for name, x in observed.groupby("list"):
    table = x.reset_index().pivot(index="test_year", columns="portfolio", values="q05")
    others = table.drop(columns=0)
    print(name)
    print(pd.DataFrame(dict(main=table[0], median=others.median(axis=1), deepest=others.min(axis=1), mildest=others.max(axis=1))).round(2).T.to_string())

rows = []
spans = [("paper", range(2021, 2027)), ("yearly", range(2021, 2027)), ("paper", range(2022, 2027)), ("november", range(2022, 2027)), ("yearly", range(2022, 2027))]
for name, years in spans:
    x = d[(d.list == name) & d.test_year.isin(years)]
    if x.test_year.nunique() < len(years):
        print("incomplete:", name, sorted(x.test_year.unique()))
        continue
    mean = x.groupby(["reversal", "model", "portfolio"])[["error", "score"]].mean()
    replay = mean.error.loc[(True, "Replay")]
    for reversal in (False, True):
        for model in MODELS:
            e, s = mean.error.loc[(reversal, model)], mean.score.loc[(reversal, model)]
            rows.append(dict(list=name, years=f"{years[0]}-{years[-1]}", reversal=reversal, model=model, miss=e[0], other_median=e[1:].median(), other_low=e[1:].min(),
                             other_high=e[1:].max(), replay_smaller_main=replay[0] < e[0], replay_smaller_others=int((replay[1:] < e[1:]).sum()), score=s[0], other_score=s[1:].median()))
table = pd.DataFrame(rows)
table.to_csv(OUT / "summary.csv", index=False)
print(table.round(2).to_string())
