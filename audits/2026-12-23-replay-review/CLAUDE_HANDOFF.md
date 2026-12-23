# Claude Code assignment for the replay-buffer paper

Revise **A Hidden Markov Model with a Replay Buffer for Multi-Asset Equity Simulation** in this checkout. Implement the supported corrections, run the targeted checks below, rebuild the paper and give me a point-by-point response. Use the review as a set of claims to investigate. If a finding is wrong, show the evidence and explain why you retained the original text.

## Start with the right draft

Read [the full report in this folder](REVIEW.md), especially sections 01, 03 and 15. The section numbers below match that report. The reviewed version was the 69-page December 23, 2026 preprint at `arxiv-paper/Paper_v1.pdf`, SHA-256 beginning `2ebafba3d4745ddb`. If the draft has moved on, check which findings remain open. Match equations and exhibits by content as numbering changes.

Read `HOUSE_STYLE.md` and the current `README.md`. The older `CLAUDE.md` and September `REVIEW_HANDOFF.md` refer to a different revision. Scope this assignment to the replay-buffer arXiv paper and its supporting study. Leave the historical JFDS and JDIQ manuscripts alone. Check `git status` and preserve existing local work.

Follow the inputs in `arxiv-paper/Paper_v1.tex`. The main prose lives directly in `arxiv-paper/sections/`. The active methods include `method_hmm.tex`, `method_sim.tex`, `general-factor/price-data.tex` and `general-factor/protocol.tex`. Use `sections/general-factor/` for the active exhibits and appendices. Some similarly named prose files there are unused. For generated rows and plots, edit the writers in `code/general-factor/` and regenerate the outputs.

For Tables 3–5, start with `validation_tables.py`, `generator_study_tables.py` and `report.py`. For Figures 3–4, check `replay_figure.py` and `factor_comparison.py`. Run the following diagnostic from the repository root before editing.

```sh
python audits/2026-12-23-replay-review/checks.py
```

Check for skipped price tests. The script uses the sibling practicum data or `JUMPHMM_PRICE_DATA`. Keep the review and its diagnostics intact. Save any new runs separately from the original results and record the inputs, package version, settings, seeds and commands. Verify each new calculation before citing it and label the additional analyses as exploratory.

## First, correct the scientific argument

1. **Lead with what the model controls** (01–03, 11, 15). Put Eq. (4) beside the fixed-probability experiment from Appendix F and Table S29. With jumps and reversal off, show why the stationary one-day shock law is independent of buffer length when the averaged transition matrix has a unique stationary distribution. Hold the transition matrix, replay probability, recall rule and emissions fixed. Switching replay on can change the state weights. Reversal can change the output distribution. Remove the inference that the fall in portfolio error from 3.60 to 2.67 points identifies memory alone. Qualify the general claim about spreading variance and the fifth percentile.

2. **Explain the model class and the contribution** (02, 11). Show the lag-mixture transition rule and identify the ordered buffer as the Markov state. Distinguish fitted bin labels, untruncated emissions, corrected shocks and final returns. Explain why mirroring a label does not guarantee a sign flip. Check the primary sources linked in section 02, including what reference [15] actually tested. Update `sections/related.tex` and `References_v1.bib` where the sources support a change.

3. **Disclose model selection before presenting scores** (05, 08, 09). In the abstract and Methods describe the evaluation as retrospective. Explain how the later periods informed development, episode inclusion and recall choice. Contrast the five rolling fits with the fixed fit used for partial 2026. Explain the November 2026 survivor roster and compare the two 2025 fits. Separate the buffer search from the signed lag and variance-ratio targets used to fit reversal. Remove the rule that a competitor inside replay's interval counts as equivalent. Describe precisely what each interval resamples and what stays fixed.

## Next, use the evidence already available

4. **Show stress performance by period** (04, 05, 13, 17). Verify the six observed 21-day fifth percentiles and the mean absolute errors of 3.58 for the original model, 2.19 for replay, 2.08 for Gaussian GARCH and 1.89 for Student-t GARCH. The last three include reversal. Use [the proposed plot](portfolio-ranges.svg) and [its generator](portfolio_figure.py) to show medians, central 80% ranges and observed ranks. For 2022 explain how a median of −4.92% versus −9.68% observed can coexist with 18.2% of simulated outcomes below the observation. Keep signed errors distinct from absolute errors. Check the historical, date-shuffling and interval-score controls on matching windows.

5. **Put failures beside successes** (06, 07, 09, 10). Show the SPY dispersion diagnostic alongside Figure 3. Define the flag using Appendix B's 0.45 threshold on relative dispersion of absolute daily moves. SPY had one flagged 21-day block out of 107. The median was 14 in the illustrated replay fit and all 100 paths exceeded one. Distinguish this batch from the 100-search summaries. Report the 2022 volatility and variance-ratio misses and the later portfolio clustering errors. Extend Table S16 with replay's stock-level persistence and excess kurtosis. Explain that thresholds estimated separately on each path measure joint ranks.

6. **Audit the tail comparison** (06, 11). Reproduce the SPY GARCH fits before changing assumptions. Check persistence, implied unconditional variance, initialization and finite-path kurtosis. Show what happens when both mean and variance are targeted. Keep that sensitivity separate from Table 3. Report the training portfolio's kurtosis distribution alongside its mean and explain the implications of exponentiating Student-t log shocks for expected wealth.

7. **Repair reproducibility errors** (12, 14, 16). Check Algorithms 2–4 against the recorded JumpHMM.jl sources. Test deterministic residuals before shortening the series, state that inverting T observations yields T−1 shocks, and draw H+d shocks to retain H days after discarding d reversal warm-up days. Distinguish the three autocorrelation estimators. In `validation-si.tex` disclose that Table S8 retained 100 episode paths from 179 candidates in training and 1,127 in 2025 at each state count. Keep Table S10's separate batch distinct. Resolve every remaining exhibit item in section 14. Verify the claim about the most volatile market in every search from paired identifiers or narrow it. Document evaluation-seed reuse and the missing clean-build steps.

## Run the experiments that determine what can be claimed

**Run the portfolio control first** (03). Start with the buffer-only fits, with episodes and reversal off. For each factor coordinate and residual, compare the selected buffer length with one slot while holding its fitted probability, transitions, emissions and mean adjustment fixed. Keep the loadings, roster, periods and market seed schedule identical. Check the stationary one-day distributions analytically and the simulated marginals numerically. Compare five-day recurrence, calm blocks and portfolio fifth percentiles by year. Add a whole-date shuffle within each market. It preserves the daily cross-section and removes temporal ordering. A one-slot model retains immediate dependence.

**Separate reversal and refitting** (08–09). Compare neither component, daily reversal only, slow pull only and both. State which parameters were refitted. Use a common roster for the rolling-window comparison, including a separate 2021–2025 fit for partial 2026. Preserve the original fixed-fit estimate for comparison. Show both the 2022 effect and the average. If the fixed-distribution test does not support the proposed explanation, remove that attribution throughout.

**Track the remaining sensitivities** (06–11, 13). Address fixed versus retuned recall width, dispersion thresholds and block starts, sparse transitions and fallback mass, variance-matched emissions, GARCH initialization, factor order, fixed-cutoff joint losses and alternative portfolios. Distinguish completed tests from proposed extensions. If a run is blocked, give the exact dependency, command and claim affected. Continue the independent fixes and narrow unsupported claims.

## Finish and report back

- Update the abstract, introduction, discussion, conclusion and repository summary to agree with the verified results. In new Julia code, start each logical block, including nested loops and branches, with a blank line and a comment explaining the calculation or check. Annotate nonobvious expressions inline.
- Run `make -C arxiv-paper source`. Verify `arxiv-paper/abstract.txt` contains only the synchronized plain-text abstract, meets the build's 1,920-character limit and is included in the source archive. Refresh counts in `arxiv-paper/REPLACEMENT.md`.
- Render the final PDF. Read each edited paragraph with its neighbors and inspect every changed equation, table, figure, caption and page break. Check references, build warnings and the archive contents.
- Return a response covering **each review section 01–17**. Give the status, precise change or reason for disagreement, supporting evidence, revised file and PDF location, and any unresolved test. Separate existing evidence from new results. Keep all changes local unless I explicitly authorize committing, pushing or submitting.
