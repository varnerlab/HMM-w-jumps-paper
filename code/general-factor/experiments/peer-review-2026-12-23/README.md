# Block resampling, skewness and buffer length with the reversal term

These three SPY analyses answer points raised in a simulated peer review of the replay-buffer manuscript on 23 December 2026. They ran after the main comparison was complete, are exploratory, and changed no setting of the replay model. The results are in Supplementary Tables S44 and S45 of the manuscript.

## Results

Training period, 2016–2024, with 1,000 paths or resampled histories per row:

| SPY, 2016–2024 | Observed | Replay model | Student-t GARCH | Blocks of 21 days | Blocks of 126 days |
|---|---:|---:|---:|---:|---:|
| Clustering error, lags 1–25 | | 0.056 | 0.068 | 0.151 | 0.049 |
| Error of the mean curve, lags 1–126 | | 0.023 | 0.027 | 0.078 | 0.036 |
| Median excess kurtosis | 11.8 | 8.8 | 13.8 | 11.0 | 10.9 |
| Months of nearly equal-sized moves (%) | 0.9 | 14.5 | 0.1 | 0.2 | 0.2 |
| Skewness, median path | −0.84 | −0.30 | 0.03 | −0.75 | −0.82 |
| Correlation of growth with absolute growth 1–5 days later | −0.119 | −0.012 | 0.001 | −0.096 | −0.115 |
| Paths with a daily move larger than any observed (%) | | 14.6 | 52.4 | 0 | 0 |

- **Blocks:** blocks of 126 days matched the training history more closely than the replay model on most criteria. The replay model was closer on the share of calm months and on the mean autocorrelation over lags 1–126. Blocks contain only daily moves that are in the record, and their length changed the share of large moves followed by another within five days only from 54% to 63%.
- **Gains and losses:** the replay model gave less negative skewness than SPY had in training and almost no rise in volatility after losses. The skewness of SPY changed between periods (−0.39 without 2020, 1.09 in 2025, −0.20 in 2026). The rise in volatility after losses was present in every period.
- **Buffer length:** with the reversal term, large moves made up 6.2% to 6.5% of days for buffers of 1 to 126 days, while the share followed by another within five days fell from 83% with five days to 40% with 126.

## Checks

The `scores.py` script first scores the 100 SPY paths per model and period of the main study again and compares eight scores with the saved values in `results/replay-single-paths.csv`. The largest difference was 3.3e-13. It also compares the observed counts of large moves, repeats and calm months with `results/buffer-length-paths.csv`. The `paths.jl` script checks that the long-run state shares are the same for every buffer length.

## Seeds

Model paths use seeds 700000 + r for training, 710000 + r for 2025 and 720000 + r for 2026, and the buffer lengths use 800000 + r, where r counts the paths from 1. The blocks use NumPy seeds 20261223, 20261224 and 20261225 for the three periods.

## Files

| File | Content |
|---|---|
| [spy-blocks.csv](results/spy-blocks.csv) | Scores of every model and block length in each period |
| [buffer-length-reversal.csv](results/buffer-length-reversal.csv) | Scores of the replay model at each buffer length |
| [spy-outside-2020.csv](results/spy-outside-2020.csv) | Observed skewness and correlation with later absolute growth, with and without 2020 |

## Commands

Run these commands in `code/general-factor`. Set `paths` to an empty directory, which needs about 240 MB, and `fits` to the directory with the saved single-asset fits of the main study.

~~~sh
folder=experiments/peer-review-2026-12-23
julia --project=. --startup-file=no -t 6 $folder/paths.jl simulate "$fits" "$paths"
python $folder/scores.py "$paths"
python additional_tables.py spy-blocks buffer-reversal
~~~
