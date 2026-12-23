"""Render the manuscript exhibits from the seeded experiment's row-level summaries."""
from pathlib import Path
from validation_tables import ANNUAL_RATE_PER_DAILY_PERCENT
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from factor_comparison import plot_factor_comparison
from stock_correlations import plot_stock_correlations
from replay_results import means
import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parent
PAPER = ROOT.parents[1] / "arxiv-paper"
FIG = PAPER / "figs" / "general-factor"
TAB = PAPER / "sections" / "general-factor"
DATA = ROOT / "results"
FIG.mkdir(parents=True, exist_ok=True)
TAB.mkdir(parents=True, exist_ok=True)
plt.rcParams.update({"font.family":"DejaVu Sans", "font.size":9, "axes.spines.top":False,
                     "axes.spines.right":False, "pdf.fonttype":42, "axes.titlelocation":"left",
                     "axes.titlesize":10, "axes.titleweight":"bold"})
navy, teal, rust, grey = "#19344d", "#12736c", "#ad532c", "#61717e"
names = {"Observed":"Observed", "Market":"Market only", "Sector raw":"Sectors, direct",
         "Sectors":"Sectors, mixed", "Economic":"Economic only, mixed", "Unmixed":"Economic + sectors, direct", "General":"General"}
windows = ["Training","2025"]
scores = pd.read_csv(DATA/"markets.csv")
spy = pd.read_csv(DATA/"spy.csv")
acf = pd.read_csv(DATA/"spy-acf.csv")

def save(fig, name):
    fig.savefig(FIG/f"{name}.pdf", bbox_inches="tight", pad_inches=0.06)
    plt.close(fig)

def table(name, rows):
    headers = {'market-rows': '\\begin{tabular}{lrrrrrrrr}\\toprule\n & & & & \\multicolumn{2}{c}{Signed $g_t$} & \\multicolumn{2}{c}{Magnitude $|g_t|$} & \\\\\n\\cmidrule(lr){5-6}\\cmidrule(lr){7-8}\nModel & Vol. (\\%) & 1st pct. & Ex. kurt. & Lag 1 & ACF error & Lag 1 & ACF error & Kept/drawn\\\\\\midrule', 'dependence-rows': '\\begin{tabular}{lrrrr}\\toprule\nModel & Within & Across & Pair error & Joint loss (\\%)\\\\\\midrule', 'asset-rows': '\\begin{tabular}{lrrr}\\toprule\nModel & Volatility (\\%) & Stock excess kurtosis & Stock lag-one correlation\\\\\\midrule'}
    rows = [headers[name], *rows, r"\bottomrule\end{tabular}"]
    (TAB/f"{name}.tex").write_text("\n".join(rows)+"\n")

def fmt_row(cells):
    return " & ".join(map(str,cells))+r" \\"

# Market generator, all horizons and both episode settings.
fig, axes = plt.subplots(1,2,figsize=(7.25,3),layout="constrained",sharey=True)
for ax,w,tag in zip(axes,windows,"AB"):
    for model,color,linestyle in [("Observed",navy,"-"),("Ordinary",grey,"--"),("Episodes",teal,"-")]:
        a = acf[(acf.window==w)&(acf.model==model)].groupby("lag").acf
        center = a.median()
        ax.plot(center.index,center,color=color,ls=linestyle,lw=1.7,label=model)
        if model=="Episodes":
            ax.fill_between(center.index,a.quantile(.1).to_numpy(),a.quantile(.9).to_numpy(),
                            color=teal,alpha=.15,linewidth=0)
    ax.axhline(0,color="#879198",lw=.6)
    ax.set(xlabel="Lag (trading days)",title=f"{tag}   {w}",xticks=[1,5,10,15,20,25])
axes[0].set_ylabel("Autocorrelation of |g|")
axes[1].legend(frameon=False,fontsize=8)
save(fig,"market-persistence")

# Historical stock fits and the correlation errors of the simulated markets.
plot_factor_comparison(DATA, FIG / "factor-comparison.pdf")

# Display individual stock pairs in the same sector order in each market.
plot_stock_correlations(DATA, FIG/"sector-correlations.pdf")

def panel_rows(frame, model_names, fields):
    rows = []
    for w in ["Training", "2025", "2026"]:
        rows.append(fmt_row([r"\emph{"+w+"}"] + [""] * len(fields)))
        for m, display in model_names.items():
            sample = frame[(frame.window==w)&(frame.model==m)]
            assert len(sample)>0
            rows.append(fmt_row([display]+[f"{sample[f].median():.{digits}f}" for f,digits in fields]))
        if w != "2026":
            rows.append(r"\midrule")
    return rows

# Compare disabled paths with realized episodes at the selected setting.
direct = pd.read_csv(DATA/"spy-pareto-paths.csv")
signed_first = pd.read_csv(DATA/"single-spy-acf.csv.gz").query("lag == 1")[["window", "model", "seed", "signed"]]
direct = direct.merge(signed_first, on=["window", "model", "seed"], how="left", validate="one_to_one")
direct = direct.rename(columns={"signed":"signed1", "signed_acf":"signed_error", "acf":"magnitude_error"})
assert direct.signed1.notna().all()
market_rows = []
for window, period in [("Training","2016--2024"),("2025","2025"),("2026","2026 through November 24")]:
    if market_rows:
        market_rows.append(r"\midrule")
    market_rows.append(fmt_row([r"\multicolumn{9}{l}{\emph{" + period + "}}"]))
    for model, label in [("Observed","Observed"),("Ordinary","Jumps disabled"),("Episode","With an episode")]:
        group = direct[(direct.window == window) & (direct.model == model)]
        episode = group.forced > 0
        if model == "Observed":
            assert len(group) == 1
            errors, count = ["---", "---"], "---"
        else:
            assert len(group) == 100 and group.seed.is_unique
            assert episode.eq(model != "Ordinary").all()
            errors = [f"{group.signed_error.median():.3f}", f"{group.magnitude_error.median():.3f}"]
            count = f"{len(group)}/{group.candidate.max():,}"
        market_rows.append(fmt_row([label, f"{group.volatility.median():.2f}", f"{group.q01.median():.2f}",
                                    f"{group['kurt'].mean():.2f}", f"{group.signed1.median():.3f}", errors[0],
                                    f"{group.abs1.median():.3f}", errors[1], count]))
table("market-rows", market_rows)
table("dependence-rows",panel_rows(scores,names,[("within",3),("across",3),("pair_error",3),("joint",2)]))
# The general model appears twice in this table, with the original JumpHMM and with the replay model as the generator.
replay_specs = means(DATA, "spec")
asset_rows = []
for line in panel_rows(scores, names, [("volatility",2),("stock_kurt",2),("stock_acf",3)]):
    asset_rows.append(line)
    if line.startswith("General &"):
        window = ["Training", "2025", "2026"][sum(r.startswith("General &") for r in asset_rows) - 1]
        v = replay_specs.loc[(window, "General")]
        asset_rows.append(fmt_row(["General, replay model", f"{v.volatility:.2f}", f"{v.stock_kurt:.2f}", f"{v.stock_acf:.3f}"]))
table("asset-rows", asset_rows)

lecture = pd.read_csv(DATA / "lecture-spy.csv")
lecture_paths = pd.read_csv(DATA / "lecture-spy-paths.csv")
columns = [r"\begin{tabular}{lrrrrrr}\toprule",
           fmt_row(["SPY sample", "Lag 1", "Lag 5", "Lag 25", "Excess kurtosis", "SD ratio", "Kept/drawn"]),
           r"\midrule"]
for record in lecture.itertuples(index=False):
    sample = lecture_paths[lecture_paths.group == record.group]
    count = "---"
    if record.group != "Observed":
        assert len(sample) == 100 and sample.seed.is_unique
        assert ((sample.forced_days > 0) == (record.group != "Ordinary")).all()
        count = f"{len(sample)}/{sample.candidate.max():,}"
    display = {"Paths with an episode": "Fitted trigger",
               "Frequent episodes": "Tenfold trigger"}.get(record.group, record.group)
    columns.append(fmt_row([display, *[f"{v:.3f}" for v in record[1:]], count]))
columns.append(r"\bottomrule\end{tabular}")
(TAB/"lecture-rows.tex").write_text("\n".join(columns)+"\n")

# The original examples use unequal sample counts. Keep the realized-episode denominators visible.
replay = pd.read_csv(DATA/"notebook-spy-kurtosis.csv")
reference_rows = [r"\begin{tabular}{lrr}\toprule",
                  fmt_row(["SPY sample","Series","Excess kurtosis"]),r"\midrule"]
for i, (_,period) in enumerate(replay.groupby("example",sort=False)):
    if i:
        reference_rows.append(r"\midrule")
    start, end = period.first_close.iloc[0][:10],period.last_close.iloc[0][:10]
    days = int(period.days.iloc[0])
    reference_rows.append(fmt_row([r"\multicolumn{3}{l}{\emph{" + f"{start} to {end} ({days:,} daily growth rates)" + "}}"]))
    for entry in period.itertuples(index=False):
        reference_rows.append(fmt_row([entry.group,entry.paths,f"{entry.mean_excess:.3f}"]))
reference_rows.append(r"\bottomrule\end{tabular}")
(TAB/"source-kurtosis-rows.tex").write_text("\n".join(reference_rows)+"\n")


def emit_rows(name, alignment, headers, records):
    lines = [r"\begin{tabular}{" + alignment + r"}\toprule", fmt_row(headers),r"\midrule"]
    lines.extend(fmt_row(record) for record in records)
    lines.append(r"\bottomrule\end{tabular}")
    (TAB/f"{name}-rows.tex").write_text("\n".join(lines)+"\n")

confirmed = pd.read_csv(DATA/"spy-pareto-confirmation.csv")
audit = pd.read_csv(DATA/"spy-pareto-audit.csv")
chosen, = confirmed[confirmed.selected].itertuples(index=False)
observed = direct.query("window == 'Training' and model == 'Observed'").iloc[0]
tolerance = chosen.tolerance
grid = confirmed.loc[confirmed.source == "Grid"]
grid_choice = grid.loc[grid["tail"] <= tolerance].nsmallest(1,"clustering").iloc[0]
curve = [f"rho{k}" for k in range(1,26)]
target_curve = observed[curve].astype(float)
target_excess = observed["kurt"]
assert len(confirmed) == len(confirmed.drop_duplicates(["epsilon","duration"]))
assert np.allclose((confirmed[curve]-target_curve).abs().mean(axis=1),confirmed.clustering)
assert np.allclose((confirmed.excess-target_excess).abs(),confirmed["tail"])

def setting_cells(v):
    return [f"{v.epsilon:.6f}", f"{v.duration:.1f}", f"{v.clustering:.3f}",
            f"{v.excess:.2f}",f"{v['tail']:.2f}"]

records = []
for label, v in [("Jumps disabled",confirmed.loc[confirmed.source=="Ordinary"].iloc[0]),
                 ("Smallest tail gap",confirmed.nsmallest(1,"tail").iloc[0]),
                 ("Grid at 10\\%",grid_choice),("Grid + POETs at 10\\%",confirmed[confirmed.selected].iloc[0]),
                 ("Smallest clustering error",confirmed.nsmallest(1,"clustering").iloc[0])]:
    records.append([label,*setting_cells(v)])
emit_rows("joint-frontier","lrrrrr",["Selection",r"$\epsilon$",r"$\lambda$ (days)","Clustering error","Excess kurtosis","Tail gap"],records)
records = []
for w, label in [("Training","2016--2024"),("2025","2025"),("2026","2026 to Nov. 24")]:
    period = direct[direct.window==w]
    obs = period[period.model=="Observed"].iloc[0]
    group = period[period.model=="Unconditional"]
    assert len(group)==100 and group.seed.is_unique
    clustering = (group[curve].mean()-obs[curve].astype(float)).abs().mean()
    records.append([label,int(group.forced.gt(0).sum()),f"{clustering:.3f}",
                    f"{abs(group['kurt'].mean()-obs['kurt']):.2f}"])
emit_rows("joint-periods","lrrr",["SPY sample","With episode / 100","Clustering error","Tail gap"],records)
records=[]
for fraction in [.05,.10,.20]:
    v=confirmed[confirmed["tail"]<=fraction*abs(target_excess)].nsmallest(1,"clustering").iloc[0]
    records.append([f"{100*fraction:.0f}\\%",*setting_cells(v)])
emit_rows("calibration","lrrrrr",["Tolerance",r"$\epsilon$",r"$\lambda$ (days)","Clustering error","Excess kurtosis","Tail gap"],records)
records=[]
for label,v in [("Grid",grid_choice),("Grid + POETs",confirmed[confirmed.selected].iloc[0])]:
    batches=audit[(audit.epsilon==v.epsilon)&(audit.duration==v.duration)]
    assert len(batches)==10 and batches.paths.eq(100).all()
    c=(batches[curve].mean()-target_curve).abs().mean()
    k=batches.excess.mean()
    records.append([label,f"{c:.3f}",f"{k:.2f}",f"{abs(k-target_excess):.2f}",
                    f"{batches['tail'].min():.2f} to {batches['tail'].max():.2f}",
                    f"{(batches['tail']<=tolerance).sum()}/10"])
emit_rows("clustering","lrrrrr",["Search","Clustering error","Excess kurtosis","Tail gap","Batch gap range","Within tolerance"],records)
rate=grid_choice.epsilon
records=[]
for v in grid[grid.epsilon==rate].sort_values("duration").itertuples():
    records.append([f"{v.duration:.0f}",f"{v.lag5:.3f}",f"{v.lag25:.3f}",f"{v.excess:.2f}",
                    f"{v.clustering:.3f}",f"{v.tail:.2f}"])
emit_rows("duration","rrrrrr",[r"$\lambda$ (days)","Lag 5","Lag 25","Excess kurtosis","Clustering error","Tail gap"],records)

# Match the pale plotting field and navy curves of the single-asset SPY figures.
fig, axes = plt.subplots(1,2,figsize=(7.2,3.55),layout="constrained")
front = confirmed.loc[confirmed.front].sort_values("clustering")
for ax,title in zip(axes,["A   All settings","B   Near the tail tolerance"]):
    ax.set_facecolor("#f2f2f2")
    ax.grid(True,color="white",linewidth=1)
    ax.set_axisbelow(True)
    ax.scatter(confirmed.clustering,confirmed["tail"],s=15,facecolor="none",
               edgecolor="#848991",linewidth=.65,label="Evaluated setting")
    ax.scatter(front.clustering,front["tail"],s=15,c="#12296b",label="Pareto front")
    ax.axhline(tolerance,color="#333333",ls="--",lw=1,label="10% tolerance")
    ax.scatter(chosen.clustering,chosen.tail,marker="o",s=62,c="#b12b31",edgecolor="black",
               linewidth=.9,zorder=5,label="Selected setting")
    ax.set_title(title,loc="left")
    ax.set_xlabel("Clustering error")
axes[0].set(xlim=(0,.275),ylim=(-.22,12),ylabel="Absolute excess-kurtosis gap")
axes[1].set(xlim=(.085,.27),ylim=(-.04,2.55))
axes[1].legend(loc="upper right",fontsize=7.6,frameon=True,facecolor="white",framealpha=.95)
save(fig,"spy-pareto")
