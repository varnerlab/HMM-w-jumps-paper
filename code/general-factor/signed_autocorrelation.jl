# Measure the autocorrelation of signed daily growth for SPY, the 44-stock portfolio, the 491 stocks, and the
# factor coordinates and stock residuals of the general factor model, with and without the days of 2020.
# Run with: julia --project=. -t auto signed_autocorrelation.jl
include("sector_portfolio.jl")

const LAGS = 25
const HORIZON = 21

# Autocorrelation at one lag over the kept days, with two half-widths of a 95% band around zero. The first treats
# the days as independent. The second allows the variance to change from day to day (Lo and MacKinlay, 1988).
function lag_estimate(g, keep, k)
    y = g .- mean(g[keep])
    total = sum(abs2, y[keep])
    products = Float64[]

    # Use a pair of days only when both days are kept.
    for t in k+1:length(g)
        if keep[t] && keep[t-k]
            push!(products, y[t] * y[t-k])
        end
    end
    return (value=sum(products) / total, white=1.96 / sqrt(count(keep)), robust=1.96 * sqrt(sum(abs2, products)) / total)
end

# Variance of k-day sums over k times the daily variance, from the windows whose days are all kept. The last factor
# accounts for estimating the mean, so the ratio of a reordered series averages one.
function window_ratio(g, keep, k)
    n = count(keep)
    y = g .- mean(g[keep])
    sums = Float64[]
    for t in 1:length(g)-k+1
        if all(view(keep, t:t+k-1))
            push!(sums, sum(view(y, t:t+k-1)))
        end
    end
    return mean(abs2, sums) / (k * mean(abs2, y[keep])) * (n - 1) / (n - k)
end

# Distance of the variance ratio from one in robust standard errors, from the autocorrelations below lag k.
function ratio_score(g, keep, k)
    ratio, variance = 1.0, 0.0
    for j in 1:k-1
        e = lag_estimate(g, keep, j)
        ratio += 2 * (1 - j / k) * e.value
        variance += (2 * (1 - j / k))^2 * (e.robust / 1.96)^2
    end
    return (ratio - 1) / sqrt(variance)
end

# Score one series on every set of kept days.
function score_series!(rows, group, name, g, days; splits=true)
    first_day = findfirst(isfinite, g)
    g, days = g[first_day:end], days[first_day:end]
    samples = [("All days", trues(length(days))), ("Without 2020", year.(days) .!= 2020),
        ("Without February to April 2020", .!(Date(2020,2,1) .<= days .<= Date(2020,4,30)))]
    if !splits
        samples = samples[1:1]
    end
    for (sample, keep) in samples
        estimates = [lag_estimate(g, keep, k) for k in 1:LAGS]
        push!(rows, (; group, name, sample, days=count(keep), lag_one=estimates[1].value, white=estimates[1].white,
            robust=estimates[1].robust, outside_white=count(e -> abs(e.value) > e.white, estimates),
            outside_robust=count(e -> abs(e.value) > e.robust, estimates), ratio=window_ratio(g, keep, HORIZON),
            ratio_z=ratio_score(g, keep, HORIZON)))
    end
end

function signed_autocorrelation()
    p = panel(save_roster=false)
    dates = load(PRICES, "dates")
    training = [d for d in dates if Date(2016,1,1) <= d <= Date(2024,12,31)][2:end] # each growth rate ends on this close
    @assert length(training) == size(p.G, 1)
    @assert isapprox(window_ratio(p.market, trues(length(p.market)), HORIZON), JumpHMM.variance_ratio(p.market, HORIZON))
    holdings = sector_holdings(p.tickers, p.labels, findall(c -> all(isfinite, c), eachcol(p.G)))
    basket = 252 .* log.(vec(mean(exp.(p.G[:, holdings] ./ 252), dims=2)))
    f = JumpHMM.build(MyGeneralFactorModel, (growth_rates=p.G, market_growth_rates=p.market,
        economic_factors=p.x, sector=p.labels, reversal=true))

    rows = NamedTuple[]
    score_series!(rows, "SPY", "SPY", p.market, training)
    score_series!(rows, "Portfolio", "44 stocks", basket, training)
    for (i, ticker) in enumerate(p.tickers)
        score_series!(rows, "Stock", ticker, p.G[:, i], training)
    end
    for j in axes(f.Z, 2)
        score_series!(rows, "Factor", string(j), f.Z[:, j], training)
        @assert isapprox(rows[end-2].lag_one, f.factor_reversals[j].a; atol=1e-10)
    end
    for (i, ticker) in enumerate(p.tickers)
        score_series!(rows, "Residual", ticker, f.U[:, i], training)
    end

    # The later periods have too few days to split.
    later = panel_2026(p.tickers)[2]
    for (name, g) in [("2025", p.future_market), ("2026", later)]
        score_series!(rows, "SPY later", name, g, fill(Date(parse(Int, name)), length(g)); splits=false)
    end
    table = DataFrame(rows)
    CSV.write(joinpath(OUT, "signed-autocorrelation.csv"), table)
    return table
end

if abspath(PROGRAM_FILE) == @__FILE__
    signed_autocorrelation()
end
