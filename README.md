# A Hidden Markov Model with a Replay Buffer for Multi-Asset Equity Simulation

The [arXiv manuscript](arxiv-paper/Paper_v1.pdf) adds a replay buffer and a reversal term to JumpHMM, a 100-state hidden Markov model of daily growth rates. The buffer stores the states of recent simulated days. With a fitted probability, the replay model returns to the state of a random day in the buffer or to the mirror of that state across the median. At a fixed replay probability, the length of the buffer changes how soon large moves recur without changing how often they occur in the long run. The reversal term partly offsets each simulated growth rate against recent growth. The replay model has no jump episodes.

The manuscript uses the replay model as the daily generator of the CHEME 5660 general factor model, which simulates SPY, four economic series, 11 sector factors and growth rates for all 491 stock tickers in the Fall 2026 practicum panel. It compares the 21-day losses of a 44-stock portfolio, rebalanced daily, under the original JumpHMM, the replay model, Gaussian and Student-t GARCH and a three-state hidden Markov model, in each year from 2021 through 2025 and in 2026 through November 24. The comparison is retrospective, because these periods were known before the replay model was chosen. The average absolute difference between the simulated and observed fifth percentiles was 3.58 percentage points for the original JumpHMM and 2.19 for the replay model. Gaussian and Student-t GARCH gave 2.81 and 2.29 with a constant mean, and 2.08 and 1.89 with the same reversal term as the replay model. On the training history, the replay model reproduced the volatility clustering and excess kurtosis of SPY and of most of 44 stocks from 11 sectors more closely than either GARCH model with a constant mean. In 2025 and 2026 the GARCH models reproduced the clustering of most of these stocks more closely. Every generator understated the losses of 2022. Control simulations showed that most of the gain from the buffer came from returning to recent states at all, and that little came from the buffer length.

The supplement holds the variant with imperfect recall, the earlier choice of jump settings, the analyses with the original generator and the additional analyses of December 2026, which test how the results depend on single modeling choices. The [reproduction instructions](code/general-factor/README.md) identify the training data, the package sources and the scripts for the figures and tables, and [JumpHMM.jl](https://github.com/varnerlab/JumpHMM.jl) 0.9.0 provides the replay buffer and the reversal term.

The [arXiv submission notes](arxiv-paper/REPLACEMENT.md) give the title, authors, abstract and comments for a new arXiv submission. Running `make source` in `arxiv-paper` builds the PDF and packages the LaTeX source and figures. The manuscript builds on the jump-episode generator of [arXiv:2603.10202](https://arxiv.org/abs/2603.10202).

The [draft before the replay buffer](https://github.com/varnerlab/HMM-w-jumps-paper/tree/5ba3e74/arxiv-paper) used the original JumpHMM as the generator of every factor and stock residual. The [own-sector revision](archive/arxiv-pre-general-factor-2026-12-09/) used an own-sector model on 378 stocks, and its experiments are in [code/arxiv-revision](code/arxiv-revision/). The [September revision](archive/arxiv-2026-09-28/) and historical JFDS and JDIQ work retain their original experiment environments.

This material was inspired by [CHEME 5660: Quantitative Finance for Scientists and Engineers](https://github.com/varnerlab/CHEME-5660-CourseRepository-Fall-2026) at Cornell University.

## Historical experiment directories

```
.
├── arxiv-paper/                    # LaTeX preprint with inline SI
│   ├── Paper_v1.tex                # Main document
│   ├── References_v1.bib           # Bibliography
│   └── sections/                   # Section files (intro, methods, results, etc.)
│       └── figs/                   # Compiled figures (PDF)
│
└── code/
    ├── spy-experiment/             # Core SPY single-asset experiments
    ├── baseline-comparison/        # Six-generator benchmark (Table 2)
    ├── other-ticker-experiment/    # Cross-asset evaluation (NVDA, JNJ, JPM) — Online Appendix S5
    ├── sim-experiment/             # Multi-asset Single-Index Model extension
    └── gbm-experiment/             # Geometric Brownian Motion baseline
```

## Historical experiments and scripts

### `code/spy-experiment/` — Core SPY analysis

The primary experiment directory. All scripts begin with `include("Include.jl")`.

| Script | Description |
|--------|-------------|
| `Include.jl` | Environment setup, package loading, random seed (`1234`) |
| `Fig1-Empirical-Motivation-SPY.jl` | Figure 1: Empirical stylized facts (distribution, Q-Q, ACF plots) |
| `Fig3-Model-Internals-SPY.jl` | Figure 3: Fitted CDF, transition matrix heatmap, residence times |
| `Fig4-Replot-SPY.jl` | Figure 4: Simulated vs. observed path comparison |
| `Fig6-Statistical-Validation-SPY.jl` | Figure 6: KS/AD p-value distributions and ACF envelope |
| `GARCH-Benchmark-SPY.jl` | GARCH(1,1) benchmark comparison |
| `HMM-Parameter-Sweep.jl` | Grid search over (epsilon, lambda) hyperparameters (Figure 5) |
| `OoS-Validation-SPY.jl` | Out-of-sample validation on 2025 data (249 trading days) |
| `Table1-Descriptive-Stats.jl` | Table 1: Descriptive statistics for SPY excess growth rates |
| `Table2-SEs.jl` | Table 2: Standard errors for GARCH/HMM-NJ/HMM-WJ metrics |
| `Table3-Sensitivity-ACF-MAE.jl` | Table 3: State resolution sensitivity (N = 30, 60, 90, 100, 150, 200) |
| `Table3-Diagnostics.jl` | State occupancy health checks for Table 3 |

### `code/baseline-comparison/` — Full six-model benchmark

Computes all metrics (KS pass rate, AD pass rate, excess kurtosis, ACF-MAE, Wasserstein-1, Hellinger distance, novelty, diversity, coverage) for six generators: Bootstrap, Gaussian, Laplace, GARCH(1,1), HMM-NJ, and HMM-WJ. Produces the complete Table 2 (in-sample and out-of-sample panels).

| Script | Description |
|--------|-------------|
| `Include.jl` | Environment setup (references `spy-experiment/data/` for shared data) |
| `Baseline-Comparison.jl` | Full Table 2 computation across all 6 models and all metrics |

### `code/other-ticker-experiment/` — Cross-asset evaluation (Online Appendix S5)

Fits standalone HMM-NJ and HMM-WJ models to individual equities with distinct risk profiles and evaluates distributional and temporal fidelity.

| Script | Description |
|--------|-------------|
| `Include.jl` | Environment setup |
| `Multi-Ticker-Evaluation.jl` | Grid search + full evaluation for NVDA, JNJ, JPM (Table S5) |

### `code/sim-experiment/` — Multi-asset Single-Index Model extension

Propagates the SPY factor path to a 424-asset universe using the Single-Index Model.

| Script | Description |
|--------|-------------|
| `Include.jl` | Environment setup |
| `SIM-Multi-Asset-KS.jl` | In-sample KS pass rates for 424 assets |
| `SIM-Multi-Asset-KS-OoS.jl` | Out-of-sample KS pass rates |
| `Fig7-Multi-Asset-SIM.jl` | Figure 7: Multi-asset pass rate distributions (in-sample) |
| `Fig7S-Multi-Asset-SIM-OoS.jl` | Figure 7 supplement: out-of-sample |
| `Table4-Multi-Asset-Stats.jl` | Table 4: Summary statistics across the asset universe |

## Installation

### Prerequisites

- [Julia](https://julialang.org/downloads/) (v1.10 or later recommended)

### Setup

1. Clone this repository:
   ```bash
   git clone https://github.com/varnerlab/HMM-w-jumps-paper.git
   cd HMM-w-jumps-paper
   ```

2. Each experiment directory has its own `Project.toml` and `Manifest.toml`. Scripts must be run with the project activated using `--project=.`. The recommended approach is to run scripts directly from the repo root, specifying the project path:
   ```bash
   julia --project=code/spy-experiment code/spy-experiment/Table1-Descriptive-Stats.jl
   ```
   Or `cd` into the experiment directory first:
   ```bash
   cd code/spy-experiment
   julia --project=. Table1-Descriptive-Stats.jl
   ```
   On first run, `Include.jl` will automatically install all dependencies (including `JumpHMM.jl` and `VLQuantitativeFinancePackage` from GitHub) if no `Manifest.toml` is present.

3. Alternatively, run scripts interactively in the Julia REPL with the project activated:
   ```bash
   cd code/spy-experiment
   julia --project=.
   ```
   ```julia
   julia> include("Table1-Descriptive-Stats.jl")
   ```

### Key Dependencies

The historical experiments depend on [`JumpHMM.jl`](https://github.com/varnerlab/JumpHMM.jl), which provides HMM construction (`fit`), jump parameter tuning (`tune`), simulation (`simulate`), decoding (`decode`, `forward_filter`), and validation (`validate`). Market data is loaded via [`VLQuantitativeFinancePackage.jl`](https://github.com/varnerlab/VLQuantitativeFinancePackage.jl). Both are installed automatically by `Include.jl`.

Other notable packages: [`ARCHModels.jl`](https://github.com/s-broda/ARCHModels.jl) (GARCH benchmark), [`HypothesisTests.jl`](https://github.com/JuliaStats/HypothesisTests.jl) (KS/AD tests), [`Distributions.jl`](https://github.com/JuliaStats/Distributions.jl) (Laplace fitting), [`JLD2.jl`](https://github.com/JuliaIO/JLD2.jl) (data serialization), [`Plots.jl`](https://github.com/JuliaPlots/Plots.jl) / [`StatsPlots.jl`](https://github.com/JuliaPlots/StatsPlots.jl) (figures).

## Reproducing the historical results

Each experiment directory is self-contained with its own `Project.toml` and `Manifest.toml`. Always use `--project=<dir>` or run from inside the directory with `--project=.`. The recommended order:

1. **SPY core analysis** — precomputed results are already stored in `data/*.jld2`; re-run individual scripts to regenerate figures or tables:
   ```bash
   julia --project=code/spy-experiment code/spy-experiment/Table1-Descriptive-Stats.jl
   ```
2. **Baseline comparison** — references data from `spy-experiment/data/`:
   ```bash
   julia --project=code/baseline-comparison code/baseline-comparison/Baseline-Comparison.jl
   ```
3. **Cross-asset evaluation** (NVDA, JNJ, JPM):
   ```bash
   julia --project=code/other-ticker-experiment code/other-ticker-experiment/Multi-Ticker-Evaluation.jl
   ```
4. **Multi-asset SIM extension**:
   ```bash
   julia --project=code/sim-experiment code/sim-experiment/SIM-Multi-Asset-KS.jl
   ```

### Data Files

Precomputed results are stored as JLD2 files in each experiment's `data/` directory:

| File | Contents |
|------|----------|
| `spy-experiment/data/HMM-WJ-SPY-N-100-daily-aggregate.jld2` | Fitted HMM model for SPY (N=100) |
| `spy-experiment/data/HMM-Parameter-Sweep-SPY.jld2` | Grid search results over (epsilon, lambda) |
| `spy-experiment/data/GARCH-Benchmark-SPY.jld2` | GARCH(1,1) benchmark results |
| `spy-experiment/data/OoS-Validation-SPY.jld2` | Out-of-sample validation results |
| `sim-experiment/data/SIMs-SP500-01-03-14-to-12-31-24.jld2` | Fitted Single-Index Models for 424 assets |
| `sim-experiment/data/SIM-Multi-Asset-Results.jld2` | Multi-asset in-sample results |
| `sim-experiment/data/SIM-Multi-Asset-Results-OoS.jld2` | Multi-asset out-of-sample results |
| `sim-experiment/data/SP500-GICS-Sectors.csv` | GICS sector classifications |

## Citation

If you use this code or framework in your research, please cite:

```bibtex
@article{alswaidan2026replay,
  title={A Hidden Markov Model with a Replay Buffer for Multi-Asset Equity Simulation},
  author={Alswaidan, Abdulrahman and Varner, Jeffrey},
  year={2026}
}
```

## License

This project is provided for academic and research purposes.
