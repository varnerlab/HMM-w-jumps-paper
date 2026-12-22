import sys
import pandas as pd, numpy as np
D=sys.argv[1]+"/"; pd.set_option("display.width",260)
d=pd.concat([pd.read_csv(D+f"{c}-{w}.csv",dtype={"window":str}) for c in ("contest","contest2","contest3") for w in ("fixed",*range(2021,2026))]).drop_duplicates(["window","model","treatment","r"]); d["m"]=d.model+" "+d.treatment.fillna("")
o=d[d.model=="Observed"].set_index("window"); s=d[d.model!="Observed"]; order=list(dict.fromkeys(s.m))
c=["kurt","signed1","signed","magnitude1","magnitude","vol","within_error","across_error","joint","vr21","vr63","q01","q05","q95","q05_63"]
print("TRAINING"); t=s[s.window=="Training"].groupby("m")[c].median(); t["kurt"]=s[s.window=="Training"].groupby("m")["kurt"].mean()
print(pd.concat([o.loc[["Training"],c],t.loc[order]]).round(3).to_string())
years=["2021","2022","2023","2024","2025","2026"]; r=[]
print("\nObserved q05:",o.loc[years,"q05"].round(2).to_dict())
for m in order:
    e=dict(m=m)
    for y in years:
        x=s[(s.m==m)&(s.window==y)]; e[y]=x.q05.median(); e["d"+y[2:]]=(x.q05<o.q05[y]).mean()
    z=[(s[(s.m==m)&(s.window==y)],o.loc[y]) for y in years]
    crps=lambda col:np.mean([np.abs(x[col].values-ob[col]).mean()-.5*np.abs(x[col].values[:,None]-x[col].values[None]).mean() for x,ob in z])
    e.update(mae=np.mean([abs(x.q05.median()-ob.q05) for x,ob in z]),crps05=crps("q05"),crps95=crps("q95"),crps01=crps("q01"),kurt=crps("kurt"),signed=np.mean([x.signed.median() for x,_ in z]),mag=np.mean([x.magnitude.median() for x,_ in z]),within=np.mean([x.within_error.median() for x,_ in z]),across=np.mean([x.across_error.median() for x,_ in z]),joint=np.mean([abs(x.joint.median()-ob.joint) for x,ob in z]))
    r.append(e)
r=pd.DataFrame(r).set_index("m"); print(r[years+["mae","crps05","crps01","crps95"]].round(2).to_string()); print("share of simulated markets with a deeper loss"); print(r[["d"+y[2:] for y in years]].round(2).to_string()); print(r[["kurt","signed","mag","within","across","joint"]].round(3).to_string())

# Paired uncertainty over simulated markets for the average miss in the 5th percentile
rng=np.random.default_rng(2)
def boot(m):
    v=[]
    for _ in range(1000): v.append(np.mean([abs(np.median(rng.choice(s[(s.m==m)&(s.window==y)].q05.values,200))-o.q05[y]) for y in years]))
    return np.quantile(v,[.025,.975]).round(2)
for m in ("original raw","severity reversal","t raw","t reversal","n raw","n reversal","hybrid raw","hybrid reversal","resampled raw","resampled reversal","replay std","replay reversal","common std","common reversal","jumps std","jumps reversal"): print(m,boot(m))
