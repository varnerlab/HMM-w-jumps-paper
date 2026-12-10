# How the April manuscript informed the revision

The April 2 manuscript proceeds from the observed behavior of one asset to a model of its daily growth rates, then asks what else is needed for several assets to move together. The revision uses that progression with the current experiments. The jump simulations, calibration and benchmarks all use the 2016–2024 SPY closing-price fit. Figure 1 preserves the earlier stylized-facts illustration, and Supplementary Table S6 reports excess kurtosis from the original SPY examples. [April manuscript, arXiv v2](https://arxiv.org/pdf/2603.10202v2) · [Revised manuscript](../arxiv-paper/Paper_v1.pdf)

## December 10 manuscript

The abstract, Related Work, Methods, Results, Discussion, Conclusion and the two appendices now follow the same prose revision as the Introduction. Related Work returns to April’s progression from volatility models to regime duration and then to dependence among assets. Methods develops the direct-count estimator before extending a simulated SPY path to market, economic and sector exposures. It distinguishes selecting paths to study a realized episode from keeping all draws to estimate its frequency and fit the two hyperparameters.

The SPY Results now follow the observed growth rates through the no-jump comparison, the cost of increasing frequency or duration, and the eight-generator benchmark. On the stock panel, correlations, individual stock distributions and simultaneous losses give separate tests of the factor extension. The Discussion returns to the distinction between designing a stress scenario and estimating how often it occurs. Appendix A relates the duration rule to long-run tail visits, and Appendix B explains how each benchmark generates a path and what the copulas preserve when they reorder it.

## Section comparisons

| April section | What the previous draft did | What the revised text takes from April |
| --- | --- | --- |
| Abstract | Reported the experiments and their main estimates. A reader had to infer how the HMM was fitted and why the episode comparison mattered. | Opens with the requirements of a stress test, describes quantile labeling and transition counting, then interprets the two groups of 100 SPY paths. The panel result compares market-only and sector specifications with the residual treatment held fixed. |
| 1. Introduction | Introduced volatility clustering and common stock movements, with little guidance on how to read the four panels of the opening figure. | The December 10 revision restores April’s opening and three-paragraph structure. It reads the four SPY panels together, explains why an extreme move and a persistent volatile spell pose different modeling problems, and develops the single-asset experiment before extending it to shared factors across 491 stocks. |
| 2.1. Stylized facts and parametric models | Combined volatility models and jumps in a single literature paragraph. | Starts with constant-volatility geometric Brownian motion and distinguishes the size of a price jump from volatility after the jump. Gaussian GARCH can generate unconditional excess kurtosis through changing conditional variance. |
| 2.2. Hidden Markov models and regime switching | Defined emissions and durations briefly. | Explains why residence in one ordinary state is geometric and how a spell can last across different tail states, including opposite signs. This motivates the comparison with a semi-Markov model. |
| 2.3. Synthetic data and neural generators | Introduced the recurrent benchmark in Methods, without the corresponding discussion of sequence generation. | Restores the connection to learned temporal dependence and explains what the 50-day recurrent benchmark tests. The account of financial adversarial networks reflects the authors’ reported results on clustering. [FIN-GAN study](https://www.sciencedirect.com/science/article/pii/S0378437119307277) |
| 2.4. Factor models and multi-asset extensions | Surveyed factors, dynamic correlations and copulas together. | Uses the single index to move from one market history to several stocks. Explains how the same set of simulated values for each stock can give different dependence between stocks when the ranks are paired differently. |
| 3. Methods, data and estimation | Defined the generators before the reader encountered the price histories. The state-counting procedure was clearest in the pseudocode. | Introduces the price series first. Explains how a Laplace partition labels the observed history, why direct counts then estimate the transition matrix, and how a simulated state yields a continuous growth rate. The boundary convention and sparse-state rules follow the current implementation. |
| 3. Methods, jump duration, tuning and validation | Gave the trigger, duration and two calibration errors, with several sampling conventions to keep track of. | Distinguishes an ordinary extreme emission from a forced tail visit. Explains what can change when a path is shuffled, why paths without episodes inform calibration, and how the tail tolerance selects among tested settings. The grid and POETs use the current two objectives. |
| 3. Methods, multi-asset extension | Began with the full factor equation. | Builds intuition from one shared SPY path and stock-specific residuals before introducing economic and sector factors. The general factor model and its identification and simulation algorithms remain the main extension. |
| 4. Empirical Study, observed facts | Listed moments for three periods near the start of Results. | Connects Figure 1 with Table 1 and explains how the observed tail weight and persistence differ across periods. The matched no-jump and realized-episode experiments immediately follow. |
| 4.1. Hyperparameters and state resolution | Reported the Pareto front and sensitivity estimates, while mainly referring the reader to SI for resolution. | Keeps April’s question about what the two parameters contribute. The state-count control now has a finding in the text. Figure 5 and Tables S5, S7 and S10 document the finite search, the effect of duration, and variation across draws. |
| 4.2. In-sample distribution and temporal dependence | Gave the eight-model comparison in Table 2 and discussed only a subset of the benchmarks. | Uses resampling and GARCH to show what the two accuracy measures reward. Places the recurrent and semi-Markov comparisons alongside the two HMM variants, and interprets the matched emission control. |
| 4.3. Out-of-sample performance | Reported 2025 and 2026 estimates and episode incidence. | Uses the short horizons to show how conditioning changes the answer. In 2026, mean excess kurtosis across all jump-enabled draws exceeded the observed value. The mean across paths selected to contain an episode fell below it. |
| 4.4. Multi-asset extension | Reported the four-asset and 491-stock results in separate tables. | Explains why all three copulas give the same marginal distance on each replication while producing different correlations and joint losses. Table 3 covers the four assets through November 2026. Table 4 then tests what the shared factors contribute across 491 stocks. |
| 5. Discussion | Interpreted the trade-offs within each experiment. | Restores April’s distinction between an unconditional market history and a stress scenario selected to contain an episode. Connects the four-asset comparison to joint-loss risk and discusses fixed parameters, the short observed histories and the surviving-stock roster. |
| 6. Conclusion | Opened with the full-panel result and returned to SPY. | Follows the argument in the order the reader encountered it. How large moves cluster within a stock comes first, then how losses coincide across stocks. |
| End matter and references | Documented the data, lecture artwork, package and contributions to the general factor revision. | Uses April’s distinction between the model package and the paper’s reproduction repository. The contribution statements describe the present work. Earlier references were restored where the expanded literature discussion uses them. |

## Supplementary material

| April supplement | Treatment in the revised manuscript |
| --- | --- |
| S1. Fitted model internals | Methods and Algorithm 1 explain occupancy, transition counting and the ordinary chain. April’s numerical residence times apply to its own fit. |
| S2. Grid-search landscape | Figure 5 and Tables S5, S7 and S10 give the two-dimensional trade-off and independent simulation checks. Methods explains the difference between April’s written all-path algorithm and its episode-conditioned implementation. |
| S3. State resolution | Table S1 and the SPY Results compare 40, 60, 100 and 200 ordinary states at the same episode settings. |
| S4. Algorithms | Algorithms 1 and 2 give single-series identification and simulation, including the continuous draw from each simulated state. Algorithms 3 and 4 give the corresponding procedures for the general factor model. The calibration objectives and search procedure are in Methods. |
| S5. Cross-asset generalization | Table S2 and Results distinguish fitting NVDA, JNJ and JPM individually from extracting the same stocks from a joint simulation. Each direct fit uses the SPY episode settings. |
| S6. Copula details | Appendix B recovers April’s explanation of rank reordering, including what it preserves and how reordering can change timing. The fitting description follows the implemented multivariate correlation of rank scores and the vine’s Kendall-based ordering and pair-family selection. |
| S7. All paths and jump-containing paths | Figures 3–4 and Table S3 show what happens on the matched 100-path groups. Tables 2 and S10 retain all draws. Appendix A connects the distinction to the long-run occupancy of tail states. |
| S8. Single-index panel | Tables 4, S4, S8 and S9 evaluate stock distributions, explained variance, correlations and losses on the 491-stock panel. The residual-resampling single index provides the historical comparison. |
| S9. Emission law and semi-Markov control | The training Results interpret the control in Table S1, which changes the emission law on identical episode-state sequences. Table 2 uses the current eight-state semi-Markov comparator with empirical durations. |
| S10. Metric definitions | Methods explains the KS and Wasserstein distances, excess kurtosis, lagged dependence, stock-pair error and joint losses using the estimators that produced the tables. April’s binary test pass rates and unused histogram metrics remain identifiable as April results. |

The prose revision preserves the existing numerical tables, simulation outputs and figure artwork. The price convention in Figure 1 and the history behind the close-to-close SPY example are identified separately in Methods. The empirical claims about the comparison of copulas apply to the four selected assets.

## December 9 reading and verification

Independent first-time readers reviewed the one-paragraph abstract and four-paragraph introduction. They asked which paths entered calibration, which lag defined the reported SPY correlation, which factor comparison supported the sector claim, and which history supplied each stock's fifth-percentile threshold. The revisions identify each of those choices. In the final reading, the remaining minor observation concerned the phrase “training simulations.” It refers to 40 simulations evaluated against the observed training history. These readings apply to the December 9 text. The December 10 revision returned the Introduction to April’s three-paragraph structure.

| Reading of the opening | Blocked understanding | Slowed the reader | Minor |
| --- | ---: | ---: | ---: |
| Previous draft | 0 | 6 | 3 |
| First revision | 0 | 5 | 4 |
| Second revision | 0 | 3 | 2 |
| Third revision | 0 | 2 | 1 |
| Fourth revision | 0 | 1 | 1 |
| Fifth revision | 0 | 2 | 1 |
| Sixth revision | 0 | 0 | 1 |
| December 9 manuscript | 0 | 0 | 1 |

The December 9 abstract compared correlation errors of 0.074 and 0.035 with the residual-generation method held fixed. The earlier 0.069 is the single index with resampled residuals and remains in Table 4. That abstract also identified the 25 calibration lags and the November 24 cutoff. The number of sectors is given in Methods.
