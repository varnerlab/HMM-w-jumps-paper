# Portfolio losses with index membership known in advance

The 44 stocks of the manuscript come from the S&P 500 list of November 2026, which leaves out companies that failed, were acquired or left the index before then. This test chooses the 44 stocks of each test year from the index list published before that year began. The [plan](PLAN.md) was written before any price was downloaded. The results are in Supplementary Table S43 of the manuscript.

## Results

The observed losses were deeper with the earlier lists. The fifth percentile of 21-day portfolio log changes, in percent, for the portfolio chosen by the manuscript's rule:

| Index list | 2021 | 2022 | 2023 | 2024 | 2025 | 2026 | Mean |
|---|---:|---:|---:|---:|---:|---:|---:|
| November 2026 (manuscript) | −2.06 | −9.68 | −5.40 | −3.27 | −5.20 | −5.00 | −5.10 |
| End of the preceding year | −2.38 | −10.08 | −7.08 | −2.92 | −5.35 | −4.62 | −5.40 |

The largest change was in 2023, when the portfolio held First Republic Bank, which failed on 1 May. The same portfolio without First Republic had a fifth percentile of −5.45, and moving its last value to the other holdings, instead of counting it as worthless, gave −6.98. Across the 20 other selections of stocks, the mean over the six periods was deeper with the earlier lists in 19.

The miss is the mean absolute difference between the median simulated and the observed fifth percentile over the six periods, in percentage points. Both columns fit the models to the five calendar years before each test year and use 500 markets and one replay search.

| Generator | Reversal term | November 2026 list | Yearly lists | Yearly lists, median of 20 others | Others with a smaller replay miss |
|---|---|---:|---:|---:|---:|
| Original JumpHMM | no | 3.46 | 3.33 | 3.51 | 20 |
| HMM-NJ | no | 3.45 | 3.28 | 3.47 | 20 |
| Gaussian GARCH | no | 2.73 | 2.56 | 2.84 | 20 |
| Student-t GARCH | no | 2.30 | 2.47 | 2.58 | 20 |
| Replay model | yes | 2.27 | 2.20 | 2.37 | |
| Gaussian GARCH | yes | 2.05 | 2.23 | 2.34 | 7 |
| Student-t GARCH | yes | 1.89 | 2.15 | 2.28 | 4 |

- The replay model still had a smaller miss than the original JumpHMM, HMM-NJ and both GARCH models with a constant mean, in the main portfolio and in all 20 others.
- The GARCH models with the reversal term lost most of their advantage. In the main portfolio, their misses were within 0.05 of the miss of the replay model, a difference smaller than the variation between replay searches. Both GARCH models still had the smaller miss in most of the 20 other selections.
- Every generator understated the loss of 2022 by more than it did with the manuscript's list.

The list of 15 November 2021, used for 2022 through 2026, gave a similar order. The replay model had a miss of 2.50, against 2.55 and 2.77 for Gaussian and Student-t GARCH with a constant mean, and 2.45 and 2.46 with the reversal term. In the main portfolio, the reversal term raised the miss of the replay model from 2.31 to 2.50 with this list.

The 21 portfolios share stocks, test years and simulated markets, so they are not independent tests. The test covers portfolio losses only. The clustering and tail comparisons for the 44 single stocks still use the November 2026 list.

## Checks

- With the manuscript's list, the program reproduced all 945 saved values for 2021 through 2025 behind Supplementary Table S38 exactly, and a fit for 2021 built from the start was identical to the saved fit.
- A separate Python calculation (`check_observed.py`) gave the same observed losses for all 231 portfolios with the earlier lists.
- The new prices agree with the manuscript's prices for the 481 shared symbols. The largest difference between two daily log changes is 0.012.

## Changes to the plan

These changes were made during the price checks, before any loss was computed.

- A day without trades counts as a day without a price, because Alpaca repeats the last price of a stock that has stopped trading. This applies to Signature Bank after 10 March 2023.
- The histories of WRK and UA start on 16 May 2016 and 8 April 2016. The first has an error in the adjusted price, and the second has an unadjusted distribution of a new share class. The manuscript treats seven other symbols in the same way.

## Files

| File | Content |
|---|---|
| [index-lists.csv](results/index-lists.csv) | Members and sectors of each dated list, with the Wikipedia version number |
| [portfolios.csv](results/portfolios.csv) | The 21 portfolios of each list and test year |
| [stopped-stocks.csv](results/stopped-stocks.csv) | The 35 stocks that stopped trading during a test year, with the reason and treatment |
| [price-differences.csv](results/price-differences.csv) | One-day differences above 0.10 between Alpaca and the older price file |
| [first-republic.csv](results/first-republic.csv) | The 2023 loss of the main portfolio with First Republic treated in three ways |
| [scores.csv](results/scores.csv) | Median and 10th and 90th percentiles of every generator, portfolio and test year |
| [summary.csv](results/summary.csv) | Misses and interval scores by list and generator |

The downloaded closes are not included, because the data license does not allow publication.

## Commands

Run every command in `code/general-factor`. Set `work` to an empty directory and `ALPACA_CREDENTIALS` to the credentials file. The control also needs `fits`, the directory with the saved fits of the main study.

~~~sh
practicum=../../../CHEME-4660-5660-Practicum-Fall-2026
folder=experiments/index-membership-2026-12-23
julia --project=$practicum --startup-file=no --threads=6 $folder/pull_prices.jl "$work"
julia --project=. --startup-file=no $folder/choose.jl choose "$work" "$fits"
for name in "yearly 2021" "yearly 2022" "yearly 2023" "yearly 2024" "yearly 2025" "yearly 2026" \
    "november 2022" "november 2023" "november 2024" "november 2025" "november 2026" \
    "paper 2021" "paper 2022" "paper 2023" "paper 2024" "paper 2025" "paper 2026"
do
    set -- $name
    julia --project=. --startup-file=no -t 4 $folder/study.jl fit "$work" "$fits" $1 $2
    python $folder/garch.py "$work" $1-$2
    julia --project=. --startup-file=no -t 4 $folder/study.jl score "$work" "$fits" $1 $2
done
python $folder/summary.py "$work"
python $folder/check_observed.py "$work"
python additional_tables.py index-lists
~~~

The fits for different lists and years do not depend on one another and can run side by side. On 23 December 2026 each score step took about two minutes on five threads.
