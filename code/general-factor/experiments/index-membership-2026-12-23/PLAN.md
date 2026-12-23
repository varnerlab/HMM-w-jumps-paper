# Plan for the test with index membership known in advance

Written on 23 December 2026, before any price of this test was downloaded and before any portfolio loss was computed.

## Question

The 44 stocks of the manuscript come from the S&P 500 list of November 2026, so companies that failed, were acquired or left the index before that date are missing. This test chooses the stocks of each test year from the index list published before that year began. It asks two questions:

1. Are the observed 21-day portfolio losses deeper when the stocks are chosen from the earlier lists?
2. Does the order of the generators change?

## Index lists

- **Yearly lists (main test).** The last version of the Wikipedia page "List of S&P 500 companies" saved before the end of 2020, 2021, 2022, 2023, 2024 and 2025 gives the members and their sectors for the test years 2021 through 2026. The file `results/index-lists.csv` records the version number and time of each list.
- **One list from 2021 (second test).** The version of 15 November 2021 gives the stocks for every test year from 2022 through 2026. This list equals the list of the 424-asset study (505 stocks).
- **List of the manuscript (control).** The 453 stocks of the rolling fits go through the same program. The results for 2021 through 2025 must reproduce the saved results behind Supplementary Table S38.

## Prices

Daily closes come from Alpaca, adjusted for splits, dividends and spin-offs, from January 2016 through 24 November 2026, the last day of the manuscript's prices. Each request names the date of the index list, so that Alpaca finds the company that used the symbol on that date. The pull is checked against the prices of the manuscript and against the separate price file of the 424-asset study, which includes companies that no longer trade. A one-day difference above 0.10 in log price between two sources is examined by hand and listed in `results/price-differences.csv`.

## Choice of stocks

- A stock is eligible for a test year if the list contains it and it has a close on every trading day of the five calendar years before the test year. A gap of at most five days is filled with the preceding close, as in the manuscript.
- Within each sector of the list, the four stocks with the smallest hash of `JumpHMM-5660/` and the ticker enter the portfolio. This is the rule of the manuscript. The same 20 other orders as in Supplementary Table S38 give 20 more portfolios.
- A stock that leaves the index during the test year stays in the portfolio while it trades.

## Stocks that stop trading during a test year

- **Failure (bankruptcy or receivership):** the position is worth zero on the first trading day without a price.
- **Any other reason, such as an acquisition:** the money moves in equal parts to the other holdings on the first trading day without a price.

The reason comes from the table of index changes on the same Wikipedia page, or from the public record of the company if that table has no entry. The file `results/stopped-stocks.csv` lists every case and its reason, and is written before the losses are computed.

## Fits and simulations

- Each fit uses the eligible stocks and the five calendar years before the test year. The fit for 2026 therefore uses 2021 through 2025, as in Supplementary Table S36.
- The settings are those of Supplementary Table S38: replay search with base seed 5660, 500 markets for each generator and period, and the market seeds of the manuscript.
- The generators are the original JumpHMM, the same model without jumps, the replay model, and Gaussian and Student-t GARCH, each without and with the reversal term.

## Results to report, whatever they show

- For each test year, the observed fifth percentile of 21-day portfolio log changes with each list, for the main portfolio and for the median and range of the 20 others.
- For each generator, the miss and the interval score over the test years, for the main portfolio and the 20 others.
- The number of the 21 portfolios in which the replay model has the smaller miss than each other generator.

The control and the main test differ only in the list of stocks and in the rule for a complete history, so the difference between them measures the effect of choosing from the 2026 list.
