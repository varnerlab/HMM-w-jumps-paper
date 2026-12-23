# Referee report on the replay-buffer manuscript

**A Hidden Markov Model with a Replay Buffer for Multi-Asset Equity Simulation**

Abdulrahman Alswaidan and Jeffrey D. Varner | 23 December 2026 | 69-page arXiv draft

## 01 / Major revision before submission

> The clearest experiment is buried on page 67. The replay buffer can change how quickly large shocks recur while keeping the stationary distribution of a single shock fixed. The portfolio experiment changes several other things at once. It cannot yet tell us how much that timing control is worth.

### What survives scrutiny

I recovered the fifth percentile of 21-day portfolio log returns from closing prices in all six periods. The average absolute errors in Table 4 check out. Replay with reversal reduced the original JumpHMM's error from 3.58 to 2.19 percentage points. The result survives removing any one period. Both GARCH benchmarks with reversal also beat replay on this measure after every omission.

The scientific problem is attribution. The draft moves from a valid property of the shock process to an explanation of portfolio losses after filtering, refitting and aggregation. The property applies to changes in buffer length at fixed replay probability. The portfolio comparison turns replay on, estimates that probability and sometimes changes the series being fitted. The distinction matters even when the fitted emission parameters stay the same.

### Three decisions that should drive the revision

**Lead with the controlled experiment.** Put Eq. (4) and the evidence in Table S29 together, then carry the same control into the portfolio. Explain where the model fits among higher-order Markov models. Review sections 02 and 03 give the argument and the missing experiment.

**Make stress performance visible.** The worst observed year is the one year in which the original generator's median came closer than replay's. The replay distribution still generated comparably severe years. Show the median, range and tail rank together. Sections 04 and 05 quantify the distinction.

**Put the failures beside the successes.** All 100 replay histories behind Figure 3 had more months of nearly equal moves than SPY did. The typical simulated stock loses much of the observed training persistence. Sections 06 through 10 explain why these failures deserve space in the main paper. Section 15 gives the editing sequence and section 17 a proposed figure.

### What I would accept

A focused methods paper could stand on the timing result, a controlled portfolio comparison and a candid retrospective evaluation. A claim of predictive advantage would require fresh evidence. The current comparisons can still teach a reader which features the generator preserves and which ones it sacrifices.

## 02 / Name the model and locate the novelty

**Manuscript pp. 1-7, 17 and 19 | Related Work 2.2, Eqs. (3)-(4), Discussion**

### The closest mathematical comparison is missing

Jacobs and Lewis [29] give useful intuition about copying. The reinforcement-learning analogy [30] says little about the probability law. With episodes disabled, the state process has an exact representation as a generalized mixture transition distribution model. Let T give ordinary transitions, p the replay probability and n the buffer length. Under perfect recall, K = (I + M)/2 weights the identity I and the mirror permutation M equally. The next label j then has the following probability.

> P(next = j | history) = (1 - p) T[last, j] + (p/n) sum over the last n states k of K[k, j]. Repeated states contribute once per occurrence.

Lag one receives both the ordinary and replay terms. Combining the two contributions at lag one gives a mixture of lag-specific transition matrices. The older lags all have weight p/n and the same mirror kernel. Explain what this restriction buys and how it supports the stress experiment.

Compare [Berchtold and Raftery, section 3.1](https://sites.stat.washington.edu/raftery/Research/PDF/berchtold2002.pdf#page=8) on lag-specific matrices and [Zheng, Kottas and Sansó](https://arxiv.org/abs/2010.12696) on stationary transition mixtures. These references establish the surrounding model class. They do not by themselves establish priority for this particular mirror rule or equity experiment.

### Use the right state and the right observation

For n greater than one, yesterday's label alone generally cannot determine tomorrow's distribution. The ordered buffer is a first-order Markov state. Jumps also require a remaining duration. With reversal, the observed return additionally depends on the preceding deviation and running total. The 100 labels still index the emission laws, but readers should learn the difference before the ordinary HMM tuple on p. 5.

Use a single notation for the raw Student-t draw, the mean-corrected shock and the final growth rate. With reversal on, the fitted bins describe shocks. The abstract currently describes bins of growth rates throughout. A more precise title would be **Controlling the timing of large equity moves with a replay buffer**.

### Correct the claim about the companion paper

On p. 17 the discussion attributes the failure of the original discrete-state model to emission shape in [15]. [The cited paper's Introduction](https://arxiv.org/html/2606.23492v1) explicitly discusses the low-state-count Rydén comparison. Its outcomes and baselines differ from this portfolio experiment. Describe the three-state fit here as an adaptation and remove the implication that [15] diagnosed this 100-bin generator.

## 03 / Isolate the effect of memory

**Manuscript pp. 2-3, 7, 15, 17, 19 and 67 | Eq. (4), Table 4, Table S29**

### The balance argument works within a precise scope

At stationarity each buffer position has the same marginal law. Averaging the conditional rule in section 02 gives Eq. (4) without assuming the positions are independent. If the averaged kernel has a unique stationary vector, it fixes the marginal weights for every n. With T, p, the recall kernel and emissions fixed, the mean correction is fixed as well. This reasoning covers the no-jump shock process. A finite warm-up approximates stationarity. The reversal filter can make the output marginal depend on the order of shocks.

**Promote Table S29.** Count an absolute daily log change above 2% as a large move. At p = 0.8, extending the buffer from 5 to 126 days took five-day recurrence from 84.1% to 40.0%. The pooled daily frequency stayed between 6.33% and 6.49%. The observed recurrence was 62.9%. A ten-day buffer reproduced calm months relatively well but repeated large moves too often. A 21-day buffer nearly matched recurrence and missed the calm-month share by 8.6 points. That is a useful, interpretable tradeoff.

### Switching replay on changes the one-day law

I reconstructed the unfiltered SPY fit from the training series. The figures below are stationary mixture calculations under the paper's emission convention, with jump episodes off.

| Replay probability | Annualized volatility | Excess kurtosis | Large moves |
|---|---:|---:|---:|
| 0 | 17.95% | 13.22 | 6.03% |
| 0.8 | 18.37% | 12.69 | 6.37% |

The state distributions differ by 0.0597 in total variation, half the sum of the absolute weight differences. Subtracting the mean shift cannot restore the variance or tails. These calculations concern SPY. They show why the portfolio attribution needs a test, without assigning a size to the portfolio effect.

### A control for the portfolio experiment

For each fitted coordinate and residual, keep p, T, the emissions and mean correction fixed. Compare the selected n against **n = 1** with no jumps or reversal. With perfect recall, the one-slot model has transition matrix (1 - p)T + pK and the same stationary marginal. Length has no effect at p = 0. Use the exact one-slot start in Simulate.jl lines 145-175 and document it in Algorithm 2. Also permute whole dates within each simulated market to preserve the exact daily cross-section while removing temporal ordering. Report both contrasts for recurrence, calm blocks and portfolio losses. Then reapply reversal separately and measure any change in the one-day law.

Until that test is available, attribute the change from 3.60 to 2.67 to enabling fitted replay as a whole. Remove the general claim on p. 2 that spreading variance evenly must deepen a fifth percentile. A quantile also depends on signs, drift and the shape of the mixture.

## 04 / Show what happened in the worst year

**Manuscript pp. 11-12, 15, 17-19 and 26 | Portfolio results and Table 4**

The target is the fifth percentile of overlapping 21-day log changes within one evaluation period. Each simulation produces its own fifth percentile. A model's central estimate is the median across 1,000 simulated markets. Replay estimates are then averaged over searches. These are comparisons of annual sample statistics. They do not measure next-month conditional risk or whether 5% of future holdings breach a forecast.

### The average rewards milder simulated losses

The observed column gives the realized statistic in percent. The remaining columns give the simulated median minus the observation in log percentage points. **Positive means the simulated loss was too mild.** Both GARCH columns and replay include reversal. The original JumpHMM has jumps and no reversal.

| Period | Observed | Original | Replay | Gaussian GARCH | Student-t GARCH |
|---|---:|---:|---:|---:|---:|
| 2021 | -2.06 | -5.34 | -2.61 | -2.91 | -1.78 |
| 2022 | -9.68 | +2.21 | +4.76 | +4.72 | +5.55 |
| 2023 | -5.40 | -3.65 | -1.45 | -0.85 | -0.28 |
| 2024 | -3.27 | -4.92 | -2.90 | -2.43 | -2.08 |
| 2025 | -5.20 | -3.45 | -1.29 | -1.57 | -0.97 |
| Partial 2026 | -5.00 | -1.91 | +0.12 | +0.02 | +0.66 |

Replay moved the median toward milder outcomes in all six periods. That helped five times. In 2022, the deepest observed period, switching from the original model to replay moved the median from -7.47% to -4.92%, farther from -9.68%. Student-t GARCH had the smallest average error and the largest 2022 understatement among these four. The draft mentions 2022. It should explain why the average and the stress-year comparison favor different choices.

### Did replay generate a 2022-like year?

Yes. The fraction of simulated fifth percentiles below the 2022 observation was 31.9% for the original model, 18.2% for replay, 8.6% for Gaussian GARCH and 8.0% for Student-t GARCH. Replay's central 80% range ran from about -13.05% to -2.08%, averaging its endpoints across searches. A reader concerned with plausible severe scenarios needs this information alongside the median.

**Revise Table 4.** Move the training columns into a second panel. Plot the observed statistic against medians and 10th-to-90th percentile spans by year. Include the observed rank for each generator. Section 17 shows one possible figure. Keep the signed convention consistent and call the outcome a lower-tail log return. A positive loss amount would require reversing the sign.

## 05 / Separate uncertainty from equivalence

**Manuscript pp. 10-16, 26, 34, 43 and 60 | Methods 3.6 and Tables 4, S1, S5, S22**

### Delete the rule that defines two estimates as close

On p. 12 a competitor counts as close if its value lies inside replay's 95% range. Swapping the reference model can change that decision. A noisier replay estimate earns more ties. On p. 16 the original model's 2026 pair error of 0.224 qualifies against replay's 0.184, while Student-t GARCH at 0.1636 falls just below replay's lower endpoint of 0.1644. The rule assigns scientific weight to an arbitrary boundary.

Report numerical differences. If practical equivalence matters, justify a tolerance in the outcome's units before comparing models and evaluate an interval for the difference. For simulation precision, resample common market indices jointly where the designs are paired. Separate variability across searches from uncertainty in an estimate averaged over searches. The paper's 400 draws mix individual searches and resampled markets while holding the observed years fixed.

### The observed targets are noisy too

Adjacent holdings share 20 of 21 days. Table S22 gives a 2025 observed interval from -7.35% to -1.35%. Table 4's much narrower ranges address a different question. I resampled complete 21-day outcomes in circular blocks of 20 end dates within each of the six periods, sharing each new observed target across models. I kept all fitted simulations fixed, computed errors within search and averaged the errors. The ranges give the 2.5th and 97.5th percentiles of differences in mean absolute error across 2,000 repetitions, in log percentage points.

| Replay with reversal minus comparator | Actual gap | Date sensitivity range |
|---|---:|---:|
| Original JumpHMM | -1.39 | -1.68 to -1.04 |
| Gaussian GARCH with reversal | +0.11 | -0.05 to +0.20 |
| Student-t GARCH with reversal | +0.30 | -0.02 to +0.48 |

The original-model contrast kept its direction. Both GARCH comparisons spanned zero, also with 10- and 40-date blocks. This diagnostic perturbs the observed outcomes only. The windows overlap, later fits remain fixed, and there are still only six periods. These ranges cannot establish a population ranking or equivalence.

### Evaluate interval width and coverage together

I applied the [Gneiting and Raftery interval score, section 6.2](https://sites.stat.washington.edu/raftery/Research/PDF/Gneiting2007jasa.pdf) to the central 80% intervals. It adds ten times the distance outside the interval to its width. Lower is better. Averaging within the manuscript's design gave **8.72 for Gaussian GARCH, 8.88 for Student-t GARCH and 10.27 for replay**, all with reversal. Replay covered 5.94 of six outcomes on average, aided by its wider ranges. Label this additional score exploratory and keep the original miss visible.

## 06 / Stress-test the tail comparison

**Manuscript pp. 1, 13-15, 17, 25-26, 40 and 69 | Tables 3, 4 and S31**

### The SPY Student-t GARCH fit is exceptionally persistent

Appendix E correctly identifies the failure of the stationary fourth-moment condition. There is a second problem. The unrounded estimates in garch-t-fit.csv give persistence alpha + beta = 0.99990726. In the paper's daily percentage units the implied unconditional annualized volatility is sqrt(252 times omega / (1 - persistence)), or **218.4%**, against 17.61% observed. Gaussian GARCH gives 18.45%. In the Table 3 training batch the median annualized volatility of the 100 finite Student-t paths was 20.54%.

A near-integrated volatility process can produce rare paths that dominate averages. Starting at the unconditional variance and discarding 1,000 days does not demonstrate that the distribution of path statistics is insensitive to initialization. Show at least two starting variances and warm-up lengths. Show enough digits to distinguish persistence from one and distinguish finite-path excess kurtosis from a population moment.

### A small change to the benchmark nearly erases one headline gap

I reproduced Table 3's Gaussian and Student-t GARCH training excess kurtoses and clustering errors path by path. I then took the SPY fit from factor-generator-garch.csv, which fixes the mean and variance at their sample values, and converted it back to daily percentage units. I retained the same 100 seeds, horizon and burn-in. Both GARCH versions below omit reversal. This sensitivity changes the mean constraint and variance treatment together.

| SPY estimate | Mean excess kurtosis | Gap to 11.82 | Clustering error |
|---|---:|---:|---:|
| Replay, Table 3 | 9.26 | 2.56 | 0.055 |
| Student-t GARCH, Table 3 | 20.48 | 8.66 | 0.061 |
| Student-t GARCH, targeted | 14.50 | 2.68 | 0.076 |

The lead on the kurtosis gap shrinks to about 0.12. The clustering comparison moves the other way. Keep the original result and specify the comparator in the abstract. Show the targeted fit alongside it. Report a matched set with and without reversal instead of citing one extra Gaussian signed error in the Table 3 caption.

### The portfolio mean also conceals extreme draws

For Student-t GARCH with reversal in Table 4, the 1,000 training markets had mean excess kurtosis 13.20, median 5.17 and maximum 1,679.59. The largest ten values supplied 29.9% of their sum. Add the median, central range and median absolute pathwise discrepancy. Inspect the highest observations for numerical or economic pathologies before attributing the mean to realistic tails. Retain valid extreme paths and explain what produced them.

## 07 / Put the SPY artifact in Figure 3

**Manuscript pp. 13-14, 18, 30, 33-35, 41 and 67 | Figure 3, Tables S1-S4 and S29**

### A calm month and a month of uniform moves are different

A calm block has annualized volatility below 10%. The other diagnostic in Appendix B flags a 21-day block if the standard deviation of absolute daily moves divided by their mean is below 0.45. A sequence of alternating large gains and losses can pass the second test while failing the first. Matching the share of calm months cannot rule out artificial repetition.

I counted flagged blocks among 107 complete, nonoverlapping blocks per training history. SPY had **one**. These are the first search's 100 histories per model, including the ten-day, p = 0.8 fit used in Figure 3. The middle 90% spans the 5th to 95th percentiles of the counts, rounded to whole blocks. The last column counts paths with at most as many flagged blocks as SPY.

| Generator | Median count | Middle 90% | At most one |
|---|---:|---:|---:|
| HMM without jumps or replay | 0 | 0-0 | 100 of 100 |
| Replay alone | 16 | 9-25 | 0 of 100 |
| Replay with reversal | 14 | 8-22 | 0 of 100 |
| Imperfect recall with reversal | 7 | 4-13 | 0 of 100 |
| Gaussian GARCH with reversal | 0 | 0-2 | 94 of 100 |
| Student-t GARCH with reversal | 0 | 0-1 | 100 of 100 |

This is a diagnostic on fitted histories. The threshold and discrepancy were examined during development. The zero counts are descriptive. They do not prove that matching SPY is impossible. The 100-search averages in Table S3 show the same discrepancy, with 13.6% of replay blocks flagged and 7.4% under imperfect recall, against 0.9% observed.

### Show the mechanism and its cost

Add a panel beside Figure 3D showing the distribution of within-block dispersion across thresholds and block starts. Cross-tabulate the flags with calm blocks. Record how many distinct mirror pairs occupy the buffer in flagged months. This tests the proposed explanation that copies crowd other states out. Give one flagged path and one typical path selected by a stated rule.

In Table S2, the allowed recall step changes together with p, from 0.80 at width zero to 0.95 at width twelve. At width three the flagged share actually rises from 15.1% to 17.4%. Hold n and p fixed in one experiment, then show the retuned variants in a second. Carry both to the portfolio. Even the preferred portfolio model produces 3.2% flagged training blocks against none observed.

## 08 / Say which outcomes shaped the model

**Manuscript pp. 1, 5, 10-12, 15, 18 and 34 | Design and limitations**

### The paper discloses selection after readers have seen the scores

Page 18 says the later periods informed development of replay and reversal. It also explains that adding episodes raised the portfolio miss in 97 searches out of 100. Page 34 says perfect recall won on that miss in all 100. Those are meaningful engineering decisions. The same six outcomes helped choose the preferred specification and measure its performance. Fresh search seeds do not create fresh observations.

Move this information into Methods before defining the score. Give the abstract a short retrospective qualifier. List what the training criterion selected, what the later comparisons influenced, and what was fixed by prior work. Reserve a future period or an untouched universe for claims about generalization. Lock the metric, universe, code and decision rule before that test. The methods result can stand without waiting for it.

### The sixth period changes the comparison

The first five evaluations use rolling five-year fits and 453 complete histories. The January 2 to November 24, 2026 evaluation uses a 2016-2024 fit with 491 stocks, omits 2025 from fitting and contains 205 overlapping holdings. The 2025 evaluation has 229. The gap, training length, stock universe and sampling variation all matter.

**Use the two existing 2025 fits.** Against -5.20% observed, replay with reversal gave -6.49% with the rolling fit and -4.98% with the nine-year fit. The mean absolute misses were 1.29 and 0.22 points. Changing the fitting design moves the comparison by more than the six-period gap to either GARCH benchmark. The two fits differ in both history and roster. Repeat the rolling design through 2026 on a common roster and show the fixed design separately.

### Explain who could have held this portfolio

The ticker rule is reproducible. The November 2026 index roster and the complete-history screen still look forward from earlier dates. Four stocks per sector also give just one residual mix. State that the experiment describes surviving constituents and a daily rebalanced portfolio, with price changes measured inside each evaluation window. Retain the fixed-extract disclosure on p. 5 and distinguish it from the annual vintages in Appendix D.

For a stronger application, repeat the alternative-roster check in Table S22 for replay and GARCH, include a broad index portfolio and show the distribution of paired differences. A claim about historically investable choices would also require point-in-time membership and inputs available on each fitting date. Keep the two questions separate.

## 09 / Test what the reversal term buys

**Manuscript pp. 7, 10-15, 17-18, 26, 41, 68-69 | Eq. (5), Tables S3, S30 and S31**

### Some checks also inform fitting

Page 10 correctly says the buffer search uses autocorrelation of absolute moves. The full model also estimates a one-day coefficient from signed returns and chooses a pull strength and decay using variance ratios at 10, 21, 42, 63 and 126 days. It aims to bring average shock variance ratios within each group toward one. Signed lag one and the 21-day variance ratio therefore have a different status from an unused training quantile. Qualify the claim that signed dependence remained available as a check.

### A lower miss can coexist with excessive reversal

The variance ratio compares the variance of a 21-day sum with 21 times daily variance. Values below one indicate less variance accumulation than under independent days. The table compares observed values with medians of simulated statistics, averaged across searches for replay.

| Series and statistic | Observed | Replay alone | Replay with reversal |
|---|---:|---:|---:|
| Training SPY variance ratio | 0.846 | 0.960 | 0.733 |
| Training SPY fifth percentile | -6.27% | -6.74% | -5.78% |
| 2022 portfolio variance ratio | 0.944 | 0.907 | 0.673 |
| 2022 portfolio lag-one correlation | +0.023 | -0.014 | -0.143 |
| 2022 portfolio annualized volatility | 21.90% | 16.44% | 17.18% |

For SPY, reversal takes the fifth percentile from one side of the observation to the other with little change in absolute error. The training portfolio variance ratio was 0.904 against 0.760 for replay with reversal and 0.918 for HMM-NJ. In 2022 replay with reversal combined too little daily volatility with too little variance accumulation. Both discrepancies point toward milder losses. They cannot identify the separate effects on a quantile.

### Run the two components separately

Compare neither term, the one-day term alone, the slower pull alone and both together on a common roster. Report daily volatility, lag one, variance ratios and signed quantile errors. Show a second fit with the one-day coefficient shrunk toward zero. SPY's signed lag one falls in magnitude from 0.117 to 0.010 when 2020 is removed. Report the group coefficients and the spread of the individual estimates as well as the single-asset fits in Table S31.

## 10 / Check the 491-stock panel

**Manuscript pp. 8-9, 12, 15-16, 27, 31-32, 42-44 and 54 | Figures 4-5, Tables S4-S6 and S16**

### The typical stock tells a different story from SPY

The replay results needed to extend Table S16 already exist. Each entry below summarizes stocks within a market, then markets within a fit by their medians. Replay entries average the resulting medians over searches. Lag one measures the correlation of consecutive absolute daily moves. Both generators use the general factor specification.

| Period and statistic | Observed | Original | Replay with reversal |
|---|---:|---:|---:|
| Training excess kurtosis | 11.60 | 4.33 | 4.11 |
| Training lag one | 0.231 | 0.119 | 0.104 |
| 2025 excess kurtosis | 6.60 | 3.20 | 1.86 |
| 2025 lag one | 0.122 | 0.097 | 0.064 |
| Partial 2026 excess kurtosis | 2.20 | 2.78 | 1.78 |
| Partial 2026 lag one | 0.043 | 0.081 | 0.046 |

Replay captures little more than a third of typical training excess kurtosis. It comes close on lag one in partial 2026. Include both results in Section 4.4. In the separate direct-fit experiment, replay applied to NVIDIA for partial 2026 produced a median 21-day fifth percentile of -15.69% against -26.45% observed and mean excess kurtosis of 3.2 against 22.4. Explain why fitting one stock directly in Table S4 is a different test from reconstructing it from shared factors and residuals.

### Locate the source of dependence

Whitening removes sample covariance across coordinates. Simulating coordinates and residuals independently also removes shared episodes of high volatility beyond those induced by mixing. Compare observed and simulated co-movement in squared coordinates and sector residuals. Reorder the Cholesky inputs once with SPY first and once with the sector block first. Figure 5 changes the inputs being fitted as well as the final mixing step.

Adding economic factors to mixed sector draws changes replay's pair error from 0.061 to 0.068 in training, 0.148 to 0.158 in 2025 and 0.222 to 0.184 in partial 2026. The incremental benefit depends on the period. Compare the full model with this simpler benchmark in the main text.

### Separate joint ranks from the severity of losses

In partial 2026 the median ratio of simulated to observed daily stock variance was 0.73, yet joint losses occurred on 0.93% of pair-days against 0.55% observed. Each path sets its own thresholds. Add joint breaches of fixed training cutoffs and a portfolio drawdown measure. Retain the joint date resampling in Appendix D. The 120,295 pairs share both names and shocks.

## 11 / Audit the 100-state fit

**Manuscript pp. 2, 5-7, 33 and 46 | Algorithms 1-2, Eq. (3), Appendix A and Table S8**

### Distinguish a training label from a latent state

The likelihood qualification on p. 6 is correct. Counting estimates transition probabilities conditional on assigned labels. Because the fitted Student-t emissions overlap, maximizing the likelihood of the observed continuous series would be a different problem. On p. 2 replace the claim that each day has a known state with a description of assigning each training observation a bin.

Under the ordinary stationary SPY fit, integrating each emission outside its source bin gives **15.34%** probability of crossing a boundary. The corresponding probability before mean adjustment at p = 0.8 is 15.27%. Mirroring the label does not guarantee the opposite sign or the same magnitude. Even a partition centered at zero can have asymmetric empirical means. Explain the mean adjustment through changed weights and fitted locations. Describe near-zero signed autocorrelation as an empirical result.

### Show how much data support each fit

SPY has 2,262 training transitions. They occupy 1,978 of 10,000 cells. The minimum, median and maximum row totals are 7, 23 and 40. Zero counts therefore impose many exact zero probabilities under ordinary transitions. The shortest stock history has 512 growth rates before filtering. Its residual generator fits the same number of bins.

Report the distribution of row counts, empty rows and fallback emissions across factors and residuals. Weight fallbacks by the probability of drawing those states. Compare mild transition smoothing and fewer states in the replay model. Table S8 varies state count in two earlier models. It cannot show whether replay is robust to sparse bins.

### Separate tail shape from scale inflation

Equation (3) assigns the sample standard deviation as the scale of a Student-t with five degrees of freedom. Page 6 acknowledges that this multiplies within-bin variance by 5/3. Multiplying scales by sqrt(3/5) instead matches the sample variance. In the unfiltered stationary SPY mixture, that single change lowers excess kurtosis from 13.22 to 9.27 at p = 0 and from 12.69 to 8.97 at p = 0.8. Report both conventions to isolate the contribution of emission scale.

**Bound the financial use case.** For a positive-scale Student-t log shock the positive tail decays polynomially. Exponentiating as in Eq. (2) gives an infinite mean gross return because exponential growth dominates that tail. Finite log quantiles remain well defined. Warn readers using simulated mean terminal wealth in optimization, an application mentioned on p. 2.

## 12 / Make the algorithms executable on paper

**Manuscript pp. 7-12, 33 and 35 | Algorithms 2-4 and Eqs. (5), (7) and (10)**

### Algorithm 3 changes the object it later tests

Line 15 replaces the factor coordinates Z and residuals U by shocks. Lines 17 and 23 then offer a choice between the series and its shocks. Line 20 still indexes U on the original dates to test for a deterministic residual. Inverting Eq. (5) removes the first observation. The dimensions and potentially the outcome of that test depend on how the reader interprets line 15.

**Correct order.** Keep the original arrays. Test each residual norm on its available dates before reversal. Assign zero to deterministic series. Estimate the two reversal groups on coordinates and eligible residuals. Initialize the running total to the first observed deviation and compute shocks from day two. Fit and tune on those shorter arrays. Return reversal parameters, means and deterministic flags explicitly. Specify which generators use this branch in the comparisons.

The code minimizes the mean over five horizons of the squared difference between the group-average shock variance ratio and one. Give the actual grid, stability restriction and tie rule. Averaging squared errors over series first would define another fit. See JumpHMM.jl/src/GeneralFactor.jl lines 69-82, Factory.jl lines 2100-2138 and Reversal.jl lines 101-126 and 253-379.

### Algorithm 4 needs two distinct initialization steps

Keep the buffer warm-up in Algorithm 2. For a requested H retained days with reversal, draw H + d shocks. Start the previous deviation and running total at zero, apply Eq. (5), add the training mean and discard d outputs. Use this rule for both factors and residuals.

Page 7 gives the minimum d, the ceiling of 5 divided by (1 - decay). Reversal.jl lines 151-221 can double it until the omitted variance fraction under independent shocks is at most 0.0001. Describe this as an initialization check. A jump can already be active on the first retained day after that discard. Limit Appendix A's ordinary start to the underlying simulation. Its Eq. (9) uses ordinary transitions after an episode and applies without replay.

### Distinguish the three autocorrelation errors

Label Eq. (7) as fitting on the mean curve through lag 126 with full-series centering. Section 3.6 evaluates the median of path errors using lagged-segment Pearson correlations through lag 25. Equation (10) takes the error of the mean Pearson curve through lag 25. Opposing deviations can cancel before the absolute value. Name the estimator beside each reported number. See Replay.jl lines 335-390 and the study's replay_single.jl.

## 13 / Give readers two simple controls

**Manuscript pp. 2, 12, 14-15, 17, 26, 41 and 61 | Introduction, Tables 4, S3 and S23**

### The sign of the timing effect can reverse

I permuted whole dates 1,000 times within each observed period, preserving the 44 stocks' joint daily moves. With equal weights restored daily, permuting the portfolio's daily log changes gives the same result. I recalculated the fifth percentile of overlapping 21-day returns for each permutation. The table shows log changes in percent. Each shuffling experiment uses that period's own realized distribution.

| Period | Observed | Shuffled median | Shuffled 10th to 90th |
|---|---:|---:|---:|
| 2016-2024 | -5.86 | -7.47 | -8.44 to -6.74 |
| 2021 | -2.06 | -3.66 | -5.75 to -2.24 |
| 2022 | -9.68 | -9.85 | -12.99 to -7.79 |
| 2023 | -5.40 | -4.59 | -6.57 to -3.10 |
| 2024 | -3.27 | -3.62 | -5.32 to -2.38 |
| 2025 | -5.20 | -6.09 | -8.66 to -4.33 |
| Partial 2026 | -5.00 | -3.96 | -5.73 to -2.72 |

Breaking the order deepens the training tail by 1.61 points at the median. In 2023 and partial 2026 it makes the median milder. Shuffling changes signed dependence and volatility clustering together. This is a check on the motivation for the model, with no forecasting interpretation. It cannot tell us how much of the difference comes from the replay mechanism.

### Ask what full simulation adds to a point estimate

For each target, I took the median of the annual observed fifth percentiles within its fitting years. This rudimentary estimate missed by **2.30 points**, against 2.19 for replay. It ignores the shorter 2026 horizon, inherits the same retrospective stock selection and supplies no simulated paths. It exposes how little separation the headline metric alone provides between a simple historical summary and a full market generator.

For a simulation control, use the 1,000-market historical block draws already available for 2021-2025. With 21-day blocks the average miss was 2.75 points against 2.60 for replay with reversal over exactly those years. Show interval scores too. Keep the separate fixed-fit results from 40 draws in Table S7 out of this comparison.

**Bring one counterexample forward.** In 2025 replay produced an SPY fifth percentile of -4.51% against -7.58% observed. HMM-NJ gave -6.58% in the same comparison. Use this example from Table S3 to separate daily clustering fit from multiweek downside accuracy.

## 14 / Correct the exhibits and cross-references

**Manuscript pp. 10-16, 25, 30-31, 35-36, 43, 46, 48-49 and 68**

### Table S8 omits the episode selection rule

The episode rows condition on a realized episode. The caption says each group has 100 paths and leaves that selection unstated. At every state count, retaining 100 paths took 179 candidates in training and 1,127 in 2025. In Table 3 only seven of 100 unconditional 2025 draws contained an episode. That distinction helps explain clustering errors of 0.196 in the 100-state episode row of S8 and 0.123 in Table 3.

**Suggested caption addition.** Each episode group retained the first 100 paths containing at least one forced day. This required 179 candidate paths in training and 1,127 in 2025 at each state count. Ordinary groups retained every path.

Edit validation-si.tex near line 62. See validation.jl lines 101-111 and episode-incidence.csv. Table S10 used a different batch, taking 173 and 1,053 candidates respectively. Also revise pp. 10-11. Appendix C changed both the inclusion rule and the objective, moving from a weighted sum to a constrained search over all draws. Calling this a repeat of the old selection obscures both changes.

### Figures 3 and 4

**Figure 3A and C.** The horizontal limits omit the observed annualized log growth rate of -28.75 per year. Extend the range or disclose clipping. Lags 56 and 73 are first entries into the white-noise band for a single observed curve and the mean simulated curve. Both leave again, last outside at lags 99 and 75 within the plot. Keep first-crossing language descriptive. Compare individual path crossings with the observation before interpreting spell lengths. See replay_figure.py lines 33-53.

**Figure 4A.** The bars show successive sector medians. In information technology, the economic increment is 41.36 minus 41.30, about 0.06 points. Page 15 quotes the median of stock-level gains, 0.40 points. Cite Table S11B for that result and the energy gain of 10.41. Label increments accurately or use separate dots for the three medians. See factor_comparison.py lines 23-43.

### Additional fixes

**Table S5.** Seventeen 126-day blocks use 2,142 days and omit the final 121. Specify that on p. 11 and repeat from the opposite end. **Table S30.** The two-standard-error statement uses a weighted lag approximation in signed_autocorrelation.jl. Explain how ratio_score differs from the finite-window ratio in window_ratio. **Figure S1.** Replace the star in report.py line 213 with a circle per house style and update the caption in jumps-si.tex.

## 15 / Rebuild the argument in revision order

**Manuscript pp. 1-4, 12-19 and Appendices B-G | Editing plan**

### First pass with existing evidence

**Abstract and introduction.** Lead with the question posed on p. 17. A first-order HMM can sustain long spells through persistent regimes. Attribute the short memory to this fitted chain. Replace the general claim about GARCH with the narrower statement that changing persistence can change tail weight. State the fixed-probability condition at the first mention of invariance. Here is a possible replacement for the performance claims in the abstract.

> In SPY simulations without jumps or reversal, varying buffer length at a fixed replay probability changed how soon large moves recurred while preserving the stationary distribution of daily shocks. In a retrospective comparison on a 44-stock portfolio, replay with reversal reduced the average error in the fifth percentile of 21-day log returns relative to our earlier model. Both GARCH models with reversal had smaller average errors. In simulations of SPY, replay often produced months of unusually uniform daily moves.

**Related work and methods.** Compress the general catalog on pp. 3-4. Use the space for the lag-mixture comparison, the model-selection history and one diagram tracing training data through reversal, replay and factor mixing. Distinguish all six evaluation periods from independent validation. Introduce the one-slot control when deriving the stationary result.

**Results.** Start with the fixed-probability experiment. Follow with the path artifact, the year-by-year portfolio comparison and the stock diagnostics. Use the saved portfolio clustering errors to qualify p. 15. Replay with reversal led in training at 0.087 against 0.144 for Student-t GARCH with reversal. Over the six later periods the average errors were 0.119 and 0.088, respectively. HMM-NJ also averaged 0.088. Anchor every comparison to a horizon.

### Second pass with targeted new runs

**Highest value.** Run the portfolio control with fixed daily distributions from section 03 and separate the two reversal components. Use identical dates and report how much the 2022 error changes. If memory does little at fixed marginal weights, present replay as a way to vary scenarios and remove the causal explanation of the portfolio gain.

**Next.** Check recall width, emission scaling, matched GARCH fits and more portfolios. Show which results survive. In the discussion, explain the tradeoff between typical losses, severe years and realistic paths once. End with the practical limitation. Keep the older jump, copula and window experiments in a clearly labeled supplement and bring Appendix F into the main argument. Pages 17-19 currently repeat much of the ranking.

## 16 / Reproduction record and open checks

**Reviewed version | arxiv-paper/Paper_v1.pdf | 69 pages | 23 December 2026**

### Evidence available in this checkout

The active PDF, linked source files and archived input data were the basis of this review. The PDF's SHA-256 begins 2ebafba3d4745ddb. The manuscript checkout was at f077f09 with local changes. All 19 package source files listed in the run record matched the adjacent JumpHMM.jl checkout. The plain-text abstract agreed with the manuscript. The review leaves the manuscript and submission files unchanged.

**To repeat the diagnostics**, run python audits/2026-12-23-replay-review/checks.py from the repository root. The script uses Python 3.11 or newer, NumPy, pandas and SciPy. Price reconstruction, date shuffling and observed-target resampling also need h5py and the practicum data. Set JUMPHMM_PRICE_DATA to the data directory if the sibling course checkout is elsewhere.

The script checks the input hashes, reconstructs all seven observed portfolio targets including training, and reproduces portfolio contrasts, observed-date sensitivities, SPY mixture calculations and path diagnostics. It also matches the two Table 3 GARCH training batches on pathwise excess kurtosis and clustering error before changing the fitting constraints. The additional analyses in this review are exploratory. I did not repeat the full production study or independently validate every supplementary cell.

### Make the published evidence easier to trace

**Clarify seed reuse.** In replay-search-statistics.csv.gz every SPY training statistic for replay with reversal has just two distinct values across 100 searches. The mean excess kurtosis is 9.2052 in 99 and 14.9721 in one. Page 10 explains the reused evaluation seeds. Repeat that point in Table 3 so 100 searches cannot be read as 10,000 independent paths.

**Distinguish scores from full draws.** The compact replay files store summaries across markets for each search. I could not verify from them that the worst 2026 pair error occurred in the most volatile market in every search, as p. 16 states. Export the two maximizing seed identifiers per search and state how ties are handled. On pp. 12 and 16 describe the error of the average matrix as a second diagnostic. Its difference from a median absolute error does not formally decompose bias and variation.

**Provide one clean rebuild recipe.** In code/general-factor/README.md, separate rebuilding tables from saved CSV files and generating them from scratch. Include the factor GARCH fits, generator and continuous-model simulation loops, panel run and correlation blocks. Name generator_study_tables.py, validation_tables.py and report.py beside their exhibits. Test in a clean results directory so existing files cannot conceal a missing stage.

## 17 / Portfolio losses by year

**Suggested exhibit for Section 4.3 | Four Table 4 generators | 44 stocks rebalanced daily**

![Observed and simulated fifth percentiles of 21-day log changes by year](portfolio-ranges.svg)

**Proposed caption.** Each market supplies a fifth percentile of overlapping 21-day log changes. The vertical line marks the observed value printed under each year. Dots show medians across 1,000 simulated markets and bars span their 10th to 90th percentiles. Below gives the share of markets with a lower fifth percentile than observed. We averaged each replay statistic over 100 searches. Replay and both GARCH fits include reversal. The original JumpHMM uses jump episodes without reversal.

The 2021-2025 simulations use the preceding five years of data. The asterisk marks the partial year through November 24, 2026, simulated from the 2016-2024 fit.

**Reading the comparison.** In 2021 the original model put 97.3% of its simulated outcomes below the observation. In 2022 the observed loss fell inside replay's displayed range and beyond both GARCH ranges. The replay median was too mild, yet 18.2% of simulated markets had a deeper fifth-percentile loss than the one observed.
