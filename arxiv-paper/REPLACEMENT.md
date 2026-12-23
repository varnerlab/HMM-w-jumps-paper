# arXiv submission

This manuscript is a new arXiv submission, not a replacement of arXiv:2603.10202.

## Title

A Hidden Markov Model with a Replay Buffer for Multi-Asset Equity Simulation

## Authors

Abdulrahman Alswaidan, Jeffrey D. Varner

## Abstract

The build synchronizes the submission text with the typeset abstract and enforces arXiv’s 1,920-character limit. [Plain-text abstract](abstract.txt) · [arXiv metadata guidance](https://info.arxiv.org/help/prep.html#abstracts)

## Comments

95 pages, 6 figures, 8 tables, 4 algorithms, 2 supplementary figures and 45 supplementary tables. Adds a replay buffer and a reversal term to a hidden Markov model of daily equity growth rates and uses it as the daily generator of a general factor model for 491 stocks. Tests how buffer length changes the timing of large moves at a fixed long-run distribution of daily shocks, and which part of the buffer changes portfolio losses. Compares the replay model with Gaussian and Student-t GARCH on the stylized facts, the one-day distribution and 21-day losses, and compares 21-day portfolio losses retrospectively with Gaussian and Student-t GARCH and a three-state hidden Markov model, also with stocks chosen from earlier index lists. Compares SPY paths with resampled blocks of the training history. Builds on arXiv:2603.10202.

## Relation to arXiv:2603.10202

The manuscript builds on the jump-episode generator of arXiv:2603.10202 and cites its April version (v2). The replay buffer, the reversal term and the comparison of daily generators in the general factor model are new. The supplement keeps the earlier choice of jump settings and the analyses with the original generator, and adds the exploratory analyses of December 2026. [April version](https://arxiv.org/abs/2603.10202v2)

## Submission files

The source archive contains the reachable LaTeX, all eight figure files, the bibliography and the synchronized abstract. The pdfLaTeX entry point is `Paper_v1.tex`. Run `make source` in this directory to build the PDF and the archive. [Manuscript PDF](Paper_v1.pdf) · [arXiv source archive](HMM-w-jumps-arxiv-source.tar.gz)
