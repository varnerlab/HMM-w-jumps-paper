"""Replay the published daily SPY notebook cells, including their original seeds and path counts."""
import argparse
import csv
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from export_spy_figures import REVISION

CELLS = {
    "L13a": ("CHEME-5660-L13a-Example-JumpHMM-SPY-Fall-2026.ipynb",
             ["fb05c32d","60f70019","d3beb46e","91bf94d3","bffde141","8c1debc3"]),
    "L13b": ("CHEME-5660-L13b-Example-JumpHMM-SPY-OutOfSample-Fall-2026.ipynb",
             ["35b179c2","cb8f881f","a5f163de","e21f5420","817a47b0"]),
}
GROUPS = {
    "L13a": 'groups = [("Observed", [g]), ("Jumps disabled", eachcol(paths_nojump)), ("Realized episode", eachcol(paths_jump[:,has_episode]))]',
    "L13b": '''ordinary = deepcopy(model)
ordinary.ϵ = 0.0
disabled = JumpHMM.simulate(ordinary, length(g); number_of_paths, seed=random_seed).growth_rates
@assert StatsBase.kurtosis.(eachcol(disabled)) ≈ report_nojump.kurtosis_sim
groups = [("Observed", [g]), ("Jumps disabled", eachcol(disabled)), ("Enabled, no episode", eachcol(paths_jump[:,without_episode])), ("Realized episode", eachcol(paths_jump[:,with_episode]))]''',
}


def replay(course):
    rows = []
    with TemporaryDirectory() as tmp:
        for name,(notebook,selected) in CELLS.items():
            folder = Path("lectures/week-13")/name
            raw = subprocess.check_output(["git","-C",str(course),"show",f"{REVISION}:{folder/notebook}"])
            cells = {c["id"]:"".join(c["source"]) for c in json.loads(raw)["cells"]}
            commands = ["using VLQuantitativeFinancePackage, Statistics, Dates, DataFrames, PrettyTables, Distributions, FileIO, JLD2, CSV",
                        "import JumpHMM, StatsBase", "using StatsBase: kurtosis",
                        "const _PATH_TO_DATA = "+json.dumps(str(course/folder/"data"))]
            commands.extend(cells[key] for key in selected)
            commands += [GROUPS[name], '''rows = NamedTuple[]
for (label,paths) in groups
    values = map(paths) do path
        centered = path .- mean(path)
        excess = mean(centered.^4) / mean(centered.^2)^2 - 3
        @assert isapprox(excess, StatsBase.kurtosis(path); atol=1e-10)
        excess
    end
    push!(rows,(;group=label,first_close=first(dates),last_close=last(dates),
                 days=length(g),paths=length(values),mean_excess=mean(values)))
end
CSV.write(ARGS[1],DataFrame(rows))''']
            script = Path(tmp)/f"{name}.jl"
            script.write_text("\n".join(commands))
            output = Path(tmp)/f"{name}.csv"
            subprocess.run(["julia","--project=.",str(script),str(output)],cwd=course,check=True)
            with output.open() as f:
                rows.extend(dict(example=name,**row) for row in csv.DictReader(f))
    destination = Path(__file__).resolve().parent/"results"/"notebook-spy-kurtosis.csv"
    with destination.open("w",newline="") as f:
        writer = csv.DictWriter(f, fieldnames=rows[0], lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("course",type=Path)
    replay(parser.parse_args().course.resolve())
