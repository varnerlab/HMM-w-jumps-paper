# Fit every generator to the eligible stocks of one index list and test year, then score the 21 portfolios.
# Run from code/general-factor. LIST is yearly, november or paper, and YEAR is the test year.
# julia --project=. -t 4 experiments/index-membership-2026-12-23/study.jl fit WORK FITS LIST YEAR
# python experiments/index-membership-2026-12-23/garch.py WORK LIST-YEAR ...
# julia --project=. -t 4 experiments/index-membership-2026-12-23/study.jl score WORK FITS LIST YEAR
include("panels.jl")

const LIST = ARGS[4]
const YEAR = parse(Int, ARGS[5])
const NAME = "$LIST-$YEAR"
const MARKETS = 500 # simulated markets for each generator, as in Supplementary Table S38
const FIRST_SEED = YEAR == 2026 ? 7660 : 30000 + 1000 * (YEAR - 2021)

"""Growth rates for fitting, closes of the test year and portfolios for one list."""
function study_data()
    p = panel(save_roster=false)
    economic = refresh_data(p)
    if LIST == "paper"
        # The control uses the prices and the 453 stocks of the manuscript.
        complete = findall(c -> all(isfinite, c), eachcol(p.G))
        rows = year_rows(economic.dates, YEAR)[1]
        training = first(rows):last(rows)-1
        G, market = economic.G[training, complete], economic.market[training]
        test = YEAR == 2026 ? panel_2026(p.tickers)[1][:, complete] : rolling_window(p, training_closes(), complete, YEAR)[2]
        portfolios = Vector{Int}[]
        for k in 0:PORTFOLIO_COUNT-1
            h = sector_holdings(p.tickers, p.labels, complete; prefix=k == 0 ? "JumpHMM-5660/" : "JumpHMM-5660/$k/")
            push!(portfolios, [only(findall(==(i), complete)) for i in h])
        end
        return (; G, market, x=economic.economic[training, :], tickers=p.tickers[complete], labels=p.labels[complete], test, portfolios)
    end
    prices = read_closes()
    w = choose_stocks(prices, LIST, YEAR)
    @assert prices.dates[1:length(economic.dates)] == economic.dates
    spy = prices.closes[:, only(findall(==("SPY"), prices.tickers))]
    training = first(w.training):last(w.training)-1
    rates(rows, closes) = JumpHMM.excess_growth_rates(closes[rows, :]; rf=0.0)
    return (; G=rates(w.training, w.closes), market=vec(rates(w.training, reshape(spy, :, 1))), x=economic.economic[training, :],
        w.tickers, w.labels, test=test_rates(w.closes[w.test, :]), w.portfolios)
end

"""Annualized daily log changes of the test year, with NaN from the first day without a price."""
function test_rates(closes)
    return 252 .* diff(log.(closes); dims=1)
end

"""Daily log change of a portfolio that is rebalanced to equal weights each day, when some holdings stop trading."""
function observed_portfolio(G, columns, tickers, failures)
    daily = zeros(size(G, 1))
    for t in axes(G, 1)
        total, holdings = 0.0, 0
        for i in columns
            if isfinite(G[t, i])
                total += exp(G[t, i] / 252)
                holdings += 1
            elseif tickers[i] in failures && t > 1 && isfinite(G[t-1, i])
                # A failed company is worth zero on the first day without a price and then leaves the portfolio.
                holdings += 1
            end
        end
        daily[t] = log(total / holdings)
    end
    return daily
end

"""Fifth percentile of the 21-day log changes, in percent, for every portfolio of one simulated market."""
function portfolio_losses(G, portfolios)
    return [quantile(holding_period_log_changes(basket_log_growth(view(G, :, h))), .05) for h in portfolios]
end

"""Build the four fitted models and export the series and shocks for the GARCH fits."""
function fit_study(data)
    inputs = (growth_rates=data.G, market_growth_rates=data.market, economic_factors=data.x, sector=data.labels)
    keys = (("original", (;)), ("original-reversal", (; reversal=true)), ("replay", (; replay=true)), ("both", REPLAY_KEYS))
    for (name, options) in keys
        file = joinpath(WORK, "$NAME-$name.jld2")
        if !isfile(file)
            jldsave(file; model=JumpHMM.build(MyGeneralFactorModel, merge(inputs, options)))
        end
        println(now(), " ", NAME, " ", name)
        flush(stdout)
    end
    both = load(joinpath(WORK, "$NAME-both.jld2"), "model")
    @assert !any(isnothing, both.own_models)
    series = generator_series(both)
    reversals = [both.factor_reversals; both.own_reversals]
    shocks = [JumpHMM.remove_reversal(reversals[k], series[k]) for k in eachindex(series)]
    jldsave(joinpath(WORK, "$NAME-series.jld2"); series, shocks)
end

"""Score 500 markets of one generator, where `draw(seed)` returns the growth rates of all stocks."""
function score_generator!(rows, model, reversal, draw, portfolios)
    losses = Vector{Vector{Float64}}(undef, MARKETS)
    Threads.@threads for r in 1:MARKETS
        losses[r] = portfolio_losses(draw(FIRST_SEED + r), portfolios)
    end
    for k in eachindex(portfolios)
        q = [x[k] for x in losses]
        push!(rows, (; list=LIST, test_year=YEAR, model, reversal, portfolio=k-1, q05=median(q), lower=quantile(q, .1), upper=quantile(q, .9)))
    end
    println(now(), " ", NAME, " ", model, " ", reversal)
    flush(stdout)
end

"""Score the observed test year and every generator."""
function score_study(data)
    days = size(data.test, 1)
    rows = NamedTuple[]
    failures = String[]
    if LIST != "paper"
        reasons = CSV.read(joinpath(HERE, "results", "stopped-stocks.csv"), DataFrame; types=Dict(:ticker => String), missingstring=nothing)
        failures = reasons.ticker[reasons.treatment .== "worth zero"]
    end
    for (k, h) in enumerate(data.portfolios)
        q = quantile(holding_period_log_changes(observed_portfolio(data.test, h, data.tickers, failures)), .05)
        push!(rows, (; list=LIST, test_year=YEAR, model="Observed", reversal=false, portfolio=k-1, q05=q, lower=q, upper=q))
    end
    saved(name) = load(joinpath(WORK, "$NAME-$name.jld2"), "model")
    both = saved("both")
    fits = Dict("original" => saved("original"), "original-reversal" => saved("original-reversal"), "replay" => saved("replay"), "both" => both)

    # The original JumpHMM keeps its jump episodes.
    for (name, reversal) in (("original", false), ("original-reversal", true))
        score_generator!(rows, "Original JumpHMM", reversal, s -> JumpHMM.sample_dependence(fits[name], days; seed=s).G, data.portfolios)
    end
    for (model, name, reversal) in (("HMM-NJ", "original", false), ("Replay", "replay", false), ("HMM-NJ", "original-reversal", true), ("Replay", "both", true))
        f = with_episodes(fits[name], 0.0, 100.0)
        rev = [f.factor_reversals; f.own_reversals]
        draws = [prepare_memory(g, rev[k]) for (k, g) in enumerate([f.factor_models; f.own_models])]
        score_generator!(rows, model, reversal, s -> draw_holdings(f, draws, days, s), data.portfolios)
    end
    table = CSV.read(joinpath(WORK, "$NAME-garch.csv"), DataFrame; types=Dict(:part => String))
    for student in (false, true), reversal in (false, true)
        d = sort(table[(table.part .== (reversal ? "both" : "neither")) .& (table.student .== student), :], :series)
        @assert d.series == 1:length(both.factor_models)+length(both.own_models)
        parameters = collect(eachrow(d))
        score_generator!(rows, student ? "Student-t GARCH" : "Gaussian GARCH", reversal,
            s -> garch_market(both, parameters, student, reversal, days, s)[1], data.portfolios)
    end
    CSV.write(joinpath(WORK, "scores-$NAME.csv"), DataFrame(rows))
end

BLAS.set_num_threads(1)
data = study_data()
ARGS[1] == "fit" ? fit_study(data) : score_study(data)
