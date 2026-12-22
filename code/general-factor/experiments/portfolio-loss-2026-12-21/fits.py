import sys, warnings; sys.path.insert(0, __import__("os").path.abspath(__file__ + "/../../..")); sys.dont_write_bytecode=True
import numpy as np, pandas as pd, h5py
from concurrent.futures import ProcessPoolExecutor
from scipy.signal import lfilter
from factor_generators_garch import targeted_fit
warnings.filterwarnings("ignore")
D=sys.argv[1]+"/"; K=[10,21,42,63,126]
def vr(x,k):
    c=np.r_[0,np.cumsum(x-x.mean())]; s=c[k:]-c[:-k]; return s.var()/(k*x.var())
def lag1(y): return np.corrcoef(y[1:],y[:-1])[0,1]
def innovations(y,a,kappa,rho):
    y=y-y.mean(); d=lfilter([1],[1,-rho],y); return y[1:]-a*y[:-1]+kappa*d[:-1]
def pooled(task):
    window,kind,group=task; rng=np.random.default_rng(7)
    lag=[lag1(y) for y in group]; base=np.mean([[vr(rng.permutation(y),k) for k in K] for y in group for _ in range(6)],axis=0); best=(9,)
    for rho in (.95,.97,.98,.985,.99,.995):
        for kappa in (0,.002,.004,.006,.008,.01,.0125,.015,.02,.025,.03,.04):
            err=np.mean((np.mean([[vr(innovations(y,a,kappa,rho),k) for k in K] for y,a in zip(group,lag)],axis=0)-base)**2)
            if err<best[0]: best=(err,kappa,rho)
    return window,kind,best[1],best[2],np.mean([[vr(y,k) for k in K] for y in group],axis=0).round(2).tolist()
def garch(task):
    window,k,y,rev=task; out=[]
    for treated,x in ((0,y-y.mean()),(1,innovations(y,*rev))):
        for student in (0,1):
            s=x.std(); q=targeted_fit(x/s,bool(student)); out.append(dict(window=window,series=k,treated=treated,student=student,omega=q[1]*s*s,alpha=q[2],beta=q[3],nu=q[4] if student else 0))
    return out
if __name__=="__main__":
    data={}
    for w in ["fixed",*map(str,range(2021,2026))]:
        with h5py.File(D+f"fit-{w}.jld2") as f: data[w]=[f[r][:] for r in f["series"][:]]
    rng=np.random.default_rng(1); tasks=[]
    for w,s in data.items():
        own=[y for y in s[16:] if len(y)==len(s[0])]; own=[own[i] for i in rng.choice(len(own),44,replace=False)]
        tasks+=[(w,"factor",s[:16]),(w,"own",own)]
    with ProcessPoolExecutor(24) as pool:
        rev={}
        for w,kind,kappa,rho,raw in pool.map(pooled,tasks): rev[w,kind]=(kappa,rho); print(w,kind,"kappa",kappa,"rho",rho,"raw VR",raw)
        jobs,rows=[],[]
        for w,s in data.items():
            for k,y in enumerate(s,start=1):
                r=(lag1(y),*rev[w,"factor" if k<=16 else "own"]); jobs.append((w,k,y,r)); rows.append(dict(window=w,series=k,a=r[0],kappa=r[1],rho=r[2]))
        g=[r for x in pool.map(garch,jobs,chunksize=8) for r in x]
    pd.DataFrame(rows).to_csv(D+"reversal.csv",index=False); pd.DataFrame(g).to_csv(D+"garch.csv",index=False)
