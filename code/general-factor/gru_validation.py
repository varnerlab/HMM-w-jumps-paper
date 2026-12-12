"""Refit the v2 network on the practicum training dates and score 100 independent rollouts."""
from pathlib import Path
import sys

import numpy as np
import pandas as pd
import torch
from validation_tables import DATA, SPY_WINDOWS, spy_daily, SINGLE_ASSET_SEEDS, acf, lag_correlations, path_score

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"baseline-comparison"/"neural-baseline"))
import train_gru as baseline


def main():
    torch.set_num_threads(4)
    torch.manual_seed(baseline.SEED)
    baseline.DEVICE = torch.device("cpu")
    frame = spy_daily()
    training = frame[frame.window=="Training"].daily_percent.to_numpy()
    mu, sigma = training.mean(), training.std()
    network = baseline.train_model(training,mu,sigma)
    network.eval()
    seeds = SINGLE_ASSET_SEEDS
    # Each column starts from a training window and follows its own Gaussian innovations.
    streams = [np.random.default_rng(seed) for seed in seeds]
    starts = [s.integers(0,len(training)-baseline.WINDOW_SIZE) for s in streams]
    past = np.stack([(training[i:i+baseline.WINDOW_SIZE]-mu)/sigma for i in starts])
    z = np.column_stack([s.standard_normal(len(training)) for s in streams])
    result = np.empty_like(z)
    with torch.inference_mode():
        for t in range(len(result)):
            m, logvar = network(torch.tensor(past,dtype=torch.float32).unsqueeze(-1))
            v = m.numpy().ravel() + np.maximum(np.exp(.5*logvar.numpy().ravel()),1e-6)*z[t]
            past[:,:-1] = past[:,1:]
            past[:,-1] = v
            result[t] = mu + sigma*v
    rows = []
    for window in SPY_WINDOWS:
        y = frame[frame.window==window].daily_percent.to_numpy()
        ref, curve = np.sort(y), acf(y)
        signed = lag_correlations(y)
        for j,seed in enumerate(seeds):
            rows.append(path_score(result[:len(y),j],ref,curve,signed,window,"GRU",seed))
    pd.DataFrame(rows).to_csv(DATA/"gru-validation.csv",index=False)


if __name__=="__main__":
    main()
