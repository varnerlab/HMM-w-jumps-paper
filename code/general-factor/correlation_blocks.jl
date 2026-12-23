# How much does the average stock-pair correlation change from one half-year to the next?
# Uses the 2016-2024 fits saved by generator_study.jl and the stocks with complete histories.

const BLOCK_DAYS = 126

mean_correlation(C) = (sum(C) - size(C, 1)) / (size(C, 1) * (size(C, 1) - 1))

function block_statistics(G, spy)
    blocks = [first_day:first_day+BLOCK_DAYS-1 for first_day in 1:BLOCK_DAYS:size(G, 1)-BLOCK_DAYS+1]
    level = [mean_correlation(cor(view(G, b, :))) for b in blocks]
    volatility = [std(view(spy, b)) / sqrt(252) * 100 for b in blocks]
    return (; blocks=length(blocks), full=mean_correlation(cor(G)), center=mean(level), spread=std(level), lowest=minimum(level),
        highest=maximum(level), next=cor(level[1:end-1], level[2:end]), with_volatility=cor(level, volatility))
end

function block_study(p, models)
    complete = findall(c -> all(isfinite, c), eachcol(p.G))
    garch = garch_fits(1:length(models.original.factor_models)+length(p.tickers))
    on = without_jumps(models)
    jumps = set_jumps(models.replay_reversal, 1e-4)
    results = Vector{Any}(undef, REPLICATIONS)
    Threads.@threads for r in 1:REPLICATIONS
        results[r] = [(; model=name, reversal, seed=5660+r, block_statistics(G[:, complete], spy)...)
                      for (name, reversal, G, spy) in draw_markets(on, jumps, garch, size(p.G, 1), 5660 + r)]
    end
    observed = (; model="Observed", reversal=false, seed=0, block_statistics(p.G[:, complete], p.market)...)
    CSV.write(joinpath(OUT, "correlation-blocks.csv"), DataFrame([observed; reduce(vcat, results)]))
end

# Allow the seed study to reuse block_statistics without running the original study.
if abspath(PROGRAM_FILE) == @__FILE__

    # Load the original fits and compare all generators.
    include("generator_study.jl")
    BLAS.set_num_threads(1)
    p = panel(save_roster=false)
    block_study(p, fit_models(study_window(p, "fixed").data))
end
