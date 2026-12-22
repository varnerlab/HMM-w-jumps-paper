# Fit the factor regressions on 2016-2024 and record the explained variance and the observed stock correlations.
# Usage: julia --project=. training_fits.jl. The DOW and SMCI histories restart at their first new closes.
include("replay_common.jl")

explained(y, residual) = 1 - sum(abs2, residual) / sum(abs2, y .- mean(y))

# Residuals of each stock after its regression on SPY and the economic series, on the stock's own dates.
function first_stage_residuals(p, starts)
    X = hcat(ones(length(p.market)), p.market, p.x)
    E = fill(NaN, size(p.G))
    for i in eachindex(starts)
        rows = starts[i]:size(p.G, 1)
        E[rows, i] = p.G[rows, i] - X[rows, :] * (X[rows, :] \ p.G[rows, i])
    end
    return E
end

# Explained variance when a stock is left out of the average of its own sector.
function without_own_stock(p, E, starts)
    sectors = sort(unique(p.labels))
    present = isfinite.(E)
    filled = ifelse.(present, E, 0.0)
    totals = hcat([vec(sum(filled[:, p.labels .== s]; dims=2)) for s in sectors]...)
    counts = hcat([vec(sum(present[:, p.labels .== s]; dims=2)) for s in sectors]...)
    return map(eachindex(starts)) do i
        rows = starts[i]:size(E, 1)
        own = findfirst(==(p.labels[i]), sectors)
        F = totals[rows, :] ./ counts[rows, :]
        F[:, own] = (totals[rows, own] .- E[rows, i]) ./ (counts[rows, own] .- 1)
        explained(p.G[rows, i], E[rows, i] - F * (F \ E[rows, i]))
    end
end

BLAS.set_num_threads(1)
p = panel(save_roster=false)
universe = CSV.read(joinpath(OUT, "universe.csv"), DataFrame)
@assert universe.ticker == p.tickers
starts = [findfirst(isfinite, c)::Int for c in eachcol(p.G)]
market = JumpHMM.build(MyGeneralFactorModel, (growth_rates=p.G, market_growth_rates=p.market, cholesky_step=false))
general = JumpHMM.build(MyGeneralFactorModel, (growth_rates=p.G, market_growth_rates=p.market, economic_factors=p.x, sector=p.labels))
E = first_stage_residuals(p, starts)
left_out = without_own_stock(p, E, starts)
variance, fits = NamedTuple[], NamedTuple[]
for (i, ticker) in enumerate(p.tickers)
    rows = starts[i]:size(p.G, 1)
    y, later = p.G[rows, i], p.H[:, i]
    predicted = market.Θ[1, i] .+ market.Θ[2, i] .* p.future_market
    push!(variance, (; ticker, sector=p.labels[i], first_date=universe.first_date[i], training_returns=universe.training_returns[i],
        market_r2=explained(y, market.U[rows, i]), economic_r2=explained(y, E[rows, i])))
    push!(fits, (; ticker, sector=p.labels[i], market_beta=market.Θ[2, i], market_intercept=100 * market.Θ[1, i] / 252,
        holdout_market_r2=explained(later, later .- predicted), full_r2=explained(y, general.U[rows, i]), without_own_r2=left_out[i]))
end
CSV.write(joinpath(OUT, "explained-variance.csv"), DataFrame(variance))
CSV.write(joinpath(OUT, "factor-fits.csv"), DataFrame(fits))
C = overlap_correlations(p.G, starts)
pairs = [(; first=p.tickers[i], second=p.tickers[j], correlation=C[i, j]) for j in eachindex(p.tickers) for i in 1:j-1]
CSV.write(joinpath(OUT, "observed-stock-correlations.csv.gz"), DataFrame(pairs); compress=true)
