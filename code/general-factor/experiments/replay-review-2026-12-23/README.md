# Additional analyses of 23 December 2026

This folder holds the exploratory analyses that test how much the results of the replay-buffer manuscript depend on single modeling choices. The analyses ran after the main comparison was complete. They read the saved fits and settings of the main study and write only to `results` in this folder, so the original results stay unchanged. Appendix G of the manuscript reports the analyses, and the main text cites the results that it uses.

## Inputs

- **Package:** JumpHMM.jl 0.9.0 (tag `v0.9.0`, the source files of commit `b79cd61`) with Julia 1.13.5 and the project file of `code/general-factor`.
- **Python:** 3.12.13 with NumPy, pandas, SciPy and h5py.
- **Prices:** `data/prices.jld2` and `data/universe.csv` of the practicum checkout, as described under Study setup in the [general factor README](../../README.md).
- **Fits:** the six general factor fits (`general-FIT-NAME.jld2`) and the single-asset fits (`single-fits.jld2`) written by `generator_study.jl fit` and `replay_single.jl fit`.
- **Search settings:** `results/replay-seed-settings.csv` of the main study, base seeds 5660 through 5759.

## Seeds

Market seeds equal those of the main study. They are 5660 + r for training, 6660 + r for 2025 with the 2016–2024 fit, 7660 + r for 2026, and 30000 + 1000 (year − 2021) + r for the rolling fits, where r counts the markets from 1. The SPY paths use seeds from 88001. The analyses that need fewer searches always use the first searches in order, starting from base seed 5660. The date resampling uses NumPy seed 20261223 with 20,000 resamples, and the date shuffling uses seed 20261224 with 10,000 permutations.

## Commands

Run every command in `code/general-factor`. Set `work` to an empty directory and `fits` to the directory with the saved fits. The value `fixed` stands for the 2016–2024 fit.

~~~sh
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
run() { nice -n 10 julia --project=. --startup-file=no -t 4 --gcthreads=1 experiments/replay-review-2026-12-23/"$@"; }
run check_one_slot.jl check "$work" "$fits"
for fit in 2021 2022 2023 2024 2025 fixed
do
    run portfolio_memory.jl run "$work" "$fits" $fit
    run portfolio_memory.jl independent "$work" "$fits" $fit
    run reversal_parts.jl fit "$work" "$fits" $fit
    run rosters.jl export "$work" "$fits" $fit
    run cases.jl export "$work" "$fits" $fit
done
run cases.jl export "$work" "$fits" refit
python experiments/replay-review-2026-12-23/reversal_garch.py "$work"
python experiments/replay-review-2026-12-23/rosters_garch.py "$work"
python experiments/replay-review-2026-12-23/cases_garch.py "$work"
for fit in 2021 2022 2023 2024 2025 fixed
do
    run reversal_parts.jl garch "$work" "$fits" $fit
    run rosters.jl score "$work" "$fits" $fit
    run cases.jl score "$work" "$fits" $fit
done
run cases.jl score "$work" "$fits" refit
cp "$work"/*.csv experiments/replay-review-2026-12-23/results/
for script in observed_portfolio panel_checks spy_checks buffer_contents stationary_checks one_day_law garch_extremes
do
    run $script.jl run "$work" "$fits"
done
run buffer_one_day.jl simulate "$fits"
python experiments/replay-review-2026-12-23/garch_checks.py "$fits"
python experiments/replay-review-2026-12-23/spy_garch_set.py "$fits"
python experiments/replay-review-2026-12-23/observed_checks.py
~~~

The calls for different fits do not depend on one another and can run side by side. The run on 23 December 2026 used at most 24 threads at a time, and the slowest call, `reversal_parts.jl fit` for the 2016–2024 fit, took about 28 minutes on four threads. The scripts `portfolio_memory.jl`, `buffer_one_day.jl` and `buffer_contents.jl` stop if they cannot reproduce the saved results of the main study.

## Results and exhibits

| Script | Question | Manuscript exhibit |
|---|---|---|
| `check_one_slot.jl` | Does the path function of these scripts match `JumpHMM.simulate`, and does a two-day buffer have the long-run state shares of the balance equation? | none |
| `portfolio_memory.jl` | Which part of the buffer lowers the portfolio miss? | `tab:memory` |
| `buffer_one_day.jl` | How do SPY paths behave with a one-day buffer? | `tab:buffer-length` |
| `buffer_contents.jl` | What fills the buffer in months of nearly equal-sized moves? | Fig. 3E, `fig:equal-months` |
| `observed_portfolio.jl`, `observed_checks.py` | How uncertain are the observed losses, and what do simple estimates give? | `tab:observed-resampling`, `tab:simple-estimates` |
| `reversal_parts.jl`, `reversal_garch.py` | What does each part of the reversal term change? | `tab:reversal-settings`, `tab:reversal-parts` |
| `cases.jl`, `cases_garch.py` | Do the results change with a 2021–2025 fit, another factor order or another state model? | `tab:refit-2026`, `tab:portfolio-changes` |
| `rosters.jl`, `rosters_garch.py` | Does the ranking hold for other stocks, and how often do stocks lose together below fixed cutoffs? | `tab:rosters`, `tab:joint-cutoffs` |
| `spy_checks.jl` | How sensitive are the SPY results to the state count, emission scale, pseudocounts and recall step? | `tab:spy-sensitivity` |
| `garch_checks.py`, `spy_garch_set.py` | Do starting variances, fitting rules or the reversal term change the SPY GARCH scores? | `tab:garch-starts`, `tab:spy-garch` |
| `garch_extremes.jl` | What produced the largest excess kurtoses under Student-t GARCH? | text of the additional analyses |
| `panel_checks.jl` | Which market has the largest correlation error in 2026, and do the half-year results depend on the first day? | text |
| `stationary_checks.jl` | Does every fitted chain have one long-run distribution? | text |
| `one_day_law.jl` | How does switching replay on change the long-run distribution of a single SPY day? | text |

The scripts `memory_table.py`, `additional_tables.py`, `portfolio_ranges_figure.py`, `equal_months_figure.py` and `replay_figure.py` in `code/general-factor` turn the files in `results` into the tables and figures.

## Reductions relative to the main study

- `portfolio_memory.jl` uses all 100 searches for the one-day, fitted and shuffled buffers and every tenth search for the common buffer lengths.
- `reversal_parts.jl` uses 20 searches, `cases.jl` uses five (ten for the 2021–2025 fit), and `rosters.jl` uses one search and 500 markets per period.
- `spy_checks.jl` and `buffer_contents.jl` use the first search, with 100 paths per version.
