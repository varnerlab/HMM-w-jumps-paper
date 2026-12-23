# General factor experiment

The experiment fits SPY and 491 stock tickers in 11 sectors over their available histories from 2016 through 2024. Each of six factor specifications and an empirical-residual single-index benchmark generates 40 markets at each of three horizons, the 2,263-day training window, 249 days in 2025 and 225 days through November 24, 2026. The practicum roster was selected in November 2026, so these windows describe surviving constituents.

## Rebuilding the paper

The saved results in `results`, `experiments/replay-review-2026-12-23/results`, `experiments/index-membership-2026-12-23/results` and `experiments/peer-review-2026-12-23/results` are enough to rebuild every table and every figure except the schematic (Figure 2). Run these commands in `code/general-factor` with the Python packages listed under Study setup. They read saved results only, apart from two scripts. The `validation_tables.py` script refits the SPY volatility benchmarks, and the `stress_uncertainty.py` script repeats a bootstrap with a fixed seed.

~~~sh
python generator_study_tables.py
python sector_stocks_table.py
python criteria_table.py
python validation_tables.py
python stress_uncertainty.py
python report.py
python sector_portfolio_tables.py
python portfolio_resampling_tables.py
python annual_window_tables.py
python buffer_table.py
python recall_width_table.py
python reversal_table.py
python fitted_settings_table.py
python memory_table.py
python additional_tables.py
python stylized_facts_figure.py
python replay_figure.py
python portfolio_ranges_figure.py
python equal_months_figure.py
make -C ../../arxiv-paper source
~~~

On 23 December 2026 we ran these table and figure scripts in a copy of the repository from which every generated table and general-factor figure had been deleted. Every table file matched the manuscript's file byte for byte. The `sector_stocks_table.py` and `criteria_table.py` scripts were added after that check. They compare the replay model with GARCH on every criterion (Table 5 and Supplementary Table S42).

To repeat the simulations as well, run the parts in this order, because later parts read the files of earlier ones:

1. **Original generator and benchmarks:** the commands under Study setup, up to and including `portfolio_resampling.jl`.
2. **Fits and GARCH estimates:** the `generator_study.jl fit` loop over the six windows under Replay searches for the 44-stock portfolio and the `replay_single.jl fit` command, all with the same directory `fits`. Then run `python generator_study_garch.py "$fits"` for the factor coordinates and residuals and `python generator_study_garch.py "$fits" single` for the four single assets.
3. **First search and generators without a search:** the loop below, which writes the `generator-study-*`, `continuous-study-*`, `specs-*`, `replay-single-*` and `correlation-blocks` files.
4. **Searches:** the `check` and `run` commands of the two replay sections, then their collectors.
5. **Other studies:** `buffer_length.jl`, `recall_width.jl`, `signed_autocorrelation.jl`, `portfolio_refresh.jl` and `annual_windows.jl`.
6. **Additional analyses:** the commands in the [folder of additional analyses](experiments/replay-review-2026-12-23/README.md).
7. **Tables and figures:** the commands at the start of this section.

~~~sh
for fit in 2021 2022 2023 2024 2025 fixed
do
    nice -n 10 julia --project=. --startup-file=no -t 4 generator_study.jl simulate "$fits" $fit
    nice -n 10 julia --project=. --startup-file=no -t 4 continuous_study.jl simulate "$fits" $fit
done
nice -n 10 julia --project=. --startup-file=no -t 4 generator_study.jl panel "$fits" fixed
nice -n 10 julia --project=. --startup-file=no -t 4 correlation_blocks.jl run "$fits" fixed
nice -n 10 julia --project=. --startup-file=no -t 4 replay_single.jl simulate "$fits"
for generator in original replay imperfect
do
    for specification in Market "Sector raw" Sectors Economic Unmixed General
    do
        nice -n 10 julia --project=. --startup-file=no -t 4 replay_specs.jl $generator "$specification"
    done
done
~~~

We did not repeat the full set of simulations from an empty directory for this revision.

## Additional analyses

The scripts in [experiments/replay-review-2026-12-23](experiments/replay-review-2026-12-23/README.md) test how the main results depend on single modeling choices. They supply the memory control of the 44-stock portfolio (Table 7), the one-day row of the buffer-length table (Table 3) and the tables and figure of Appendix G. They ran after the main comparison was complete and are exploratory.

The scripts in [experiments/index-membership-2026-12-23](experiments/index-membership-2026-12-23/README.md) repeat the portfolio comparison with stocks chosen from the S&P 500 list published before each test year (Supplementary Table S43). The `additional_tables.py` script writes the table from the saved scores.

The scripts in [experiments/peer-review-2026-12-23](experiments/peer-review-2026-12-23/README.md) compare the SPY paths with resampled blocks of the training history, measure skewness and the rise in volatility after losses, and vary the buffer length with the reversal term included (Supplementary Tables S44 and S45). The `additional_tables.py` script also writes these two tables.

## SPY buffer length and the daily return distribution

Table 3 uses JumpHMM.jl at commit `b79cd61f9ba293c2ce79377294b1223b95e2285a`. With the sibling checkouts and dependencies below, run these commands in `code/general-factor`. The generalized autoregressive conditional heteroskedasticity (GARCH) fitting script also requires h5py. The separate check reads the raw simulated paths in the temporary directory.

~~~sh
work=$(mktemp -d)
julia --project=. --startup-file=no replay_single.jl fit "$work"
python generator_study_garch.py "$work" single
julia --project=. --startup-file=no buffer_length.jl simulate "$work" "$work"
python check_buffer.py "$work"
python buffer_table.py
~~~

The experiment fixes the replay probability at 0.8 and disables jumps and reversal. Each buffer length uses 1,000 paths, with the simulation seed reset to 20261222 for each length. Both GARCH fits use seeds 20261223 through 20262222. The [path counts and scores](results/buffer-length-paths.csv) and [summary](results/buffer-length.csv) cover the observed history and eight simulations of 1,000 paths each. Buffer length zero identifies the historical series and the GARCH benchmarks. The repeat frequency divides the total number of large moves followed by another within five trading days by the number with five days of follow-up. The checker recomputes all counts, sample excess kurtosis and the two autocorrelation errors directly from daily draws.

To regenerate the SPY paths (Figure 3) from the same fits, run `julia --project=. --startup-file=no replay_single.jl simulate "$work"` and `python replay_figure.py`. The figure uses 100 paths per model. With reversal, 99 of the 100 searches chose the illustrated ten-day buffer and replay probability of 0.8. The calm-month label counts blocks strictly below 10% annualized volatility.

## Daily and multiweek reversal

Supplementary Table S31 measures how much of the reversal in the 2016–2024 growth rates came from 2020. Run these commands in `code/general-factor` with the data and dependencies under Study setup.

~~~sh
julia --project=. --startup-file=no signed_autocorrelation.jl
python reversal_table.py
~~~

The script `signed_autocorrelation.jl` scores SPY, the 44-stock portfolio, the 491 stocks and the factor coordinates and stock residuals of the general factor model. It computes the correlation between the signed growth rates of consecutive days, a 95% band around zero that allows for changing volatility, and the variance ratio at 21 days. Each series is scored on all days, without 2020 and without February through April 2020. The estimates for every series are in [signed-autocorrelation.csv](results/signed-autocorrelation.csv).

## Fitted settings for single assets

Supplementary Table S32 gives the fitted reversal term, the settings chosen by the 100 searches and the GARCH estimates. To write the table from the saved fits, run `python fitted_settings_table.py` in `code/general-factor`. The script reads `replay-single-settings.csv`, `replay-search-counts.csv`, `garch-fit.csv` and `garch-t-fit.csv` in the `results` folder. The settings file stores the pull γ of the reversal term in the column `kappa`.

## Stocks from all 11 sectors

The comparison with GARCH in Table 5 and Supplementary Table S42 fits each model separately to SPY and to the 44 stocks in `results/sector-portfolio-holdings.csv`, four per sector. The prices come from the practicum files. Run these commands in `code/general-factor`, with `work` set to an empty directory.

~~~sh
work=$(mktemp -d)
julia --project=. --startup-file=no --threads=8 sector_stocks.jl fit "$work"
python sector_stocks_garch.py "$work"
for s in 1 2 3 4 5 6 7 8; do julia --project=. --startup-file=no --threads=3 sector_stocks.jl simulate "$work" $s 8 & done; wait
python sector_stocks_table.py "$work"
python criteria_table.py
julia --project=. --startup-file=no --threads=4 sector_stocks.jl check "$work"
cp "$work/sector-garch.csv" results/sector-stocks-garch.csv
~~~

The simulation step runs in eight parts, writes one file per asset and skips assets that already have a file. Each asset and period has 100 replay searches, with base seeds 5660 through 5759 and 100 separate paths per search, and 1,000 paths for every other model. The scores are in `results/sector-stocks.csv`, the reversal estimates are in `results/sector-stocks-reversal.csv`, and the GARCH estimates are in `results/sector-stocks-garch.csv`. The check step confirms that the state chain of every asset has one long-run distribution and writes `results/sector-stocks-chains.csv`.

## Recall errors for imperfect recall

Supplementary Table S2 compares recall errors of 0, 3, 5, 8 and 12 states for SPY, without the reversal term or jump episodes. Run these commands in `code/general-factor` with the data and dependencies under Study setup.

~~~sh
julia --project=. -t auto --startup-file=no recall_width.jl
python recall_width_table.py
~~~

For each recall error, the script `recall_width.jl` runs one search for the buffer length and replay probability with seed 5660 and draws 100 paths with seeds 88001 through 88100. The chosen settings and scores are in [recall-width.csv](results/recall-width.csv).

## Replay searches for single assets and the 491-stock panel

To refresh the summary, tables and figures from the saved results, run the six Python commands below in `code/general-factor` with the dependencies under Study setup. They read the compact replay files alongside the original generator results. The validation script also refits the two volatility benchmarks, and the plotting script refreshes other exhibits along with the two multi-asset figures.

~~~sh
nice -n 10 python generator_study_summary.py > results/generator-study-summary.txt
nice -n 10 python generator_study_tables.py
nice -n 10 python sector_stocks_table.py
nice -n 10 python criteria_table.py
nice -n 10 python validation_tables.py
nice -n 10 python report.py
~~~

To reproduce the searches, use the same base seeds as the portfolio study, 5660 through 5759. Each search keeps the same simulation seeds for 100 paths per asset and period or 40 markets per specification and period. The single-asset study covers the exchange-traded fund SPY, NVIDIA (NVDA), Johnson & Johnson (JNJ) and JPMorgan Chase (JPM). The panel study covers seven factor specifications, the three replay rows of the generator comparison and the half-year correlations.

Use separate directories for fits and checkpoints. If the fits already exist, set `fits` to the directory containing `single-fits.jld2`, `general-fixed-both.jld2` and `general-fixed-imperfect.jld2` and skip the two fitting commands. Keep the original first-search results in place for the checks. Each check compares seed 5660 with the saved settings and scores. The full runs reuse completed checkpoints, so resume an interrupted run with the same directories. To collect completed runs, set `work` to the checkpoint directory and run only the last command.

~~~sh
export OPENBLAS_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 MKL_NUM_THREADS=1 NUMEXPR_NUM_THREADS=1
fits=$(mktemp -d)
work=$(mktemp -d)
nice -n 10 julia --project=. --startup-file=no --threads=18,0 --gcthreads=1 replay_single.jl fit "$fits"
nice -n 10 julia --project=. --startup-file=no --threads=18,0 --gcthreads=1 generator_study.jl fit "$fits" fixed
nice -n 10 julia --project=. --startup-file=no --threads=18,0 --gcthreads=1 replay_single_seeds.jl check "$work" "$fits"
nice -n 10 julia --project=. --startup-file=no --threads=18,0 --gcthreads=1 replay_panel_seeds.jl check "$work" "$fits"
nice -n 10 python replay_results.py "$work" --check "$work/check"
nice -n 10 julia --project=. --startup-file=no --threads=18,0 --gcthreads=1 replay_single_seeds.jl run "$work" "$fits"
nice -n 10 julia --project=. --startup-file=no --threads=18,0 --gcthreads=1 replay_panel_seeds.jl run "$work" "$fits"
nice -n 10 python replay_results.py "$work"
~~~

The collector writes the [single-asset settings](results/replay-search-single.csv), [setting counts](results/replay-search-counts.csv), [panel settings](results/replay-search-panel.csv.gz), [per-search statistics](results/replay-search-statistics.csv.gz), [means and ranges](results/replay-search-summary.csv) and [stock-pair correlations](results/replay-search-pairs.npz). It computes each statistic within a search before averaging the 100 values. For example, each stock contributes its median over 40 markets before the percentiles across stocks are taken. Each search also supplies four resamples of its paths or markets with replacement. The 2.5th and 97.5th percentiles of the resulting 400 estimates give the 95% range. Run the four commands above after collection to refresh the summary and exhibits.

## Replay searches for the 44-stock portfolio

The generator and recall tables average the replay rows over base seeds 5660 through 5759. Each search uses the default grid in JumpHMM.jl at commit `b79cd61`, 40 paths per setting and 126 lags. The 16 factor coordinates and 44 residuals keep their stream indices from the full fit. The three searches cover perfect recall without reversal, perfect recall with reversal and imperfect recall with reversal. The simulation with jumps reuses the second search. Each search uses the original 1,000 market seeds per period, including the separate evaluations of 2025 under the rolling and fixed fits.

Run the following commands in `code/general-factor` with the study setup below. If the six windows have already been fitted, set `fits` to their directory and skip the fit loop. The search reads the saved models without changing them. The check compares the first search with the saved settings and every replay market in `results/generator-study-portfolio-*.csv`. The full run requires a successful check. It saves settings and market scores for each window and seed, so the same run command can resume with the same work directory after an interruption. Use a fresh work directory if the inputs change.

~~~sh
export OPENBLAS_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 MKL_NUM_THREADS=1 NUMEXPR_NUM_THREADS=1
fits=$(mktemp -d)
work=$(mktemp -d)
for fit in 2021 2022 2023 2024 2025 fixed
do
    nice -n 10 julia --project=. --startup-file=no --threads=18,0 --gcthreads=1 generator_study.jl fit "$fits" "$fit"
done
nice -n 10 julia --project=. --startup-file=no --threads=18,0 --gcthreads=1 replay_seeds.jl check "$work" "$fits"
nice -n 10 julia --project=. --startup-file=no --threads=18,0 --gcthreads=1 replay_seeds.jl run "$work" "$fits"
nice -n 10 python generator_study_summary.py --collect "$work" > results/generator-study-summary.txt
nice -n 10 python generator_study_tables.py --portfolio-only
~~~

The [settings](results/replay-seed-settings.csv) give the portfolio position, full generator index, buffer length and replay probability for each search. The [period statistics](results/replay-seed-statistics.csv) retain the median fifth percentile, central range, training measures and four resampled medians per later year and search. Within each search we average the absolute errors over the six later periods and count how many observed values fall in the central ranges. We average those results over searches. Each row starts a separate resampling stream at seed 11. Four resamples per search give 400 misses for the 95% range. For each generator without a search we resample the markets 400 times. To rebuild from the saved results alone, run the last two commands without `--collect "$work"`.

## Study setup

Place the manuscript, JumpHMM.jl, ParetoEnsembles.jl and Fall 2026 CHEME 5660 course checkouts in sibling directories. Figure export uses the course Julia environment and the `rsvg-convert` executable. The manifest uses the sibling package at version 0.9.0 and Julia 1.13.5. The JumpHMM results in the manuscript were computed with Julia 1.13.5 at commit `b79cd61`, which has the same source files as version 0.9.0. The file `results/run.toml` records the SHA-256 digest of each package source file. From this directory, use Julia 1.13.5 and Python with NumPy, pandas, Matplotlib, SciPy and PyTorch installed. The reported benchmark run used Python 3.12.13, NumPy 1.26.4, pandas 2.2.2, SciPy 1.13.1 and PyTorch 2.10.0 on CPU.

~~~sh
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. fit_spy_pareto.jl
julia --project=. run.jl
julia --project=. episode_rules.jl
julia --project=. validation.jl
julia --project=. training_fits.jl
julia --project=. -t auto rolling.jl
julia --project=. panel_uncertainty.jl
python gru_validation.py
python replay_spy_kurtosis.py ../../../CHEME-5660-CourseRepository-Fall-2026
python validation_tables.py
python stress_uncertainty.py
julia --project=. -t auto sector_portfolio.jl
julia --project=. -t auto portfolio_resampling.jl
python sector_portfolio_tables.py
python portfolio_resampling_tables.py
python export_spy_figures.py
python report.py
make -C ../../arxiv-paper source
~~~

By default, the runner reads `data/prices.jld2` and `data/universe.csv` from a sibling checkout of `CHEME-4660-5660-Practicum-Fall-2026`. Set `JUMPHMM_PRICE_DATA` to the directory containing these two files to use another copy. The practicum, L15a and L15b use byte-identical price files. Their sector assignments and first dates also agree. The roster includes 491 stocks and 16 ETFs. SPY supplies the market growth rate. The other 15 ETFs are outside the stock panel. The exact price and roster checksums are recorded in `results/run.toml`. [Practicum data snapshot](https://github.com/varnerlab/CHEME-4660-5660-Practicum-Fall-2026/tree/165be294119bfece22525edbb965f7553654aef3/data)

The four economic series come from the date-aligned FRED extract in CHEME 5660 PS6, commit `4bdd2e6554a8f7d740b7dcba6ab78bdc4507727a`. The runner selects the levels on the training price dates before computing changes. The economic data were obtained through the FRED API. This product is neither endorsed nor certified by the Federal Reserve Bank of St. Louis.

A stock contributes to its regressions and residual model from its first available growth rate. On each date a sector factor uses its available members. Both the simulated and observed correlations for a pair use the intersection of the two historical stock calendars. Stock-specific tail thresholds and persistence use each stock's own dates. The row for each ticker in `results/universe.csv` records its first price date and training growth-rate count.

The run writes the selected tickers and sector labels, the market-only and economic regression fits, SPY path statistics, and one row per joint simulation in `results/`. The number of simulated days matches each comparison window. Seed zero in an output row denotes the observed series. For the state-count, emission and stock controls the first candidate seed is 15661. The sampler advances the seed by one per candidate and stops once it has retained 100 paths for the specified group. The joint paths use 5661 through 5700 for training, 6661 through 6700 for 2025 and 7661 through 7700 for partial 2026. For the first multi-asset figure, `report.py` reads the regression fits in `results/explained-variance.csv` and `results/factor-fits.csv`, the original generator errors in `results/specs-original-*-markets.csv` and the replay means of the medians and percentiles in `results/replay-search-summary.csv` (Figure 5). For the sector heatmaps it reads `results/observed-stock-correlations.csv.gz` and `results/replay-search-pairs.npz`, which stores each simulated pair's mean over 40 markets and then over searches for direct and mixed draws (Figure 6). All three matrices use the same sector and ticker order.

The script `training_fits.jl` writes the two regression files and the observed correlations. Run it after `run.jl` and `validation.jl`, which also write the regression files. The script `replay_specs.jl` writes the `results/specs-*` files for the original generator and the first-search checks. To rebuild these files, run it once for each generator and factor specification, for example `nice -n 10 julia --project=. -t 4 replay_specs.jl replay General`. The generator `original` has jump episodes and no replay buffer, and the generator `replay` has a replay buffer and no jump episodes.

## Selecting the SPY episode settings

The script `fit_spy_pareto.jl` fits the ordinary 100-state generator on 2,263 SPY growth rates from 2016 through 2024. It scores every path with `JumpHMM.episode_fit_score(...; condition_on_episode=false)`. The first objective averages absolute differences between the simulated mean and observed correlations of absolute growth rates over lags 1–25. The second measures the gap between mean pathwise excess kurtosis of signed growth rates and its observed value. The paper reports both errors for the episode search (Supplementary Table S19 and Supplementary Figure S1).

An eight-by-eight grid and a jumps-disabled control initialize three POETs chains. The search uses ParetoEnsembles.jl 0.1.1 at commit `7bc1397c1aac312ad30e0724377c62f13b3965ef`. Each proposal perturbs log10 trigger probability and mean duration by independent Gaussian increments with standard deviations 0.30 and 24 days and clips to the grid bounds. Temperature starts at one and falls by a factor of 0.65 after seven proposals, stopping when it falls to 0.12 or below. Acceptance probability is exp(-rank/temperature), using the candidate's rank in the chain archive. The score cache retains all evaluated settings, including rejected proposals.

The file `results/spy-pareto-search.csv` records the initial 100-path scores. For each distinct setting, `results/spy-pareto-confirmation.csv` records the independent 400-path estimate, the Pareto-front indicator and the selected setting. Selection minimizes clustering error with an excess-kurtosis gap at or below 10% of the absolute observed training value. Within each evaluation, all settings share simulation seeds. The ten further batches in `results/spy-pareto-audit.csv` evaluate the confirmed front, the grid choice and the ordinary control. The full parameter values, 25 mean lag correlations and mean excess kurtosis allow the comparisons to be recalculated. We compare tolerance choices and batch variability (Supplementary Table S14) and hold the trigger probability fixed to show the effect of duration (Supplementary Table S16).

The file `results/spy-pareto-paths.csv` contains separate training, 2025 and partial-2026 evaluations. We score all 100 jump-enabled draws from seed 88001 onward, including years without an episode (Table 4 and Supplementary Table S19). For the comparison conditional on an episode we start at seed 91001 and compare 100 paths with jumps disabled against the first 100 enabled paths with a realized episode (Supplementary Table S12). The general-factor simulations use the fixed 2014–2024 SPY example settings. The earlier conditional weighted search is retained in `fit_spy_tradeoff.jl` for historical reproduction.

## Benchmarks and stock-level comparisons

The validation run fits the single-index benchmark on the practicum stocks. It shares the simulated SPY path with the market-only JumpHMM and draws each stock’s residual independently from its own training observations. The run stores each stock’s median distance and variance ratio across the 40 markets, the pair error for each replication, and the fixed single-index regression’s fit using observed 2025 SPY growth rates. We compare SPY, NVDA, JNJ and JPM from those markets with draws from Gaussian, Student-t and vine copulas fitted over the same training dates (Supplementary Table S23). The third period uses the 225 growth rates between the 226 adjusted closes from January 2 through November 24, 2026. Model parameters are held at their 2016–2024 fits. The 40 joint simulations per model use seeds 7661 through 7700 for this horizon. The file `results/four-asset.csv` stores the observed scores and every simulated score for each period.

For the state and emission controls and the individual-stock comparisons, we generate 100 paths with jumps disabled and retain the first 100 jump-enabled paths with at least one recorded episode day. The file `results/episode-incidence.csv` records the candidate number, seed, and number of forced days for each retained path, including zero forced days for controls. Each head-to-head benchmark uses all 100 draws. The modeled series is the daily log price increment divided by 1/252 year. The benchmark files `spy-daily.csv` and `spy-2026-daily.csv` store 100 times the daily log increment. Multiplication by 252/100 converts those values and their Wasserstein distances to inverse years for reporting. The network imports the original two-layer architecture and training loop from `../baseline-comparison/neural-baseline/train_gru.py` and refits it on the practicum closes. Training uses seed 1234. Rollouts use one independently seeded path per replication and the same 50-observation window length as the original model. The Python table builder fits the Gaussian and standardized Student-t GARCH benchmarks by conditional likelihood, simulates the independent Laplace benchmark and combines all scores. The ten-generator comparison also reads the replay estimates from the 100 searches (Table 4). The sector-balanced portfolio experiment supplies the 44-stock comparison (Table 6).

The autocorrelation comparisons use two curves for each path. One measures signed daily growth and the other measures its absolute value. Each lag from 1 through 25 uses the Pearson correlation between the overlapping segments. We report each curve’s mean absolute error against observed SPY (Table 4), the corresponding errors averaged over four assets per market (Supplementary Table S23) and the correlations at three lags (Supplementary Table S20). The files `results/single-spy-acf.csv.gz` and `results/four-asset-acf.csv.gz` retain both curves for every path, including the original HMM draws before copula rank reordering in the four-asset comparison.

## Multi-day stress and uncertainty

We use overlapping 21-trading-day cumulative log changes for the four-asset basket rebalanced daily (Supplementary Table S23). The loss threshold is the training basket’s fifth percentile. The observed daily inputs are in `results/four-asset-daily.csv`. We report 20-day block bootstrap intervals for observed portfolio losses and sector correlations and paired-seed intervals for the difference in full-panel correlation error (Supplementary Table S21). The result files also retain the observed intervals for 10- and 40-day blocks. For five annual evaluations after rolling five-year fits, we use 453 complete stock histories to construct factors and generate 1,000 markets per model and year (Supplementary Table S22). The fitted model draws and observed scores for each test year are in `results/rolling-four-asset.csv`.

Appendix A uses the fitted emission moments and stationary state weights. [Moment calculation](../../audits/2026-12-11-full-review/diagnostics/spy-moments.jl)

The supplementary table on sector contributions also reports the variance explained when each stock is left out of its own sector average. The script `training_fits.jl` writes that value for every stock to the `without_own_r2` column of `results/factor-fits.csv`.

## SPY figure sources

Figure 1 shows the stylized facts of the SPY training data. To redraw the figure from the saved growth rates, run `python stylized_facts_figure.py` in this directory. Figures 1 and 3 and the SPY tables use the 2,263 growth rates from adjusted SPY closing prices between January 4, 2016 and December 31, 2024, with a zero risk-free rate. The later horizons use this same fit.

Figure 2 shows the states, one day of the replay model and one day of the original JumpHMM. The state diagram is adapted from lecture L13a. The source of the figure is `schematic/Fig-JumpHMM-Replay-Schematic.tex`. To rebuild it, run `xelatex Fig-JumpHMM-Replay-Schematic.tex` in the `schematic` folder and copy the PDF to `arxiv-paper/figs/single-asset/`.

Figure 3 compares SPY with HMM-NJ, which has no replay buffer, and with the replay model. Jump episodes are off in both models. The script `replay_single.jl` fits the models, draws 100 paths per model and writes the `results/replay-single-*.csv` files. The comment at the top of the script gives the order of its runs. To redraw the figure from those files, run `python replay_figure.py` in this directory.

The manuscript no longer shows the lecture-style SPY panels, but their path statistics still supply the upper panel of the supplementary table on SPY paths without jumps and with a realized episode. The exporter `export_spy_figures.py` applies the six L13a plotting cells to the training paths, updates the date in the observed-series legend and writes vector PDFs. It reads the fitted trigger probability and mean duration from `results/spy-pareto-confirmation.csv`. Starting at seed 91001, it reconstructs the ordinary and realized-episode groups in `results/spy-pareto-paths.csv` and checks the seeds, candidate counts, forced days and excess kurtosis against their saved records. The sensitivity comparison increases the trigger probability tenfold at the same mean duration. Each simulated group contains 100 paths. The plotted path statistics and their means are recorded in `results/lecture-spy-paths.csv` and `results/lecture-spy.csv`. [Lecture artwork and notebook](https://github.com/varnerlab/CHEME-5660-CourseRepository-Fall-2026/tree/ea14cc9fe851263dab33c744fbd57ff822cae046/lectures/week-13/L13a)

We rerun the original L13a and L13b daily SPY examples from the pinned course revision (Supplementary Table S15). The script checks the standardized fourth central moment minus three against StatsBase on each growth-rate path and records the sample dates, group sizes and mean pathwise excess kurtosis in `results/notebook-spy-kurtosis.csv`. For the new single-asset comparisons we use the same estimator on each path and take the arithmetic mean over each group of 100 paths (Table 4 and Supplementary Tables S3 and S6). For fitted replay settings we then average over searches.

The current manuscript does not use the severity rule. The files for the earlier comparison of forced-tail episodes with that rule remain here. The script `episode_rules.jl` draws 100 paths per group and writes the four `results/episode-rules-*.csv` files. The functions in `severity_rule.jl` estimate and simulate the severity rule. The script `episode_rules_figure.py` draws the figure. The file `results/severity-rule-grid.csv` holds the 144 screened settings, copied from the SIAM volatility study, which contains the search script `spy_conditional_magnitudes.jl`. The severity paths start at seed 4300001 for training, 4800001 for 2025 and 5300001 for partial 2026.

## Sector-balanced portfolio

The portfolio in Table 6 and Supplementary Table S9 holds four stocks from each of 11 sectors, with equal weights restored daily. Each holding-period observation sums the daily basket log changes for 21 consecutive trading days. Adjacent observations overlap by 20 days and each evaluation starts a fresh window. The Julia constant `HOLDING_DAYS` sets the horizon for all portfolio comparisons. The eligible universe is the 453 stocks with complete 2016–2024 histories. Within each sector we sort by the hexadecimal SHA-256 digest of the ASCII string `JumpHMM-5660/` followed by the ticker and keep the first four. The public membership file is `results/sector-portfolio-holdings.csv`. The 491-stock fixed fits and 453-stock rolling fits each supply the 44 corresponding stock paths. All three copulas are fitted to the full 44-stock joint distribution. Each method generates 40 markets per fixed-fit window and 1,000 markets per rolling test year. The Julia constant `ROLLING_REPLICATIONS` in `rolling.jl` sets the second number. The frozen-fit benchmarks and all five rolling fits share the same portfolio membership.

The fixed-period results include 66 within-sector and 880 across-sector correlation errors averaged separately within each market, the frequency of simultaneous daily losses, basket autocorrelations and excess kurtosis, and 21-trading-day basket losses. Supplementary Table S24 gives holdings, sector-level portfolio losses and 20-day block-bootstrap intervals. Its final panel changes ticker selection using roster numbers 1 through 20 appended to the hash prefix, each followed by a slash. The same 40 factor markets are scored for every roster in a period. The delivered CSV files contain membership and individual market scores for every alternative roster. For each model, Supplementary Tables S9 and S25 compare the observed fifth percentile of 21-day portfolio log growth with the individual simulated markets. The tables report the median, the 10th and 90th percentiles across the market-level fifth percentiles, and the count strictly below the observed value. Table S25 uses the fit from the five calendar years preceding each test year. Running `sector_portfolio.jl` with no arguments regenerates every fit. Use `fixed`, an evaluation year from 2021 through 2025, or `rosters` to regenerate that comparison. The results files retain individual simulation seeds.

The historical block benchmark uses all 44 stocks from each sampled date. It draws consecutive growth rates from the fixed or rolling training window. The primary block is 21 trading days. Supplementary Table S27 also shows 10 and 42 days. The file `results/portfolio-history-blocks.csv` contains the seed and all scores for every length and fit. The 21-day holding period and training cutoff match the other generators.

Supplementary Table S26 resamples 2,263 aligned training days in 21-day blocks, then fits all 491 stocks on each of 100 histories. The resampling index is shared by stock growth rates, SPY and the four economic changes. The code groups rows by stock availability for estimation and counts only genuine within-block transitions for each factor and residual. It keeps the original state count, jump settings and holding cutoff. Each refit uses the same 40 seeds per period as the original fit. The file `results/portfolio-refits.csv` contains 8,000 scored markets. Use `portfolio_resampling.jl history` or `portfolio_resampling.jl refit` to run either experiment on its own.

## Updating the fit through 2025

Run `julia --project=. -t auto portfolio_refresh.jl` to evaluate the 491-stock model through November 24, 2026. Each fit generates 200 markets with 225 daily growth observations. All fits use the same seeds, 7661 through 7860. The first 40 reproduce the seed set for the manuscript. The score is the percentage of stock-pair days on which both stocks fall below their own daily fifth percentiles in the history being scored. The experiment also records the existing 44-stock portfolio scores using its original 21-day training cutoff. [Summary](results/portfolio-refresh-summary.csv) · [Individual market scores](results/portfolio-refresh-2026.csv)

The expanding window compares 2016–2024 with 2016–2025. The five-year window compares 2020–2024 with 2021–2025. Full fits on 2020–2025 and 2021–2024 isolate the effect of including 2020 or 2025. A full fit re-estimates all stock loadings, shared-factor covariance, state boundaries, transition matrices and emission locations and scales. All fits retain the state count, Student-t degrees of freedom, jump settings, ticker roster and simulation initialization used in the paper. The 2026 stock observations enter only the evaluation.

For the HMM component comparisons, we express the additional 2025 observations in the original factor coordinates and residuals. We keep the original state boundaries and update the transition probabilities and their stationary distribution, the emission locations and scales, or both. For the five-year update we also remove the 2020 observations before estimating those parameters. The factor comparisons replay the original coordinate and residual draws while replacing the stock loadings, the factor mean and Cholesky matrix, or both. The component effects can interact. Full fits also re-estimate the state boundaries and the residual histories.

The appended 250 daily growth rates include the change from the December 31, 2024 close to the January 2, 2025 close. For economic changes on these dates we use the four ALFRED series as archived on December 31, 2025. Each price date takes the latest nonmissing level on or before that date. Both endpoints of the first change come from the same vintage. Earlier growth rates retain the paper's archived training inputs. The November 2026 stock roster makes these retrospective comparisons conditional on which companies survived. [Aligned economic inputs](fred-levels-2025-asof-20251231.csv) · [ALFRED](https://alfred.stlouisfed.org/) · [DGS10](https://alfred.stlouisfed.org/graph/alfredgraph.csv?id=DGS10&cosd=2024-12-01&coed=2025-12-31&vintage_date=2025-12-31) · [T10YIE](https://alfred.stlouisfed.org/graph/alfredgraph.csv?id=T10YIE&cosd=2024-12-01&coed=2025-12-31&vintage_date=2025-12-31) · [DCOILBRENTEU](https://alfred.stlouisfed.org/graph/alfredgraph.csv?id=DCOILBRENTEU&cosd=2024-12-01&coed=2025-12-31&vintage_date=2025-12-31) · [DTWEXBGS](https://alfred.stlouisfed.org/graph/alfredgraph.csv?id=DTWEXBGS&cosd=2024-12-01&coed=2025-12-31&vintage_date=2025-12-31)

## Comparing training windows across evaluation years

Run `julia --project=. -t auto annual_windows.jl` for the 2022 through 2025 comparisons. For each evaluation year, both models use the same stocks and the same 200 seeds. One training window starts in 2016 and the other covers the preceding five calendar years. Each ends on the last close of the preceding year. Eligibility requires 100 finite growth rates in the shorter training window. The original 44 portfolio holdings enter every year, and the panel includes 489, 490, 491 and 491 stocks, respectively. Prices and membership come from the retrospective practicum extract.

The file `fred-levels-annual-vintages.csv` gives the four economic levels on each training price date, grouped by year-end vintage. For each series, the ALFRED graph CSV uses its series ID, a start date of December 1, 2015 and an end date and vintage date of December 31 of the specified year. We took the latest nonmissing level dated on or before each close and computed changes within that vintage. The 2026 diagnostic above uses its separate dated input. [ALFRED historical vintages](https://alfred.stlouisfed.org/)

The study scores the median stock and the daily rebalanced 44-stock portfolio on signed growth, growth magnitude and excess kurtosis. For each market we compare the distribution of its overlapping 21-day cumulative portfolio log changes with the observed distribution by sorting each set of changes and averaging the absolute gaps. We also retain the fifth percentile and the full panel's daily joint-loss frequency. Run `python annual_window_tables.py` after the annual and 2026 experiments to write Tables S28–S30. The difference intervals in Table S29 resample paired simulation seeds within each year and fit comparison. [Per-market scores](results/annual-window-markets.csv) · [Annual summaries](results/annual-window-summary.csv)
