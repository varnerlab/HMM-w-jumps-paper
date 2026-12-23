# Response to the review of the replay-buffer manuscript

23 December 2026. The [review](../2026-12-23-replay-review/REVIEW.md) examined the 69-page draft. The [manuscript](../../arxiv-paper/Paper_v1.pdf) had 90 pages at commit `276ae32`, and the page numbers in this response refer to the PDF of that commit. The revision is commit `276ae32`, and nothing has been submitted to arXiv or a journal.

"Existing evidence" means results that were already saved in `code/general-factor/results`. "New" means an analysis run for this revision. The new analyses are exploratory, and their scripts, commands, seeds and results are in [experiments/replay-review-2026-12-23](../../code/general-factor/experiments/replay-review-2026-12-23/README.md). A "miss" is the average over the six later periods of the absolute difference between the median simulated and the observed fifth percentile of 21-day portfolio log changes, in percentage points.

## What the new experiments showed

1. **The review was right about attribution.** A one-day buffer lowers the miss from 3.60 to 2.81. The fitted buffer lengths, which have the same long-run distribution of a single day as the one-day buffer, lower it further to 2.67. The length of the buffer therefore supplies 0.14 of the 0.93 points, with a 95% range across searches of −0.01 to 0.25. The paper no longer credits the portfolio gain to the timing of large moves.
2. **The change in the one-day distribution is not the cause either.** Independent draws from the replay state shares miss by 3.64, against 3.69 for the shares without replay. Repeating states at all is what helps, mostly by making the typical simulated year calmer.
3. **The reversal term helps on average and hurts in 2022.** Each part alone lowers the miss from 2.67 to about 2.37, and both parts lower it to 2.18. In 2022 the replay median moves from −5.71% to −4.92%, away from the observed −9.68%.
4. **No model is best on every criterion.** Table 5 (p. 32) compares replay and GARCH on the three stylized facts, the one-day distribution and the losses, for SPY, for 44 stocks from all 11 sectors and for the portfolio. In training, replay has a smaller clustering error than Gaussian and Student-*t* GARCH with a constant mean for 40 and 34 of the 44 stocks, and a closer mean excess kurtosis for 44 and 43. In 2025 and 2026 the GARCH models have the smaller clustering error for 39 and 37 of the 44, and the 21-day losses of single stocks split about evenly. Student-*t* GARCH fits the one-day distribution better in training for 43 of the 44. For the portfolio losses of later periods, replay (2.19) has a smaller miss than Gaussian and Student-*t* GARCH with a constant mean (2.81 and 2.29), and a smaller miss than both in all 20 other stock selections. The margin over Student-*t* GARCH is small, and its resampled range includes zero. With the reversal term added, both GARCH models have the smaller miss (2.08 and 1.89). Student-*t* GARCH needs only the daily part of the term, a first-order autoregression, to move ahead (2.06).
5. **The replay model's miss depends on its settings.** Changing one setting at a time moves it between 1.99 and 2.53, a wider range than its difference of 0.11 from Gaussian GARCH.

## 01 Major revision before submission

**Status: accepted.** The abstract, Introduction, Results, Discussion and Conclusion now lead with the control that the buffer gives over the timing of large moves at a fixed long-run frequency. The Conclusion says that the replay model is most useful for that kind of simulation and for reproducing the persistent volatility and heavy tails of a long training history, and it gives the portfolio misses of the GARCH models without and with the reversal term.

- **Evidence:** I reproduced the six observed fifth percentiles and the misses of 3.58, 2.19, 2.08 and 1.89 before editing ([baseline checks](baseline-checks.txt)).
- **Where:** `abstract.tex` (p. 1), `introduction.tex` (pp. 2–3), `results.tex` (pp. 15–20), `discussion.tex` (pp. 21–23), `conclusion.tex` (p. 23).

## 02 Model class, notation and the companion paper

**Status: accepted, except that the title is your decision.**

- **Lag mixture.** Equation (4) gives the transition rule as a mixture over the last *n* days (p. 7). The text says that the ordered buffer is the Markov state, that the preceding day enters twice, and that *n* = 1 gives an ordinary chain. Related Work compares the rule with the mixture transition distribution models of Raftery and of Berchtold and Raftery, the stationary mixtures of Zheng and colleagues, and Jacobs and Lewis (p. 4). It claims no priority beyond "we are not aware of an earlier use of this rule to control how soon large equity moves recur".
- **Shocks and growth rates.** With the reversal term, the 100 states are ranges of shocks, and Methods says so (p. 8).
- **Mirror states.** Methods says that a mirror state need not give a growth rate of the opposite sign or the same size (p. 7).
- **Companion paper.** I checked arXiv:2606.23492. It revisits the low-state comparison of Rydén and colleagues and did not diagnose the 100-state model. The Discussion now calls the three-state fit an adaptation (p. 22).
- **Open:** the title. The review suggests "Controlling the timing of large equity moves with a replay buffer". You chose the current title, so I left it.

## 03 Isolate the effect of memory

**Status: accepted. The proposed control was run in full.**

- **Balance argument.** Equation (5) is derived line by line with its conditions: no jumps, fixed *p*, transitions and emissions, and applied to the shocks only (p. 7).
- **Uniqueness, new.** All 5,798 fitted chains have one stationary distribution. The second-largest eigenvalue modulus is at most 0.906 with replay (p. 81).
- **Buffer-length table.** The former Table S29 is now main Table 3 (p. 30), with a one-day row added (new).
- **One-day law, new.** I reproduced the review's SPY figures. Volatility goes from 17.95% to 18.37%, excess kurtosis from 13.22 to 12.69, and 6.0% of the probability moves to other states (p. 81).
- **Portfolio control, new.** Main Table 7 (p. 34) compares independent days, no buffer, a one-day buffer, the fitted buffers, shuffled days and six common lengths. The one-day buffer had a larger miss than the fitted buffers in 97 of 100 searches. Shuffling the days of each market raises the miss only from 2.67 to 2.90.
- **Quantile claim.** The Introduction now makes only the conditional statement that a loss at a moderate percentile *can* be milder when a few months carry most of the variance (p. 2).
- **Algorithm 2** states the exact start for one slot (p. 9).

## 04 Show what happened in the worst year

**Status: accepted.**

- **Figure 4** (p. 39) is new and includes both GARCH models with a constant mean and with the reversal term. It shows the observed value, the medians, the 10th-to-90th percentile ranges and the share of markets with a deeper loss, by period.
- **Table 6** (p. 33) has the later periods in panel A and training in panel B, with an interval-score column.
- **2022.** The Results say that every generator understated the loss, that the replay median was 4.76 points too mild, and that 18% of replay markets were at least as deep, against 32% for the original JumpHMM (p. 18). They also say that a generator chosen for its small average miss can understate a severe year by more than the generator it replaces.
- Methods says that the target is a statistic of a whole period and not the risk of the next 21 days (p. 14).

## 05 Separate uncertainty from equivalence

**Status: accepted.**

- **Rule deleted.** A value inside the replay model's range no longer counts as close. The text gives both numbers instead. You had asked earlier for even-handed wording about Gaussian GARCH. The paper now says that Gaussian GARCH had the smaller miss, 2.08 against 2.19, in 94 of 100 searches.
- **Interval score.** Added as Eq. (10) and in Table 6. My values equal the review's: 10.27, 8.72 and 8.88.
- **Observed targets, new.** Table S40 (p. 88) resamples the observed end dates. The replay minus original difference is −1.39 (−1.71 to −1.07). The differences from Gaussian and Student-*t* GARCH are −0.62 (−0.66 to −0.29) and −0.10 (−0.21 to 0.05) with a constant mean, and 0.11 (−0.05 to 0.20) and 0.30 (−0.02 to 0.48) with the reversal term. With 2,000 resamples, as in the review, the endpoints moved by up to 0.2 between random seeds, so I used 20,000.
- Methods says what each range resamples and what stays fixed, and that six periods cannot establish a ranking or equivalence (p. 14).

## 06 Stress-test the tail comparison

**Status: accepted. The review's targeted kurtosis changes with more paths, but its conclusion holds.**

- **Persistence.** Appendix E reports α + β = 0.99991 and the implied long-run volatility of 218% (p. 49).
- **Starting variance, new.** Table S5 (p. 53) crosses two starting variances with 0, 1,000 and 10,000 discarded days. After 1,000 days the start does not matter. Without discarded days, starting at the long-run variance raises the mean excess kurtosis from 22.8 to 57.1.
- **Matched GARCH set, new.** Table S4 (p. 52) gives both fitting rules, with and without reversal, over 2,000 paths. With the variance fixed, Student-*t* GARCH has a mean excess kurtosis of 13.34 and a clustering error of 0.086. The review reported 14.50 and 0.076 from 100 paths of a fit that also fixes the mean. Under this rule GARCH is closer than replay to the observed kurtosis of 11.82, and the Results say so (p. 16).
- **Portfolio kurtosis, new.** Appendix G.8 traces the ten most extreme Student-*t* GARCH markets to single shocks of 31 to 270 standard deviations (p. 88). The Results give the median of 5.2 beside the mean of 13.2 (p. 19).
- **All criteria and all sectors, new.** You asked that the GARCH comparison cover the stylized facts as well as the portfolio, and that it cover every sector and not only three stocks. I fitted each model to SPY and to the 44 portfolio stocks, four per sector, which a hash of the ticker symbols had already chosen. Each stock and period has 10,000 replay paths and 1,000 paths for each GARCH model, with a constant mean, with a first-order autoregression and with the reversal term. The results are in Table 5 (p. 32), Table S42 (p. 90) and the Results (p. 17). The search chose the replay settings on the training clustering error, so part of that advantage is the result of fitting.

## 07 Put the SPY artifact in Figure 3

**Status: accepted.**

- **Figure 3E** (p. 38) shows the spread of daily move sizes within months, beside the calm-month panel. The abstract, Introduction, Results, Discussion and Conclusion all report the artifact.
- **Cutoffs and first days, new.** The excess appears at every cutoff from 0.30 to 0.60 and for all 21 first days (p. 16 and p. 82).
- **Calm months, new.** Of 1,459 flagged blocks, 435 were calm. The buffer held 3.6 distinct mirror pairs in flagged blocks, against 4.3 in the others.
- **Example paths, new.** Figure S2 (p. 83) shows the path with the median number of flagged blocks and the path with the most.
- **Recall step, new.** Table S33 (p. 82) separates fixed from re-chosen settings. At fixed settings the artifact falls steadily to 1.2% at twelve states, while the clustering error rises to 0.156. In the portfolio, eight-state recall at fixed settings lowers the flagged share from 3.5% to 0.6% and raises the miss to 2.53 (Table S37, p. 86).

## 08 Say which outcomes shaped the model

**Status: accepted. One test needs data from a future period.**

- **Selection disclosed before the scores.** Methods lists what earlier work fixed, what training chose and what the later periods influenced (p. 12). The abstract says that we had seen the later periods before we settled on the model.
- **The sixth period.** Methods explains how 2026 differs from the other five (p. 13).
- **Rolling fit for 2026, new.** Table S36 (p. 85) uses a common 453-stock roster and a 2021–2025 fit. The replay median for 2026 is −4.77%, against −4.88% in the main comparison and −5.00% observed.
- **Two 2025 fits.** The medians of −6.49% and −4.98% are reported (p. 85).
- **Survivorship.** Methods and Discussion say that the roster could not have been chosen on the earlier dates (pp. 5 and 22–23).
- **Index membership, added after `276ae32`.** Supplementary Table S43 repeats the portfolio comparison with stocks chosen from the index list published before each test year. The mean observed fifth percentile deepens from −5.10% to −5.40%. The replay model misses by 2.20, against 2.56 and 2.47 for Gaussian and Student-*t* GARCH with a constant mean, and 2.23 and 2.15 with the reversal term. The scripts and results are in [experiments/index-membership-2026-12-23](../../code/general-factor/experiments/index-membership-2026-12-23/README.md).
- **Open:** a test on a period that begins after the model is fixed. The paper makes no claim that depends on this test.

## 09 Test what the reversal term buys

**Status: accepted.**

- **Fitting targets.** Methods says that the lag-one autocorrelation and the variance ratios entered the fit, so agreement on them is not a separate check (p. 11).
- **Parts of the term, new.** Table S35 (p. 84) refits every generator with neither part, each part and both. The settings of every window are in Table S34.
- **Without 2020, new.** I estimated the daily coefficient without the days of 2020 instead of shrinking it by a chosen amount, because that needs no extra setting. The replay miss rises from 2.18 to 2.37.
- **Too much reversal, new.** Over the six periods, the replay portfolio has a median variance ratio of 0.70 against 0.82 observed (p. 83). For SPY, the Results say that the term moved the 21-day loss from one side of the observed value to the other without improving it (p. 16).

## 10 Check the 491-stock panel

**Status: accepted.**

- **Typical stock, existing evidence.** Table S18 (p. 66) now has replay rows, and the Results report the median stock's excess kurtosis of 4.1 against 11.6 observed (p. 20).
- **Economic factors.** The Results say that they raised the replay error in training and 2025 and lowered it in 2026 (p. 20).
- **Shared volatility, new.** The magnitudes of the factor coordinates have an average correlation of 0.15, which the model does not reproduce (p. 81). I used absolute values instead of squares, to match the clustering measure.
- **Factor order, new.** Table S37 (p. 86) has three other choices. Putting the economic factors first raises every miss by 0.32 to 0.39.
- **Fixed cutoffs, new.** Table S39 (p. 87) counts joint losses below training cutoffs and adds drawdowns. Every generator gave too few joint losses in 2022.
- **NVIDIA.** The direct fit is reported as a separate test in the subsection on other stocks (p. 17).

## 11 Audit the 100-state fit

**Status: accepted.**

- **Labels and states.** The Introduction and Methods say that each observed day can be assigned to a state, and that the counts do not maximize the likelihood of the growth rates (pp. 2 and 6).
- **Emissions outside their bins, new.** I reproduced the 15.3% (pp. 6 and 81).
- **Data support, new.** Appendix G.1 reports row counts for every factor and residual. At most two states of any series had no departure, with a long-run share of at most 0.23% (p. 81).
- **Smoothing, fewer states and emission scale, new.** Tables S33 and S37 give the SPY and portfolio results. Matching the emission variance lowers the SPY excess kurtosis from 9.21 to 6.90 and leaves the portfolio miss at 2.20. Five pseudocounts per row lower the miss to 1.99. I did not adopt that setting, because choosing it by its miss would use the later periods again.
- **Infinite mean return.** Methods warns against using the generator for mean terminal wealth (p. 6).

## 12 Make the algorithms executable on paper

**Status: accepted. Checked against the JumpHMM.jl 0.9.0 source.**

- **Algorithm 3** (p. 10) tests for deterministic residuals before the reversal step, keeps the original arrays, and returns the means, flags and reversal settings.
- **Reversal fit.** Equation (7) averages the variance ratios before squaring, as the code does. The stability rule and tie rule are stated (p. 8), and the grids are listed in Appendix F (p. 79).
- **Algorithm 4** (p. 11) draws *H* + *d* shocks and discards *d*. Methods gives the doubling rule for *d* (p. 8).
- **Three autocorrelation errors.** Methods says how the clustering error differs from the search errors of Eqs. (9) and (13) (p. 14).
- **New check.** The path function of the new scripts matches `JumpHMM.simulate` draw for draw.

## 13 Give readers two simple controls

**Status: accepted.** Table S41 (p. 89) has the shuffled days, the median training year (2.30) and the historical blocks (2.75, against 2.60 for replay over 2021–2025). The median training year is also in the Results and Discussion (pp. 19 and 22). The SPY counterexample of 2025, −4.51% against −7.58% observed, is in the Results (p. 17). I used 10,000 shuffles, so the medians differ from the review's by at most 0.2 points.

## 14 Correct the exhibits and cross-references

**Status: accepted. Every item was changed.**

- **State-count table** (now S10, p. 58): the caption gives 100 paths retained from 179 and 1,127 candidates. Table S12 states its separate batch.
- **Appendix C** says that both the inclusion rule and the objective changed (p. 44).
- **Figure 3:** the caption discloses the −28.75 value and gives first and last crossings. The Results compare individual path crossings, with a median lag of 58.5 and a range of 36 to 128 (p. 16).
- **Former Figure 4A** (now Fig. 5A, p. 40): the caption says that each segment is a difference between two medians. The stock-level gains cite Table S13.
- **Half-year blocks:** the 2,142 days are stated (p. 13). Counting from the last day gives similar results (new, p. 89).
- **Reversal table:** the two-standard-error estimator is explained (p. 79).
- **Figure S1:** the star is now a circle (p. 45).

## 15 Rebuild the argument in revision order

**Status: accepted, with one exception.** The Results follow the proposed order: the fixed-probability experiment, the artifact, later periods, the portfolio by year, the control, reversal, GARCH and the panel. The replay portfolio's later clustering error of 0.119, against 0.088 for Student-*t* GARCH, is reported (p. 19).

- **Not done:** a separate pipeline diagram. Figure 2 already shows the states, the buffer and the jump episodes, and Algorithms 3 and 4 give the path from training data through reversal and replay to the factor model. A further diagram would repeat them.
- Related Work keeps its subsections on parametric models, hidden Markov models and factor models. The subsection on synthetic data is now part of the opening paragraph, and the lag-mixture comparison is new.

## 16 Reproduction record and open checks

**Status: accepted, with one test not run.**

- **Seed reuse.** The Table 4 caption says that 99 searches share the same paths in training, so the average does not cover 10,000 independent paths (p. 31).
- **Most volatile market, new.** I drew the 40 markets of 2026 again for all 100 searches and saved every seed and error (`panel-errors-2026.csv.gz`). The largest error came from the most volatile market in 100 of 100 searches, so the claim stays (p. 20).
- **Average matrix.** Its error is described as a second measure and not as a decomposition (p. 14).
- **Rebuild recipe.** The [README](../../code/general-factor/README.md) separates rebuilding from saved results from repeating the simulations. I deleted every generated table and figure in a copy of the repository and ran the table and figure scripts. All 57 table files matched byte for byte. The tables of all criteria (Tables 5 and S42) were added after that check.
- **Not run:** the full simulation study from an empty directory. The README gives the order of the commands and says that the full sequence was not repeated.

## 17 Portfolio losses by year

**Status: accepted.** The proposed exhibit is main Figure 4 (p. 39), drawn by `portfolio_ranges_figure.py` in the paper's figure style. The caption uses "2026, through Nov. 24" in place of an asterisk.

## Files and checks

- **Unchanged:** the JFDS and JDIQ manuscripts, the review folder and the original result files. One summary file, `results/buffer-length.csv`, gained a row for the one-day buffer, and its other rows are the same.
- **Build:** `make -C arxiv-paper source` finishes with no undefined references or overfull lines. The source archive compiles on its own to the same 90 pages and contains the plain-text abstract, which has 1,918 characters.
- **Counts:** `REPLACEMENT.md` lists 6 figures, 8 tables, 4 algorithms, 2 supplementary figures and 42 supplementary tables.
- **Smaller runs:** the reversal parts use 20 of the 100 searches, the model changes five, the 2021–2025 fit ten, and the other portfolios one search with 500 markets. The captions say so.

## What remains open

1. The title (section 02).
2. A test on a period that begins after the model and its settings are fixed (section 08).
3. A full repeat of the simulations from an empty directory (section 16).
