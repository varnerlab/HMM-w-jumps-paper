"""Package the actual reachable LaTeX sources and figures, without scratch files."""
from pathlib import Path
import argparse
import re
import tarfile

ROOT=Path(__file__).resolve().parent

def sync_abstract():
    source = (ROOT / "sections" / "abstract.tex").read_text()
    plain = " ".join(source.split())
    if not plain or len(plain) > 1920:
        raise ValueError("The abstract must contain 1 to 1920 characters")
    if not plain.isascii() or any(mark in plain for mark in "\\\\{}$%#_^~*[]<>"):
        raise ValueError("Use plain ASCII prose in sections/abstract.tex")
    target = ROOT / "abstract.txt"
    content = plain + "\n"
    if not target.exists() or target.read_text() != content:
        target.write_text(content)


def sources():
    found=set()
    def add(path):
        path=path.resolve()
        if ROOT not in path.parents:raise ValueError(f'Outside source root: {path}')
        if not path.is_file():raise FileNotFoundError(path)
        if path in found:return
        found.add(path)
        if path.suffix not in {'.tex','.sty'}:return
        text=re.sub(r'(?<!\\)%.*','',path.read_text())
        for name in re.findall(r'\\(?:input|include)\{([^}]+)\}',text):
            p=ROOT/name
            add(p if p.suffix else p.with_suffix('.tex'))
        for name in re.findall(r'\\includegraphics(?:\[[^]]*\])?\{([^}]+)\}',text):
            p=ROOT/name
            if not p.suffix:
                p=next((p.with_suffix(ext) for ext in ['.pdf','.png','.jpg'] if p.with_suffix(ext).exists()),p)
            add(p)
        for names in re.findall(r'\\bibliography\{([^}]+)\}',text):
            for name in names.split(','):add((ROOT/name).with_suffix('.bib'))
        for names in re.findall(r'\\usepackage(?:\[[^]]*\])?\{([^}]+)\}',text):
            for name in names.split(','):
                p=(ROOT/name).with_suffix('.sty')
                if p.exists():add(p)
    add(ROOT/'Paper_v1.tex');add(ROOT/'abstract.txt')
    if (ROOT/'Paper_v1.bbl').exists():add(ROOT/'Paper_v1.bbl')
    return sorted(p.relative_to(ROOT) for p in found)

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--list',action='store_true');parser.add_argument('--abstract',action='store_true');args=parser.parse_args()
    sync_abstract()
    if args.abstract:raise SystemExit(0)
    paths=sources()
    if args.list:print(' '.join(str(p) for p in paths))
    else:
        target=ROOT/'HMM-w-jumps-arxiv-source.tar.gz'
        with tarfile.open(target,'w:gz') as archive:
            for path in paths:archive.add(ROOT/path,arcname=path,recursive=False)
        print(f'Packaged {len(paths)} reachable files into {target.name}')
