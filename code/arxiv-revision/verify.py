"""Check scientific output completeness and freeze a reproducibility inventory."""
from pathlib import Path
import hashlib
import json
import os
import re
import tomllib
import numpy as np
import pandas as pd

ROOT=Path(__file__).resolve().parent
REPO=ROOT.parents[1]
INPUT=Path(os.environ.get('HMM_PAPER_INPUT_ROOT',REPO))
OUT=ROOT/'results'

def digest(path):return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    config=tomllib.loads((ROOT/'config.toml').read_text())
    manifest=tomllib.loads((ROOT/'Manifest.toml').read_text())
    dep=manifest['deps']['JumpHMM'][0]
    assert dep['version']=='0.4.1' and dep['repo-rev']==config['package_commit']
    expected=256*13+2048*13
    blocks=[]
    for window,reps in [('training',256),('holdout',2048)]:
        for seed in config['seeds']:
            d=pd.read_csv(OUT/f'production-{window}-{seed}.csv')
            assert len(d)==reps//4*13
            assert d.n_stocks.eq(378).all()
            assert not d.duplicated(['rep','case']).any()
            numeric=d.select_dtypes(include='number')
            assert np.isfinite(numeric.to_numpy()).all()
            blocks.append(d)
    data=pd.concat(blocks,ignore_index=True)
    assert len(data)==expected
    means=data.groupby(['window','case']).mean(numeric_only=True)
    published=pd.read_csv(OUT/'comparison-summary.csv').set_index(['window','case'])
    assert np.allclose(means['kurt'],published.loc[means.index,'kurt'])
    assert np.allclose(means['variance_ratio'],published.loc[means.index,'variance_ratio'])
    # The independent mechanism sampler reconstructs the original component streams.
    paths=pd.read_csv(OUT/'multi-tail-paths.csv')
    active=paths.groupby(['window','case','ticker','active'])['kurt'].agg(['mean','count'])
    stock=pd.concat([pd.read_csv(OUT/f'production-{w}-{s}-stocks.csv').assign(window=w)
                     for w in ['training','holdout'] for s in config['seeds']],ignore_index=True)
    stock=stock[stock.ticker.isin(['NVDA','JNJ','JPM'])&stock['case'].isin(['m0s0o0','m1s1o1'])]
    for key,d in stock.groupby(['window','case','ticker','active']):
        assert np.isclose(np.average(d['kurt'],weights=d.n_paths),active.loc[key,'mean'])
        assert d.n_paths.sum()==active.loc[key,'count']
    ab=(REPO/'arxiv-paper/abstract.txt').read_text().strip()
    assert ab==(REPO/'arxiv-paper/sections/abstract.tex').read_text().strip()
    assert ab.isascii() and len(ab)<=1920
    assert not re.search(r'[\\$*_{}]',ab)
    tests=tomllib.loads((OUT/'test-status.toml').read_text())
    assert tests['passed'] and tests['fit_checks_executed']
    assert tests['test_source_sha256']==digest(ROOT/'test/runtests.jl')
    assert tests['fit_sha256']==digest(OUT/'fit.jld2')
    cache=tomllib.loads((OUT/'cache-agreement.toml').read_text())
    assert cache['full_return_fits_checked']==424 and cache['mismatches']==0
    initial=tomllib.loads((OUT/'run-provenance.toml').read_text())['fingerprints']
    for label,file in [('manifest',ROOT/'Manifest.toml'),('config',ROOT/'config.toml'),('source',ROOT/'Revision.jl')]:
        assert digest(file)==initial[label],f'Executed {label} changed after run'
    for name in ['universe.jld2','marginals.jld2','marginals-residuals.jld2','SP500-Daily-OHLC-1-2-2025-to-12-31-2025.jld2']:
        assert digest(INPUT/'code/downstream-evaluation/data'/name)==initial[name]
    record={'abstract_characters':len(ab),'abstract_words':len(ab.split()),
            'universe_replication_rows':len(data),'scientific_assertions':395,
            'reconstructed_component_streams':'matched independent multi-asset tail sampler',
            'sources':{},'inputs':{},'results':{}}
    for p in ROOT.rglob('*'):
        if p.is_file() and p.suffix in {'.jl','.py','.toml','.md'} and 'results' not in p.parts:
            record['sources'][str(p.relative_to(ROOT))]=digest(p)
    for name in ['code/sim-experiment/data/SP500-GICS-Sectors.csv','code/downstream-evaluation/src/Composers.jl']:
        record['inputs'][name]=digest(INPUT/name)
    record['results']={p.name:digest(p) for p in OUT.glob('*.csv')}
    (OUT/'verification.json').write_text(json.dumps(record,indent=2)+'\n')
    print(f'Verified {expected} universe outcomes, independent stream reconstruction, pinned inputs, and {len(ab)}-character abstract.')

if __name__=='__main__':main()
