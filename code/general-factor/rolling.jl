# Refit on the previous five calendar years and score the next year.
include("validation.jl")

# Each rolling fit generates more markets than the fixed-period studies, because the median loss of
# a single year varies by about one percentage point between sets of 40 markets.
const ROLLING_REPLICATIONS = 1000

function training_closes()
    return jldopen(PRICES, "r") do f
        filter(d -> 2016 <= year(d) <= 2024, f["dates"])
    end
end

function rolling_window(p, dates, complete, year_test)
    train_closes = findall(d -> year_test-5 <= year(d) < year_test, dates)
    train = first(train_closes):last(train_closes)-1
    if year_test == 2025
        stocks, spy = p.H[:,complete], p.future_market
    else
        test_closes = findall(d -> year(d) == year_test, dates)
        test = first(test_closes):last(test_closes)-1
        stocks, spy = p.G[test,complete], p.market[test]
    end
    return train, stocks, spy
end

function rolling_study()
    BLAS.set_num_threads(1)
    p = panel()
    dates = training_closes()
    complete = findall(c -> all(isfinite, c), eachcol(p.G))
    selected = [only(findall(==(ticker), p.tickers[complete])) for ticker in ["NVDA","JNJ","JPM"]]
    labels = p.labels[complete]
    starts = ones(Int, length(complete))
    scores = NamedTuple[]
    for year_test in 2021:2025
        @info "Rolling test year" year_test
        # Each window starts at its own first close. Row i joins close i to close i+1.
        train, stocks, spy = rolling_window(p, dates, complete, year_test)
        G = p.G[train,complete]
        common = (growth_rates=G, market_growth_rates=p.market[train])
        market = JumpHMM.build(MyGeneralFactorModel, merge(common,(cholesky_step=false,)))
        general = JumpHMM.build(MyGeneralFactorModel, merge(common,(economic_factors=p.x[train,:], sector=labels)))
        training = hcat(p.market[train], G[:,selected])
        marginal, copulas = fit_copula_benchmarks(training)
        cutoff = quantile(basket_holding_period_changes(training), .05)
        observed = hcat(spy, stocks[:,selected])
        ref = (C=cor(observed), sorted=sort.(collect.(eachcol(observed))))
        fold = (; year_test, training_days=length(train), test_days=length(spy), stocks=length(complete), cutoff)
        push!(scores, (; fold..., model="Observed", seed=0, small_score(observed,ref,cutoff)...))
        # Every market seeds its own random draws, so the threads do not change the results.
        markets = Vector{Vector{NamedTuple}}(undef, ROLLING_REPLICATIONS)
        Threads.@threads for r in 1:ROLLING_REPLICATIONS
            rows = NamedTuple[]
            seed = 30000 + 1000*(year_test-2021) + r
            paths = draw_marginals(marginal, length(spy), seed)
            for (model, copula) in copulas
                draw = reorder_paths(paths, copula, seed)
                push!(rows, (; fold..., model, seed, small_score(draw,ref,cutoff)...))
            end
            for (model,fit) in [("Market",market), ("Single index",market), ("General",general)]
                simulated, factor = draw_factor_market(fit, model, length(spy), seed, starts)
                draw = hcat(factor, simulated[:,selected])
                push!(rows, (; fold..., model, seed, small_score(draw,ref,cutoff)...))
            end
            markets[r] = rows
        end
        append!(scores, reduce(vcat, markets))
    end
    CSV.write(joinpath(OUT,"rolling-four-asset.csv"), DataFrame(scores))
end

if abspath(PROGRAM_FILE) == @__FILE__
    rolling_study()
end
