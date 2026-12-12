# arXiv replacement

## Title

Variance-Corrected Multi-Asset Equity Simulation with Hybrid Hidden Markov Marginals

## Authors

Abdulrahman Alswaidan, Jeffrey D. Varner

## Abstract

The build synchronizes the submission text with the typeset abstract and enforces arXiv’s 1,920-character limit. [Plain-text abstract](abstract.txt) · [arXiv metadata guidance](https://info.arxiv.org/help/prep.html#abstracts)

## Comments

56 pages, 7 figures, 4 main tables, 21 supplementary tables and 4 algorithms. Compares 100 paths without jumps with 100 paths that each contain an episode. Extends the generator to 491 stocks using a general factor model. Includes Gaussian and Student-t GARCH, single-index and copula benchmarks, rolling portfolio evaluations and uncertainty intervals.

## What changed from the posted September version

The title follows the posted September version. The revision retains its SPY stylized-facts figure and adds the CHEME 5660 schematic and SPY experiments. It fits market, economic and sector factors on the updated practicum panel and simulates both the common factors and the stock-specific residuals. Figure 5 and Table S10 report the trade-off between volatility clustering and excess kurtosis using all simulated SPY paths. They compare grid and POETs settings and evaluate the frozen 10% choice in 2025 and through November 24, 2026. Table S5 compares three tail tolerances and checks the 10% selection on ten independent simulation batches. Table S7 varies duration at a fixed trigger probability. Table 2 compares nine SPY generators, and Table S3 gives the two groups of 100 paths with jumps disabled or a realized episode. Table S6 reproduces the original daily SPY excess-kurtosis results with their path counts and sampling dates. [Posted September version](https://arxiv.org/abs/2603.10202v3)

## Comparison with the April single-index version

The April paper used three main tables for observed SPY growth rates, the eight-generator SPY comparison and multi-asset dependence, respectively. The update follows that sequence and adds a fourth table for the general factor model on 491 stocks. [Posted April version](https://arxiv.org/pdf/2603.10202v2)

The December 10 manuscript restores April’s progression from the behavior of SPY to joint losses in a portfolio. The Methods distinguish the 100 paths selected to contain an episode from the unfiltered paths used for calibration. The Results and Discussion follow both questions through the 2025 and partial 2026 comparisons. The section-by-section comparison also tracks where the ten parts of April’s supplement are addressed. [Comparison of the two manuscripts](../audits/2026-12-09-v2-prose-comparison.md)

| April table | What it established | Where to find the current evidence |
| --- | --- | --- |
| 1 | The observed size, shape and serial dependence of SPY growth rates, and the limits of simple distributional fits. | Table 1 compares observed SPY growth rates in three periods with Gaussian and Laplace training fits and reports normality and serial-correlation tests. Figure 1 retains the earlier volume-weighted example. |
| 2 | How jump and no-jump SPY paths compared with historical resampling, Gaussian, Laplace, GARCH, recurrent-network and semi-Markov generators. | Table 2 places both HMM variants alongside seven benchmarks and scores every draw. Figures 3–4 and Table S3 give the separate 100-path groups with jumps disabled or a realized episode. Table S1 gives the no-jump and Gaussian-emission controls. |
| 3 | How three copulas and a single index reproduced individual growth-rate distributions and dependence among SPY, NVDA, JNJ and JPM. | Supplementary Table S14 retains the April four-asset comparison. Table 3 compares the six dependence models and a historical block benchmark on 44 stocks, four per sector, in training, in 2025 and through November 24, 2026. Table 4 compares the factor models across 491 stocks. Table S8 reports within-sector, across-sector and joint-loss results. |
| T1 | Whether changing the state count altered single-asset distribution and persistence scores. | Table S1 compares 40, 60, 100 and 200 states on both horizons. Each tail occupies five percent of states, and the jump probability and duration stay fixed across resolutions. April used six resolutions and retuned the jump parameters. |
| T2 | Whether separate univariate fits worked for NVDA, JNJ and JPM as well as for SPY. | Table S2 fits the stocks individually and reports observed and simulated excess kurtosis, distribution distances and error in the autocorrelation of absolute growth rates. These direct fits are distinct from stocks extracted from a joint market. |
| T3 | How the single-index loadings, fitted variation and distributional fit varied across 424 assets in training and 417 in 2025, including ETFs. | Table S4 reports the share of growth-rate variance explained by each factor specification and the median gain within a stock. Table 4 compares the empirical-residual single index, the modeled-residual market and the general factor model on the same stocks. Table S4 gives the sector breakdown, the single-index coefficients and their fit using observed 2025 SPY growth rates. |
| T4 | How emission shape and the duration mechanism affected SPY tails and persistence. | Table S1 compares Gaussian and Student-t draws on the same episode state sequences. Table 2 includes the eight-state empirical-duration semi-Markov benchmark. Table S9 separately evaluates the resulting stock moments under each factor specification. |

The April and current scores use different price conventions, fitting windows and sample sizes. For the practicum comparison we scored 100 single-asset paths per group and 40 joint markets per specification and horizon. The new tables report distribution distances and the spread of simulation outcomes. April also reported KS and Anderson–Darling pass rates, histogram Hellinger distances, quantile-envelope coverage and standard errors. Its autocorrelation metric used a longer lag window and a different aggregation across paths. The current calibration compares ensemble mean correlations at 25 lags with the observed curve. The head-to-head comparison scores each path separately at those lags. The semi-Markov comparator uses observed state durations, whereas April fitted duration distributions. The numerical scores should therefore be compared within each study.

## Shared scientific content

The arXiv manuscript and its inline supplement contain the analyses for the journal submission. Any benchmark added during journal preparation also enters this source, its results and its reproduction instructions. Table 2 includes Student-t GARCH. Tables 3 and 4 include the partial 2026 histories, and Table 3 tests losses over 21 trading days. Table S11 compares signed- and absolute-growth autocorrelations. Tables S12–S14 retain the four-asset comparisons and uncertainty estimates. Table S15 gives the 44 holdings, sector-level outcomes, uncertainty and results on 20 alternative rosters. Table S16 reports five rolling 44-stock evaluations. Tables S17 and S18 quantify variation across refitted markets and sensitivity to historical block length. Tables S19 and S20 compare expanding and five-year fits in four earlier evaluation years. Table S21 separates the effect of including 2020 from that of adding 2025 when scoring joint losses in partial 2026.

## Submission files

The source archive contains the reachable LaTeX, all seven figures, the bibliography and the synchronized abstract. The pdfLaTeX entry point is `Paper_v1.tex`. Run `make source` in this directory to rebuild. [Manuscript PDF](Paper_v1.pdf) · [arXiv source archive](HMM-w-jumps-arxiv-source.tar.gz)
