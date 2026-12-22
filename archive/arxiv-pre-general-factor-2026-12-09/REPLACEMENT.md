# arXiv replacement metadata

Existing record: https://arxiv.org/abs/2603.10202. This package is prepared locally; posting a replacement is a separate action.

## Open check before posting (added November 19, 2026)

The 378-stock universe counts two firms twice. It holds both share classes of Fox Corporation (`FOX`, `FOXA`) and of News Corp (`NWS`, `NWSA`), for example in `code/downstream-evaluation/results/jump-ablation/asset-means.csv`. Alphabet appears once, as `GOOG`.

The CHEME 5660 L13b sector factor example keeps one ticker per firm, using the CIK number in the S&P 500 sector table. That rule drops `FOXA` and `NWSA`.

Decide whether to rerun on 376 stocks or to state the duplicate firms in the Methods. A rerun changes the 378 in the abstract, `abstract.txt`, the Comments, and the Methods.

## Title

Multi-Asset Equity Simulation with Jump Hidden Markov Factors

## Authors

Abdulrahman Alswaidan; Jeffrey D. Varner

## Abstract

Synthetic multi-asset equity data must reproduce each stock's heavy tails and volatility clustering and the dependence that makes stock losses coincide. We combined heavy-tailed hidden Markov generators for the market, for sector factors, and for each stock's residual after its market and sector contributions. A jump-duration mechanism that extended visits to extreme-return states improved volatility clustering for the broad-market exchange-traded fund with ticker SPY, at a small cost in distributional fit. Jump episodes lowered the sample kurtosis of simulated paths, but we showed that changing state occupancy leaves the polynomial tail exponent of the Student-t emission mixture unchanged, so lower kurtosis did not mean thinner tails. We tested the construction on 378 United States stocks in 11 sectors, fitted on 2014 to 2024 and evaluated on a 2025 holdout. The factor composition kept per-stock variance and heavy tails close to simpler compositions, and its sector factors matched the training variance of an equal-weight stock basket, which compositions with independent residuals understated by about four percent. Every method overstated how often pairs of stocks fell below their first percentiles on the same day, and the sector factors increased that excess within sectors. Enabling the SPY jump settings in the market, sector, and residual layers improved training volatility clustering but worsened it in 2025 and raised generated variance. The construction supplies heavy-tailed joint trajectories with sector co-movement, while joint tail losses and layer-specific jump settings still need calibration. Code, cached inputs, result summaries, and instructions for fitting the models accompany the paper.

The identical plain-text abstract is in `abstract.txt` (1892 characters, 279 words), below arXiv's 1920-character limit. Guidance checked November 16, 2026: https://info.arxiv.org/help/prep.html#abstracts

## Comments

63 pages, including supplementary analyses. Substantially revised: market, sector, and own-residual JumpHMM construction; polynomial-tail preservation under jump episodes; single-asset and multi-asset tail diagnostics; factorial jump-layer comparisons on a common 378-stock universe; 2025 holdout and joint-loss checks. The earlier variance-corrected composition is retained in the Online Appendix.

## Files and processing

Upload `HMM-w-jumps-arxiv-source.tar.gz`. The top-level source is `Paper_v1.tex`; use pdfLaTeX. The archive contains the complete reachable source and figure closure, the generated bibliography, local style, and synchronized plain-text abstract.

The package is built with `make source`. Validate the archive in an empty directory with shell escape disabled. Inspect arXiv's processed PDF and metadata before final submission.

The current manuscript is authoritative. Historical JFDS and JDIQ trees have not been automatically synchronized. The previous arXiv source and PDF are preserved in `../archive/arxiv-2026-09-28/`.
