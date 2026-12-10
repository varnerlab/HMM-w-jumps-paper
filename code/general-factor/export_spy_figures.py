"""Re-run the course plotting cells on 100 no-jump and 100 episode-containing SPY paths."""
import argparse
import os
import json
from pathlib import Path
import tempfile
import subprocess


REVISION = "ea14cc9fe851263dab33c744fbd57ff822cae046"
PAPER = Path(__file__).resolve().parents[2]
LECTURE = Path("lectures/week-13/L13a")
NOTEBOOK = "CHEME-5660-L13a-Example-JumpHMM-SPY-Fall-2026.ipynb"
SCHEMATIC = "Fig-L13a-JumpHMM-Schematic.pdf"
PANELS = {
    "8d13b5e6": "L13a-no-jumps-density",
    "e3a95f07": "L13a-no-jumps-raw-acf",
    "8b5c8204": "L13a-no-jumps-absolute-acf",
    "5a3c9e17": "L13a-jump-episode-acf",
    "f7a8d2c6": "L13a-frequent-episodes-density-acf",
    "e09b9662": "L13a-frequent-episodes-path",
}


def export(course):
    course = course.resolve()

    def course_file(path):
        return subprocess.check_output(["git","-C",str(course),"show",f"{REVISION}:{path}"])

    cells = {c["id"]:c for c in json.loads(course_file(LECTURE / NOTEBOOK))["cells"]}
    destination = PAPER / "arxiv-paper" / "figs" / "single-asset"
    destination.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as directory:
        scratch = Path(directory)
        plot_script = scratch / "lecture_plots.jl"
        commands = []
        for cell_id, stem in PANELS.items():
            source = "".join(cells[cell_id]["source"])
            if cell_id == "e09b9662":
                source = source.replace("real SPY, 2014 to 2024", "real SPY, $(year(first(dates))) to $(year(last(dates)))")
            commands.append("plot_result = " + source)
            if stem == "L13a-no-jumps-density":
                # Match the two autocorrelation canvases in Figure 3.
                commands.append("plot!(plot_result; size=(850, 390), left_margin=3Plots.mm, bottom_margin=4Plots.mm)")
            commands.append(f'savefig(plot_result, {json.dumps(str(scratch / (stem + ".svg")))})')
        plot_script.write_text("\n".join(commands))
        runner = Path(__file__).resolve().with_name("lecture_spy.jl")
        subprocess.run(["julia","--project=.",str(runner),str(plot_script)],cwd=course,
                       env={**os.environ,"GKSwstype":"100"},check=True)
        for stem in PANELS.values():
            subprocess.run(["rsvg-convert","--format=pdf","--output",str(destination / (stem+".pdf")),
                            str(scratch / (stem+".svg"))],check=True)
    (destination / SCHEMATIC).write_bytes(course_file(LECTURE / "figs" / SCHEMATIC))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("course",nargs="?",type=Path,default=PAPER.parent / "CHEME-5660-CourseRepository-Fall-2026")
    export(parser.parse_args().course)
