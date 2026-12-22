# Current arXiv experiments

This directory implements the November 2026 revision of the main arXiv paper. The package is JumpHMM 0.4.1 at commit `e5821a8085a98c07d61e41324dd51cd365bb8c15`. The committed manifest records its exact source tree. The older environments and results remain in their original directories.

## Reproduction

From the repository root, instantiate once:

```sh
julia --project=code/arxiv-revision -e 'using Pkg; Pkg.instantiate()'
```

Then run the scientific checks, single-asset diagnostics, factorial experiment, and reporting:

```sh
julia --project=code/arxiv-revision code/arxiv-revision/check_cache.jl
julia --project=code/arxiv-revision code/arxiv-revision/single_asset.jl
julia --project=code/arxiv-revision code/arxiv-revision/run.jl production
julia --project=code/arxiv-revision code/arxiv-revision/mechanisms.jl
julia --project=code/arxiv-revision code/arxiv-revision/test/runtests.jl
python3 code/arxiv-revision/report.py
make -C arxiv-paper source
```

Python reporting uses NumPy, pandas 2.2 or later, and Matplotlib. All generated manuscript text, tables, and figures go to `arxiv-paper/`. Run `python3 code/arxiv-revision/verify.py` to check block counts, input and output hashes, package provenance, and abstract synchronization.

The revision reads `universe.jld2`, `marginals.jld2`, `marginals-residuals.jld2`, the 2025 raw closing-price archive, and the frozen sector CSV from the original experiment directories. Follow `code/downstream-evaluation/README.md` to regenerate a missing fitted-model cache. It never overwrites those inputs. `HMM_PAPER_INPUT_ROOT` can point to an identical repository containing the inputs when running a staged copy.

`fit.jld2` is a regenerable local cache and is excluded from version control. The small CSV summaries, configuration, pinned manifest, scientific source, package-source hashes, and run records are the reproducibility deliverables. The raw individual multi-asset trajectories are reproduced from their recorded stream seeds; they are not all retained on disk.

## Protocol

The universe is selected from complete 2014-2024 training histories with recorded sector labels. All 378 eligible stocks have complete 2025 histories, and all comparison methods use those same stocks. The 45 excluded non-market assets and their reasons are listed in `results/universe-exclusions.csv`. Membership is not selected by simulated scores.

There are eight fixed-beta market/sector/own jump combinations, two additional beta-drift cases, and three comparisons: Gaussian residuals, independent residual-fit JumpHMM, and the earlier full-return hybrid. Enabled layers use the transferred SPY settings in `config.toml`; no setting is optimized on 2025. The Gaussian residual comparator still has a heavy-tailed simulated market factor.

The historical residual budget sets the own scale. Fitted component variance and jump occupancy can differ from historical component variance, so equality to observed variance is measured rather than assumed. Beta drift uses training rolling slopes and the 0.4.1 variance subtraction; the manuscript states its market-second-moment approximation.

Own centers are analytic stationary mixture means. This replaces the package's finite long-run centering estimate, while retaining the package's fits, scales, streams, and composition. It preserves random finite-path residual sums. The renewal formula and an occupancy simulation check are included in the source and manuscript.

Primary summaries include every trajectory. Separate active/inactive path and forced/ordinary step strata diagnose the mechanism. Tail curves and Hill diagnostics distinguish signed tails and use fixed training standardization. Hill reports alpha, the reciprocal of xi, at multiple thresholds. Population power-law tails are established from the model, not inferred from kurtosis or one finite-threshold estimate.

Uncertainty resamples entire universe replications, keeping all shared market and sector paths together. The 2025 sample was already examined in earlier work; the current historical comparison is not a new untouched holdout. Independent replications within this fitted model do not provide independent historical market periods.

The equal-weight diagnostic averages daily stock log growth rates. It is a geometric growth basket, not an exact discrete-time self-financing stock portfolio or a trading backtest.

Historical figure and table writers now default to `arxiv-paper/` as well. Set `HMM_PAPER_TARGET=jfds-paper` explicitly when regenerating a journal copy; no writer updates both trees automatically. These routing changes do not alter the historical simulation functions or frozen results.
