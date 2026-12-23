# Checks on simulated 491-stock markets: which market has the largest 2026 correlation error, and half-year blocks from both ends.
# Run from code/general-factor: julia --project=. -t 6 experiments/replay-review-2026-12-23/panel_checks.jl run WORK FITS
include("common.jl")
include("../../correlation_blocks.jl")

const PANEL_MARKETS = 40

"""Score one 2026 market by its correlation error and by three measures of volatility."""
function panel_market(f, draws, days, C, pairs, seed)
    G = draw_holdings(f, draws, days, seed)
    D = cor(G)
    index = basket_log_growth(G)

    # The first loading column gives the simulated SPY only through the factors, so rebuild SPY from the same stream.
    Random.seed!(seed)
    nf = length(f.factor_models)
    Z = Matrix{Float64}(undef, days, nf)
    for j in 1:nf
        Z[:, j] = draw_memory(draws[j], days)
    end
    spy = (Z * f.A' .+ f.μ')[:, 1]
    return (; seed, error=mean(abs(D[i] - C[i]) for i in pairs), correlation=mean(D[i] for i in pairs), spy_volatility=100 * std(spy) / sqrt(252),
        index_volatility=100 * std(index) * sqrt(252), stock_volatility=median(100 * std(c) / sqrt(252) for c in eachcol(G)))
end

"""Find the market with the largest error in every search and rank its volatility."""
function largest_errors(p)
    f = with_episodes(load(joinpath(FITS, "general-fixed-both.jld2"), "model"), 0.0, 100.0)
    table = CSV.read(joinpath(OUT, "replay-search-panel.csv.gz"), DataFrame)
    table = sort(table[table.model .== "General", :], [:base, :k])
    generators, reversals = [f.factor_models; f.own_models], [f.factor_reversals; f.own_reversals]
    later, _ = panel_2026(p.tickers)
    C = cor(later)
    pairs = [CartesianIndex(i, j) for j in axes(C, 2) for i in 1:j-1]
    rows = NamedTuple[]
    for d in groupby(table, :base)
        @assert d.k == eachindex(generators)
        for (g, n, prob) in zip(generators, d.n, d.p)
            g.N_buffer, g.p_replay = n, prob
        end
        draws = [prepare_memory(generators[k], reversals[k]) for k in eachindex(generators)]
        markets = Vector{NamedTuple}(undef, PANEL_MARKETS)
        Threads.@threads for r in 1:PANEL_MARKETS
            markets[r] = panel_market(f, draws, size(later, 1), C, pairs, 7660 + r)
        end
        for m in markets
            push!(rows, (; base=d.base[1], m...))
        end
    end

    # The first search must agree with the panel scores of the original study.
    original = CSV.read(joinpath(OUT, "generator-study-panel.csv"), DataFrame; types=Dict(:window => String))
    original = sort(original[(original.window .== "2026") .& (original.model .== "Replay") .& original.reversal, :], :seed)
    @assert maximum(abs.(original.pair_error .- [r.error for r in rows if r.base == 5660])) < 1e-10
    @assert maximum(abs.(original.spy_volatility .- [r.spy_volatility for r in rows if r.base == 5660])) < 1e-8
    CSV.write(joinpath(NEW, "panel-errors-2026.csv.gz"), DataFrame(rows); compress=true)
end

"""Correlation statistics over the 17 half-year blocks counted from the first day and from the last day."""
function block_ends(p)
    complete = findall(c -> all(isfinite, c), eachcol(p.G))
    days = size(p.G, 1)
    last_start = days - BLOCK_DAYS * (days ÷ BLOCK_DAYS) + 1 # the first day of blocks that end on the last day
    rows = NamedTuple[]
    record!(model, seed, G, spy) = for (origin, first_day) in (("first day", 1), ("last day", last_start))
        push!(rows, (; model, seed, origin, block_statistics(view(G, first_day:days, :), view(spy, first_day:days))...))
    end
    record!("Observed", 0, p.G[:, complete], p.market)
    fits = [("Original", with_episodes(load(joinpath(FITS, "general-fixed-original.jld2"), "model"), 1e-4, 100.0)),
        ("HMM-NJ", with_episodes(load(joinpath(FITS, "general-fixed-original.jld2"), "model"), 0.0, 100.0)),
        ("Replay", with_episodes(load(joinpath(FITS, "general-fixed-both.jld2"), "model"), 0.0, 100.0))]
    for (model, f) in fits
        markets = Vector{Any}(undef, PANEL_MARKETS)
        Threads.@threads for r in 1:PANEL_MARKETS
            path = JumpHMM.sample_dependence(f, days; seed=5660 + r)
            markets[r] = (path.G[:, complete], path.factors[:, 1])
        end
        for r in 1:PANEL_MARKETS
            record!(model, 5660 + r, markets[r]...)
        end
    end
    CSV.write(joinpath(NEW, "correlation-block-origins.csv"), DataFrame(rows))
end

BLAS.set_num_threads(1)
p = panel(save_roster=false)
block_ends(p)
println("blocks done"); flush(stdout)
largest_errors(p)
