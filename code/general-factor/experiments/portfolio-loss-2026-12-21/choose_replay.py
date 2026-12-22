"""Choose the buffer length n and replay probability p from training clustering only."""
import sys
import pandas as pd

folder = sys.argv[1] + "/"
rows = []
for window in ("fixed", *range(2021, 2026)):
    grid = pd.read_csv(folder + f"replay1-{window}.csv")
    grid["g"] = pd.cut(grid.series, [0, 1, 16, 999], labels=["market", "factors", "stocks"])
    # The shared setting has the smallest average error over the group.
    shared = grid.groupby(["g", "n", "p"], observed=True).err.mean().reset_index()
    shared = shared.loc[shared.groupby("g", observed=True).err.idxmin()].set_index("g")
    # Each series also gets the setting with its own smallest error.
    for r in grid.loc[grid.groupby("series").err.idxmin()].itertuples():
        rows.append(dict(window=window, series=r.series, g=r.g, n=r.n, p=r.p, err=r.err,
                         n_common=int(shared.n[r.g]), p_common=shared.p[r.g]))
pd.DataFrame(rows).to_csv(folder + "replay-choice.csv", index=False)
