# Why the factor model overstates 21-day portfolio losses

These scripts compare generators inside the general factor model on the 44-stock portfolio. Each test year from 2021 to 2025 uses a fit to the preceding five years, and partial 2026 uses the 2016-2024 fit. The manuscript does not use these results.

Run the scripts in order, with a folder for the intermediate files as `DIR`:

1. The command `julia --project=. experiments/portfolio-loss-2026-12-21/export.jl DIR` fits the factor model on each training window.
2. The command `python3 experiments/portfolio-loss-2026-12-21/fits.py DIR` estimates the reversal and GARCH parameters.
3. The commands `julia --project=. -t 8 experiments/portfolio-loss-2026-12-21/contest.jl DIR WINDOW 200` and the same with `contest2.jl` simulate 200 markets, where `WINDOW` is `fixed` or a year from `2021` to `2025`.
4. The command `julia --project=. -t 8 experiments/portfolio-loss-2026-12-21/replay_grid.jl DIR WINDOW` measures the clustering of move sizes for each buffer length and replay probability. The command `python3 experiments/portfolio-loss-2026-12-21/choose_replay.py DIR` then picks the best setting for each series from the training data.
5. The command `julia --project=. -t 8 experiments/portfolio-loss-2026-12-21/contest3.jl DIR WINDOW 200` simulates 200 markets with the replay buffer, which `replay_rule.jl` in `code/general-factor` defines.
6. The command `julia --project=ENV -t 8 experiments/portfolio-loss-2026-12-21/package.jl DIR WINDOW 200` repeats the replay simulations with version 0.8.0 of the JumpHMM package, where `ENV` is a Julia environment that holds that version. The files `package-*.csv` in `results` hold the output.
7. The command `python3 experiments/portfolio-loss-2026-12-21/summary.py DIR` prints the comparison. The saved simulations are in `results`.

The script `contest4.jl` tests the two parts of the reversal term separately, after `replay_rule.jl` was changed to remove the shift that replay causes in the average growth rate.

The script `why.jl` separates the SPY loss into 21-day volatility and the size of each move relative to that volatility.
