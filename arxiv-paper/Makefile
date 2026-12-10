LATEXMK := latexmk
LATEXMK_FLAGS := -pdf -bibtex -interaction=nonstopmode -halt-on-error

.PHONY: all pdf source clean
all: pdf
pdf:
	python3 build_release.py --abstract
	$(LATEXMK) $(LATEXMK_FLAGS) Paper_v1.tex
source: pdf
	python3 build_release.py
clean:
	$(LATEXMK) -c Paper_v1.tex
