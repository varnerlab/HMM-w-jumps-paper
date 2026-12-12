# Resample entire trading dates so all 491 stocks retain their same-day shocks.
include("run.jl")
using Random

function observed_panel_scores(G, members)
    days, stocks = size(G)
    standardized = (G .- mean(G; dims=1)) ./ std(G; dims=1)
    # The variance of a sum of standardized stocks counts each within-group correlation twice.
    within_sum = 0.0
    within_count = 0
    for group in members
        total = vec(sum(view(standardized,:,group); dims=2))
        within_sum += (var(total) - length(group)) / 2
        within_count += binomial(length(group),2)
    end
    all_sum = (var(vec(sum(standardized; dims=2))) - stocks) / 2
    pairs = binomial(stocks,2)
    tail = [quantile(col,.05) for col in eachcol(G)]
    count = vec(sum(G .< tail'; dims=2))
    return (within_sum/within_count, (all_sum-within_sum)/(pairs-within_count),
        100 * sum(count .* (count .- 1)) / (2 * pairs * days))
end

function panel_intervals()
    BLAS.set_num_threads(1)
    p = panel()
    later, _ = panel_2026(p.tickers)
    members = [findall(==(label), p.labels) for label in unique(p.labels)]
    rows = NamedTuple[]
    for (window,G) in [("2025",p.H), ("2026",later)]
        days = size(G,1)
        @assert all(isfinite,G)
        observed = observed_panel_scores(G, members)
        for block in (10,20,40)
            rng = Xoshiro(52000 + parse(Int,window) + 100*block)
            scores = zeros(2000,3)
            indices = Vector{Int}(undef,days)
            for draw in axes(scores,1)
                for first in 1:block:days
                    start = rand(rng,1:days)
                    for offset in 0:min(block-1,days-first)
                        indices[first+offset] = mod1(start+offset,days)
                    end
                end
                scores[draw,:] .= observed_panel_scores(G[indices,:],members)
            end
            for (j,metric) in enumerate(("within","across","joint"))
                low, high = quantile(scores[:,j],[.025,.975])
                push!(rows,(; window,block,metric,value=observed[j],low,high))
            end
        end
    end
    CSV.write(joinpath(OUT,"observed-panel-intervals.csv"),DataFrame(rows))
end

if abspath(PROGRAM_FILE) == @__FILE__
    panel_intervals()
end
