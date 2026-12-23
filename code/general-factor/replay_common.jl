# Helpers shared by the replay studies. They need JumpHMM.jl 0.9.0 or later, because version 0.8.0 can give different replay settings and paths.
include("factor_generators.jl")

const REPLAY_KEYS = (replay=true, reversal=true)
const PORTFOLIO_MARKETS = 1000
# Imperfect recall: a replayed day lands within this many of the 100 states of the stored state. Reported in the supplement.
const IMPERFECT_RECALL = 8

# Growth rates, factors and labels of one training window, and the test periods scored on its fit.
# The window "fixed" is 2016-2024. A year stands for the five calendar years before it.
function study_window(p, fit_window)
    complete = findall(c -> all(isfinite, c), eachcol(p.G))
    holdings = sector_holdings(p.tickers, p.labels, complete)
    if fit_window == "fixed"
        data = (growth_rates=p.G, market_growth_rates=p.market, economic_factors=p.x, sector=p.labels)
        later, _ = panel_2026(p.tickers)
        periods = [("Training", p.G[:, holdings], 5660), ("2025", p.H[:, holdings], 6660), ("2026", later[:, holdings], 7660)]
        return (; data, selected=holdings, labels=p.labels[holdings], periods)
    end
    test_year = parse(Int, fit_window)
    train, test, _ = rolling_window(p, training_closes(), complete, test_year)
    data = (growth_rates=p.G[train, complete], market_growth_rates=p.market[train],
        economic_factors=p.x[train, :], sector=p.labels[complete])
    selected = [only(findall(==(i), complete)) for i in holdings]
    periods = [(fit_window, test[:, selected], 30000 + 1000 * (test_year - 2021))]
    return (; data, selected, labels=p.labels[holdings], periods)
end

# Keep the factor generators and only the stocks listed in selected.
function keep_stocks(f, selected)
    return MyGeneralFactorModel(f.sectors, f.Θ[:, selected], f.Δ[:, selected], f.μ, f.A, f.Z, f.U[:, selected],
        f.factor_models, f.own_models[selected], f.Δt, f.factor_reversals, f.own_reversals[selected])
end

# The factor coordinates followed by the stock residuals, each on its own observed dates.
function generator_series(f)
    series = [f.Z[:, j] for j in axes(f.Z, 2)]
    for u in eachcol(f.U)
        push!(series, u[findfirst(isfinite, u):end])
    end
    return series
end

# Combine simulated factor coordinates and stock residuals with the fitted loadings.
function combine_market(f, Z, U)
    factors = Z * f.A' .+ f.μ'
    return factors * vcat(f.Θ[2:end, :], f.Δ) .+ f.Θ[1, :]' .+ U, factors
end

# Standard deviation of the absolute daily changes over their mean in each 21-day block. Moves of nearly equal size give a low value.
function size_variation(log_growth)
    blocks = [abs.(log_growth[t:t+20]) for t in 1:21:length(log_growth)-20]
    return [std(b) / mean(b) for b in blocks]
end

# Variance of 21- and 63-day sums relative to independent days, and quantiles of the 21-day changes (percent).
function holding_scores(log_growth)
    changes = holding_period_log_changes(log_growth)
    long = [100 * sum(view(log_growth, t:t+62)) for t in 1:length(log_growth)-62]
    months = [std(view(log_growth, t:t+20)) for t in 1:21:length(log_growth)-20] ./ std(log_growth)
    sizes = size_variation(log_growth)
    return (; volatility=100*std(log_growth)*sqrt(252), vr21=JumpHMM.variance_ratio(log_growth, 21),
        vr63=JumpHMM.variance_ratio(log_growth, 63), mean21=mean(changes), q01=quantile(changes, .01),
        q05=quantile(changes, .05), q50=quantile(changes, .5), q95=quantile(changes, .95), q05_63=quantile(long, .05),
        calm=quantile(months, .1), typical=quantile(months, .5), rough=quantile(months, .9),
        size_low=quantile(sizes, .1), equal_months=mean(sizes .< .45))
end
