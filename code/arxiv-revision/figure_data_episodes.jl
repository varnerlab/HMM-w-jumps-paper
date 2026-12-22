# Data for Fig. 6 (November 16, 2026): the tradeoff of jump episodes for the composed
# stocks, shown the way the CHEME 5660 L13a SPY example shows it for one asset. We keep
# the stock paths that contain a jump episode (in the market, the stock's sector, or the
# stock's own residual) and compare them with the factor model without jumps and with the
# data: the autocorrelation of |g| gains, and the excess kurtosis falls a little.
#
# Reuses the fitted models in results/fit.jld2 and every production replication
# (four seeds; 64 training-length and 512 one-year replications per seed), so the
# kurtosis means match results/conditional-stock-kurtosis.csv.
#
# Writes to results/figdata/:
#   episodes-acf-<window>.csv        per lag: observed mean ACF of |g| across stocks; mean and
#                                    5th/95th percentiles over stock paths, without jumps and
#                                    for the stock paths with an episode; the observed SPY ACF;
#                                    and the mean ACF over the market paths with an episode
#                                    (the market layer by itself, as in the L13a SPY example)
#   episodes-kurtosis-<window>.csv   histogram of path excess kurtosis (bins of width one)
#   episodes-summary.csv             path counts and mean and median excess kurtosis per group
#
# Run: julia --project=code/arxiv-revision code/arxiv-revision/figure_data_episodes.jl

include("Revision.jl")
using .Revision, JumpHMM, CSV, DataFrames, Statistics, StatsBase

const R = Revision
const FIGDATA = joinpath(R.OUT, "figdata")
const KURTOSIS_EDGES = collect(0.0:1.0:60.0)

"""
    acf_abs(x, lags) -> Vector{Float64}

Autocorrelation of the absolute growth rate `abs.(x)` at each lag in `lags`
(StatsBase.autocor, as in the L13a SPY example).
"""
function acf_abs(x::AbstractVector, lags)::Vector{Float64}
    return StatsBase.autocor(abs.(x), lags)
end

"""
    bin_index(value, edges) -> Int

The histogram bin of `value` for bins [edges[k], edges[k+1]); values below the first
edge go to bin 1 and values at or above the last edge go to the last bin.
"""
function bin_index(value::Float64, edges::Vector{Float64})::Int
    k = searchsortedlast(edges, value)
    if k < 1
        k = 1
    end
    if k > length(edges) - 1
        k = length(edges) - 1
    end
    return k
end

"""
    layer_draws(mask, off, on) -> NamedTuple

The component draws of one factorial cell, as in Revision.run_multi (the beta-drift
noise `Z` always comes from `off`).
"""
function layer_draws(mask, off, on)
    market = off
    if mask[1] == true
        market = on
    end
    sector = off
    if mask[2] == true
        sector = on
    end
    own = off
    if mask[3] == true
        own = on
    end
    return (g_m = market.g_m, m_states = market.m_states, jumps = market.jumps,
        F = sector.F, sector_jumps = sector.sector_jumps,
        E = own.E, own_jumps = own.own_jumps, Z = off.Z)
end

function main()
    mkpath(FIGDATA)
    fit, inp = R.fit_revision()
    models = fit.models
    train = JumpHMM.excess_growth_rates(inp.prices)
    test = JumpHMM.excess_growth_rates(inp.testprices)
    summary = DataFrame(window = String[], group = String[], n_paths = Int[], mean_kurt = Float64[],
        median_kurt = Float64[])
    t0 = time()
    for (window, observed, offset) in [("training", train, 0), ("holdout", test, 1_000_000)]
        n = size(observed, 1)
        ix = collect(eachindex(inp.tickers))
        if window == "holdout"
            ix = findall(inp.holdout)
        end
        M = length(ix)
        L = 252
        reps = R.CFG["training_paths_per_seed"]
        if window == "holdout"
            L = 60
            reps = R.CFG["holdout_paths_per_seed"]
        end
        lags = 1:L

        # observed: mean ACF of |g| across stocks, and each stock's excess kurtosis -
        acf_observed = zeros(L)
        kurt_observed = zeros(M)
        for (j, i) in enumerate(ix)
            acf_observed .+= acf_abs(observed[:, i + 1], lags) ./ M
            kurt_observed[j] = kurtosis(observed[:, i + 1])
        end

        # observed SPY, the market series -
        acf_spy = acf_abs(observed[:, 1], lags)

        # simulated: one ACF column per stock path, kept by group -
        acf_off = Vector{Vector{Float64}}()
        acf_active = Vector{Vector{Float64}}()
        kurt_off = Float64[]
        kurt_active = Float64[]
        kurt_inactive = Float64[]

        # simulated market layer by itself: one ACF column per market path with an episode -
        acf_market = Vector{Vector{Float64}}()
        kurt_market_off = Float64[]
        kurt_market_active = Float64[]
        for (batch, seed) in enumerate(R.CFG["seeds"])
            for rep in 1:reps
                id = offset + batch * 100_000 + rep
                off = JumpHMM.sample_draws(models["m0s0o0"], n; seed = id)
                on = JumpHMM.sample_draws(models["m1s1o1"], n; seed = id + 5_000_000)
                G_off = JumpHMM.compose(models["m0s0o0"], layer_draws((false, false, false), off, on)).G
                composed = JumpHMM.compose(models["m1s1o1"], layer_draws((true, true, true), off, on))

                # market layer: the market path without jumps, and the market path with jumps
                # when it contains an episode -
                push!(kurt_market_off, kurtosis(off.g_m))
                if any(on.jumps) == true
                    push!(acf_market, acf_abs(on.g_m, lags))
                    push!(kurt_market_active, kurtosis(on.g_m))
                end

                for i in ix
                    push!(acf_off, acf_abs(view(G_off, :, i), lags))
                    push!(kurt_off, kurtosis(view(G_off, :, i)))
                    if any(view(composed.name_jumps, :, i)) == true
                        push!(acf_active, acf_abs(view(composed.G, :, i), lags))
                        push!(kurt_active, kurtosis(view(composed.G, :, i)))
                    else
                        push!(kurt_inactive, kurtosis(view(composed.G, :, i)))
                    end
                end
            end
            @info "Episode data" window seed seconds = round(time() - t0; digits = 1)
        end

        # ACF table: observed mean, and mean and 5th/95th percentiles over stock paths -
        A_off = hcat(acf_off...)
        A_active = hcat(acf_active...)
        table = DataFrame(lag = collect(lags), observed = acf_observed,
            off_mean = vec(mean(A_off; dims = 2)), active_mean = vec(mean(A_active; dims = 2)))
        table.off_p05 = [quantile(view(A_off, k, :), 0.05) for k in 1:L]
        table.off_p95 = [quantile(view(A_off, k, :), 0.95) for k in 1:L]
        table.active_p05 = [quantile(view(A_active, k, :), 0.05) for k in 1:L]
        table.active_p95 = [quantile(view(A_active, k, :), 0.95) for k in 1:L]
        table.spy_observed = acf_spy
        table.market_active_mean = vec(mean(hcat(acf_market...); dims = 2))
        CSV.write(joinpath(FIGDATA, "episodes-acf-$(window).csv"), table)

        # kurtosis histogram, bins of width one -
        counts_off = zeros(Int, length(KURTOSIS_EDGES) - 1)
        counts_active = zeros(Int, length(KURTOSIS_EDGES) - 1)
        counts_observed = zeros(Int, length(KURTOSIS_EDGES) - 1)
        for k in kurt_off
            counts_off[bin_index(k, KURTOSIS_EDGES)] += 1
        end
        for k in kurt_active
            counts_active[bin_index(k, KURTOSIS_EDGES)] += 1
        end
        for k in kurt_observed
            counts_observed[bin_index(k, KURTOSIS_EDGES)] += 1
        end
        CSV.write(joinpath(FIGDATA, "episodes-kurtosis-$(window).csv"),
            DataFrame(left = KURTOSIS_EDGES[1:(end - 1)], right = KURTOSIS_EDGES[2:end],
                off = counts_off, active = counts_active, observed = counts_observed))
        push!(summary, (window, "observed", M, mean(kurt_observed), median(kurt_observed)))
        push!(summary, (window, "no jumps", length(kurt_off), mean(kurt_off), median(kurt_off)))
        push!(summary, (window, "all layers, with an episode", length(kurt_active), mean(kurt_active),
            median(kurt_active)))
        push!(summary, (window, "all layers, without an episode", length(kurt_inactive), mean(kurt_inactive),
            median(kurt_inactive)))
        push!(summary, (window, "observed SPY", 1, kurtosis(observed[:, 1]), kurtosis(observed[:, 1])))
        push!(summary, (window, "market layer, no jumps", length(kurt_market_off), mean(kurt_market_off),
            median(kurt_market_off)))
        push!(summary, (window, "market layer, with an episode", length(kurt_market_active),
            mean(kurt_market_active), median(kurt_market_active)))
    end
    CSV.write(joinpath(FIGDATA, "episodes-summary.csv"), summary)
    @info "Episode data complete" seconds = round(time() - t0; digits = 1)
end

main()
