# Simulated peer review

**Manuscript:** A Hidden Markov Model with a Replay Buffer for Multi-Asset Equity Simulation (91 pages, commit `e8ee208`)
**Date:** 23 December 2026

These reviews were written by Claude, which also helped prepare the manuscript, so they do not replace an independent reading. The usual panel for this review is in metabolic engineering. For this paper the reviewers are experts in synthetic financial data, financial econometrics and competing simulation methods.

Numbers cited to a table or section come from the manuscript. Numbers marked **[check]** were computed for this review from the saved SPY fits, with 1,000 paths of 2,263 days per generator. They are single runs and are not in the manuscript.

| SPY training, 2016–2024 **[check]** | Observed | HMM-NJ | Replay model | Student-t GARCH | Blocks, 21 days | Blocks, 126 days |
|---|---:|---:|---:|---:|---:|---:|
| Clustering error, lags 1–25 | | 0.258 | 0.056 | 0.068 | 0.151 | 0.049 |
| Excess kurtosis, mean / median path | 11.8 | 12.0 / 10.8 | 9.6 / 8.8 | 22.2 / 13.8 | 9.8 / 11.0 | 9.7 / 10.9 |
| KS distance | | 0.019 | 0.048 | 0.039 | 0.019 | 0.025 |
| Calm months (%) | 38.3 | 12.1 | 37.6 | 38.7 | 34.9 | 35.0 |
| Months of nearly equal-sized moves (%) | 0.9 | 0.0 | 14.5 | 0.1 | 0.2 | 0.2 |
| Large moves repeated within five days (%) | 62.9 | 39.0 | 74.3 | 73.4 | 58.6 | 62.6 |
| 21-day fifth percentile (%) | −6.27 | −7.39 | −5.77 | −5.69 | −6.75 | −6.52 |
| Skewness, median path | −0.84 | −0.81 | −0.30 | 0.03 | −0.75 | −0.82 |
| Correlation of growth with later absolute growth, mean of lags 1–5 | −0.119 | −0.025 | −0.012 | 0.001 | −0.096 | −0.115 |

---

## Reviewer 1 (moderate): synthetic financial data and stress testing

### Summary
The paper adds a buffer of recent states and a reversal term to a 100-state hidden Markov generator of daily equity growth. It tests the generator on SPY, 44 single stocks, a 44-stock portfolio and a 491-stock panel. The method is sound and the reporting is unusually candid, but the abstract and conclusion leave out two results that a user would need.

### Strengths
1. The buffer-length result is clear and useful. Eq. (5) shows why the state shares do not depend on the buffer length, and Table 3 confirms it. Large moves stay between 6.33% and 6.49% of days, while the share repeated within five days falls from 84% to 40%.
2. The controls in Table 7 separate the change in the one-day distribution, the copying of states and the buffer length. Few papers in this area test their own mechanism this way.
3. Table 5 scores every model on all criteria for SPY, 44 stocks and the portfolio, and reports where the GARCH models do better.
4. The test with earlier index lists (Supplementary Table S43) addresses survivorship directly and includes First Republic Bank.

### Weaknesses
1. **The abstract and conclusion omit the stock-correlation result.** The title promises multi-asset simulation, but the replay model roughly doubles the training error in stock-pair correlations, from 0.035 to 0.068, and raises it from 0.133 to 0.158 in 2025. It lowers the error from 0.224 to 0.184 in 2026 (Table 8). The Discussion mentions only the training values, inside the limitations paragraph. *Fix:* add one sentence to the abstract and one to the conclusion.
2. **"Came closer to the observed losses" is an average, and it reverses in the most severe year.** In 2022 the replay median was 4.76 percentage points from the observed loss, against 2.21 for the original JumpHMM (Table 6). The abstract says that every model understated the worst year, but not that the new model did so by more than the old one. For a paper that opens with stress tests, this matters. *Fix:* say "on average" and state the 2022 result in the abstract.
3. **The fixed daily distribution is shown only for the buffer without the reversal term.** Eq. (5) applies to the shocks, and the recommended model includes the reversal term. *Fix:* add the result for the full model. It appears to hold in practice: for buffers of 1 to 126 days, volatility stayed between 18.0% and 18.2% and large moves between 6.2% and 6.5% of days **[check]**.
4. **The advice on which version to use is scattered.** Perfect recall suits portfolios and imperfect recall suits single paths, but the reader must combine the Discussion with Appendices B and G. *Fix:* give the recommendation in one short paragraph or a small table.

### Questions for the authors
1. Which version should an analyst use to stress one stock, and which to stress a portfolio?
2. Is a one-day buffer enough for users who care only about 21-day portfolio losses?

### Requested analyses
1. Repeat Table 3 with the reversal term included.

### Minor comments
1. The same model is called "HMM-WJ" and "original JumpHMM", and Table 4 labels the replay model "HMM replay". Use one name for each.
2. The text inside Figure 3 is roughly 60% of the caption size. Enlarge it or split the figure.
3. Supplementary tables are first cited out of order (S11, S6, S42, S15).

### Recommendation
**Minor Revision**

---

## Reviewer 2 (hard): financial econometrics

### Summary
The authors compare a copying Markov chain with GARCH models and report better clustering and tail weight in training, mixed results later, and smaller portfolio errors than constant-mean GARCH. The experiments are extensive. Several comparisons, however, depend on choices that favor the replay model, and two standard features of equity returns are never scored.

### Strengths
1. The replay settings are chosen without using kurtosis or 21-day losses, and the paper says that part of the clustering advantage comes from the fit (Section 4.2).
2. The GARCH benchmarks are tested under two fitting rules, several starting variances and with the reversal term (Supplementary Tables S4 and S5).
3. The uncertainty of the observed losses is resampled, and the paper states that six values cannot rank the models (Section 3.6 and Supplementary Table S40).

### Weaknesses
1. **Simulated skewness and the leverage effect are not reported.** Table 1 gives SPY's skewness (−0.84), but no table gives a simulated value. The mirror rule pulls the state shares toward symmetry, so the cost is predictable. HMM-NJ reproduces the skewness (−0.81), while the replay model gives −0.30 and the buffer alone −0.17 **[check]**. Volatility also rises after losses in SPY, with a mean correlation of −0.119 over lags 1–5, against −0.012 for the replay model **[check]**. The constant-mean GARCH models also miss both features. *Fix:* report both statistics for every generator and name them as limitations.
2. **The SPY kurtosis claim depends on using the mean.** The abstract says that the replay model matched SPY's tail weight more closely than GARCH fitted by likelihood. In Supplementary Table S4 the median excess kurtosis is 14.28 for that Student-t GARCH and 8.09 for the replay model, against 11.82 observed, so the median favors GARCH. The result for the 44 stocks is solid, since the median path was also closer for 41 of them. *Fix:* rest the claim on the 44 stocks and state that the SPY result reverses with the median.
3. **The advantage over constant-mean Student-t GARCH depends on early 2020.** The daily reversal coefficient comes mostly from that year. Without it, the replay model's miss is 2.37 (Supplementary Table S35), larger than the 2.29 of constant-mean Student-t GARCH. Section 4.3 compares the 2.37 only with the 2.67 of the buffer alone. The buffer alone also loses to that model, 2.67 against 2.29. *Fix:* state the 2.37 against 2.29 comparison in Section 4.3.
4. **The reversal term conflicts with the stated goal.** The abstract asks for little correlation between consecutive days, and the buffer alone gives −0.011 for SPY. The reversal term restores −0.115, although the observed value without 2020 is −0.010. For the portfolio in later periods, the simulated lag-one correlation is −0.120 against −0.024 observed. *Fix:* justify using all training days for this coefficient, or make the estimate without 2020 the main setting.
5. **The clustering comparison mixes fitting criteria.** The replay settings minimize an autocorrelation error, while GARCH maximizes a likelihood. Gaussian GARCH tuned on Eq. (9) reaches a clustering error of 0.062, against 0.082 by likelihood and 0.056 for the replay model **[check]**. The tuned model then gives 64% calm months against 38% observed, and a fifth percentile of −4.1% against −6.3%. Tuning did not help Student-t GARCH. *Fix:* include this comparison. It supports the paper's argument that GARCH ties persistence to the daily distribution.
6. **Table 4 uses too few paths for the differences it reports.** The clustering error of Student-t GARCH is 0.061 with 100 paths (Table 4), 0.068 with 1,000 (Table 3) and 0.072 with 2,000 (Supplementary Table S4). That spread exceeds the 0.006 gap to the replay model. *Fix:* use at least 1,000 paths per generator and give simulation errors.

### Questions for the authors
1. Why do the yearly simulations start from long-run conditions? The buffer could start with the last *n* training days, and GARCH with its last fitted variance.
2. Would separate probabilities for a state and its mirror recover the skewness without creating correlation in signed growth?

### Requested analyses
1. Add an asymmetric GARCH model, such as GJR-GARCH, to Tables 4 to 6.
2. Repeat the yearly portfolio test with each model started from conditions at the end of training.
3. Report skewness and the leverage correlation for SPY, the 44 stocks and the portfolio.

### Minor comments
1. One paragraph of Section 4.3 reports more than 20 numbers. Move most of them to the tables.
2. The factor model is attributed partly to a course lecture and a problem set [49, 50]. The published sources [18–20] are enough.

### Recommendation
**Major Revision**

---

## Reviewer 3 (very hard): competing simulation methods

### Summary
The paper proposes a lag-copying Markov chain and calls it a replay buffer. The authors acknowledge the closest earlier models, but they omit the simplest competitor from the SPY comparison. That competitor matches or beats the proposed model on most of the paper's own training criteria.

### Strengths
1. The link to mixture transition distribution and discrete autoregressive models is stated openly (Section 2.2), and the claim of novelty is limited to the use of the copying rule.
2. The paper reports the model's main artifact, measures it at several cutoffs and explains its cause (Section 4.1 and Appendix G).
3. Negative results are reported, including the largest clustering error of ten generators in 2026.

### Weaknesses
1. **There is no block bootstrap in the SPY comparison.** The resampling column of Table 4 draws single days, which destroys clustering by design. Blocks of 126 days give a smaller clustering error than the replay model (0.049 against 0.056), a smaller KS distance (0.025 against 0.048), closer median kurtosis, repeat frequency, skewness and 21-day losses, and almost no months of equal-sized moves **[check]**. The replay model is closer only on calm months. The result depends on block length, since 21-day blocks give a clustering error of 0.151. Historical blocks appear in the paper only for the portfolio, in the supplement. *Fix:* add block resampling at several lengths to Table 4, and argue for what blocks cannot do: change how soon large moves recur, and produce daily values that are not in the record.
2. **The buffer length, the paper's central idea, adds little to portfolio accuracy.** A one-day buffer supplies 0.79 of the 0.93-point improvement and the length only 0.14, with a range that includes zero (Table 7). With one day the model is an ordinary first-order chain with matrix (1 − *p*)**T** + *p***K**. The paper says this in the Results, but the title and introduction still lead with memory. *Fix:* present the length as a control for scenario design, and credit the portfolio gain to copying.
3. **The preferred version is the one with the larger artifact.** For SPY, 13.6% of simulated months have nearly equal-sized moves, against 0.9% observed. Imperfect recall reduces the share to 7.4%, with a slightly smaller SPY clustering error (0.052 against 0.055) and smaller stock-pair errors in training (0.043 against 0.068) and 2025 (0.140 against 0.158). It is worse on the portfolio miss (2.43 against 2.19), portfolio clustering and the 2026 pair error. Perfect recall was kept mainly for the miss, measured on the periods used for evaluation (Appendix B). *Fix:* show both versions side by side on all criteria in the main text.
4. **The case for 100 states is weak.** Of the 1,978 transitions observed for SPY, 1,736 occurred once (Appendix G). With 20 states the clustering error is 0.058 against 0.055, the artifact is smaller (11.0% against 13.6%), and the 21-day fifth percentile is closer to the observed value (Supplementary Table S33). The portfolio miss is larger, at 2.39 against 2.20. *Fix:* justify 100 states with these numbers in the main text, or adopt fewer.
5. **Every evaluation period was seen during development.** The paper says so, and the median training year, which uses no model, misses by 2.30 against 2.19. The authors can do better now, without waiting for new data, because they use no prices from before 2014. *Fix:* see the first requested analysis.
6. **Factors do not become volatile together.** The magnitudes of the factor coordinates have an average correlation of 0.15, and up to 0.39, but the model draws them independently (Appendix G). *Fix:* test a common volatility state for all coordinates, or resample the coordinates jointly in blocks as a benchmark.

### Questions for the authors
1. What can a user do with the replay model that block resampling cannot do?
2. How often does a simulated path contain a day more extreme than any in the training record, and are those days plausible?

### Requested analyses
1. Freeze the model and its settings, then test it on SPY or sector funds from before 2014, scoring all criteria on fitting and later windows.
2. Add block resampling at 21, 63 and 126 days to Table 4, for training and both later periods.
3. Test a shared volatility state for the factor coordinates and report stock-pair errors.

### Minor comments
1. The index lists come from Wikipedia page versions. Check a sample of the changes against S&P announcements.
2. The availability statement should say that the Alpaca prices cannot be redistributed, and that readers need their own access to repeat the test of Supplementary Table S43.
3. The comparison with an earlier SPY example (Supplementary Table S15) does not support any claim and could be cut.

### Recommendation
**Reject, with resubmission encouraged.** The missing benchmark and the lack of an unseen test period are both fixable.

---

## Summary of actionable items

### Priority 1: statements to correct before posting (text only)

| # | Change | Where | Raised by |
|---|---|---|---|
| 1 | State that without the 2020 reversal the replay miss (2.37) exceeds that of constant-mean Student-t GARCH (2.29) | Section 4.3, Discussion | R2 |
| 2 | Rest the tail-weight claim on the 44 stocks, and say that the SPY result reverses with the median | Abstract, Sections 4.1 and 5 | R2 |
| 3 | Say that the portfolio improvement is an average, and that the replay model was further from the 2022 loss than the original JumpHMM | Abstract | R1 |
| 4 | Report the larger stock-correlation errors | Abstract, Conclusion | R1 |

### Priority 2: short analyses that close clear gaps

| # | Analysis | Status | Raised by |
|---|---|---|---|
| 5 | Block resampling of SPY at several block lengths | Training values above; later periods to run | R3 |
| 6 | Skewness and the leverage correlation for every generator | SPY training values above; stocks and portfolio to run | R2 |
| 7 | Buffer lengths with the reversal term included | Values above; add to the text or Table 3 | R1 |
| 8 | GARCH tuned on Eq. (9) | Values above, from a coarse grid; refine | R2 |
| 9 | At least 1,000 paths per generator in Table 4 | To run | R2 |

### Priority 3: larger studies for the journal version

| # | Study | Raised by |
|---|---|---|
| 10 | Frozen model tested on prices from before 2014 | R3 |
| 11 | Asymmetric GARCH benchmark | R2 |
| 12 | Yearly tests started from conditions at the end of training | R2 |
| 13 | Shared volatility across factor coordinates | R3 |
| 14 | Perfect and imperfect recall side by side on all criteria, and the choice of 100 states | R3 |

### Priority 4: presentation

| # | Change | Raised by |
|---|---|---|
| 15 | Present buffer length as a scenario control and credit the portfolio gain to copying | R3 |
| 16 | One paragraph on which version to use for which purpose | R1 |
| 17 | One name per model, larger text in Figure 3, supplementary tables in citation order | R1 |
| 18 | Fewer numbers in Section 4.3, and published sources in place of course materials | R2 |
| 19 | Data-access statement for Alpaca prices, and a check of the Wikipedia lists | R3 |
