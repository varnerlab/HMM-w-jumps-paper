# Score 21 portfolios of 44 stocks, an equal-weight portfolio of every stock, and joint losses at cutoffs fixed in training.
# Every portfolio uses the same simulated markets. The replay settings come from the first search, base seed 5660.
# Run from code/general-factor for each fit (2021 to 2025, or fixed):
# julia --project=. -t 4 experiments/replay-review-2026-12-23/rosters.jl export WORK FITS FIT
# python experiments/replay-review-2026-12-23/rosters_garch.py WORK
# julia --project=. -t 4 experiments/replay-review-2026-12-23/rosters.jl score WORK FITS FIT
include("common.jl")

const FIT = ARGS[4]
const ROSTER_MARKETS = 500

"""Load one saved fit without jump episodes."""
saved_fit(name) = with_episodes(load(joinpath(FITS, "general-$FIT-$name.jld2"), "model"), 0.0, 100.0)

"""Growth rates of every stock in the test periods, with the stocks that enter the portfolios."""
function roster_window(p)
    complete = findall(c -> all(isfinite, c), eachcol(p.G))
    if FIT == "fixed"
        later, _ = panel_2026(p.tickers)
        stocks, training = collect(eachindex(p.tickers)), p.G
        periods = [("2025", p.H, 6660), ("2026", later, 7660)]
    else
        test_year = parse(Int, FIT)
        train, test, _ = rolling_window(p, training_closes(), complete, test_year)
        stocks, training = complete, p.G[train, complete]
        periods = [(FIT, test, 30000 + 1000 * (test_year - 2021))]
    end

    # Roster 0 is the portfolio of the paper. The others change only the text that orders the tickers.
    rosters = Vector{Int}[]
    for k in 0:20
        h = sector_holdings(p.tickers, p.labels, complete; prefix=k == 0 ? "JumpHMM-5660/" : "JumpHMM-5660/$k/")
        push!(rosters, [only(findall(==(i), stocks)) for i in h])
    end
    held = [only(findall(==(i), stocks)) for i in complete]
    cutoffs = [quantile(filter(isfinite, c), .05) for c in eachcol(training)]
    return (; periods, rosters, held, cutoffs)
end

"""Score one market: portfolio losses for every roster and joint losses of all stocks."""
function roster_scores(G, w)

    # Count the stocks below their own training cutoff on each day.
    days, stocks = size(G)
    hits = [count(G[t, i] < w.cutoffs[i] for i in 1:stocks) for t in 1:days]
    joint = 100 * sum(hits .* (hits .- 1)) / (days * stocks * (stocks - 1))
    q(columns) = quantile(holding_period_log_changes(basket_log_growth(view(G, :, columns))), .05)
    index = basket_log_growth(view(G, :, w.held))
    return (; portfolios=[q(h) for h in w.rosters], index=quantile(holding_period_log_changes(index), .05),
        single=100 * mean(hits) / stocks, joint, own=joint_losses(G), broad=100 * mean(hits .> stocks / 4),
        drawdown=largest_drawdown(basket_log_growth(view(G, :, w.rosters[1]))))
end

"""Summarize the markets of one generator in one period."""
function add_rows!(rows, extra, window, model, reversal, scores)
    for k in eachindex(first(scores).portfolios)
        q = [s.portfolios[k] for s in scores]
        push!(rows, (; fit=FIT, window, model, reversal, roster=k-1, q05=median(q), lower=quantile(q, .1), upper=quantile(q, .9)))
    end
    q = [s.index for s in scores]
    push!(rows, (; fit=FIT, window, model, reversal, roster=-1, q05=median(q), lower=quantile(q, .1), upper=quantile(q, .9)))
    for field in (:single, :joint, :own, :broad, :drawdown)
        x = [getproperty(s, field) for s in scores]
        push!(extra, (; fit=FIT, window, model, reversal, statistic=field, median=median(x), mean=mean(x), lower=quantile(x, .1), upper=quantile(x, .9)))
    end
end

"""Export the series of every generator, or score all generators."""
function rosters()
    BLAS.set_num_threads(1)
    both = saved_fit("both")
    series = generator_series(both)
    reversals = [both.factor_reversals; both.own_reversals]
    if ARGS[1] == "export"
        shocks = [JumpHMM.remove_reversal(reversals[k], series[k]) for k in eachindex(series)]
        jldsave(joinpath(WORK, "rosters-$FIT.jld2"); series, shocks)
        return
    end
    p = panel(save_roster=false)
    w = roster_window(p)
    rows, extra = NamedTuple[], NamedTuple[]
    for (window, G, _) in w.periods
        add_rows!(rows, extra, window, "Observed", false, [roster_scores(G, w)])
    end
    without = saved_fit("replay")
    models = [("HMM-NJ", false, saved_fit("original")), ("Replay", false, without), ("HMM-NJ", true, saved_fit("original-reversal")), ("Replay", true, both)]
    for (model, reversal, f) in models
        @assert !any(isnothing, f.own_models)
        rev = [f.factor_reversals; f.own_reversals]
        draws = [prepare_memory(g, rev[k]) for (k, g) in enumerate([f.factor_models; f.own_models])]
        for (window, G, first_seed) in w.periods
            scores = Vector{NamedTuple}(undef, ROSTER_MARKETS)
            Threads.@threads for r in 1:ROSTER_MARKETS
                scores[r] = roster_scores(draw_holdings(f, draws, size(G, 1), first_seed + r), w)
            end
            add_rows!(rows, extra, window, model, reversal, scores)
        end
        println(now(), " ", model, " ", reversal); flush(stdout)
    end

    # Both GARCH models use the same factor loadings and reversal estimates.
    table = CSV.read(joinpath(WORK, "rosters-garch.csv"), DataFrame; types=Dict(:fit => String, :part => String))
    for student in (false, true), reversal in (false, true)
        d = sort(table[(table.fit .== FIT) .& (table.part .== (reversal ? "both" : "neither")) .& (table.student .== student), :], :series)
        @assert d.series == eachindex(series)
        fits = collect(eachrow(d))
        for (window, G, first_seed) in w.periods
            scores = Vector{NamedTuple}(undef, ROSTER_MARKETS)
            Threads.@threads for r in 1:ROSTER_MARKETS
                X, _ = garch_market(both, fits, student, reversal, size(G, 1), first_seed + r)
                scores[r] = roster_scores(X, w)
            end
            add_rows!(rows, extra, window, student ? "Student-t GARCH" : "Gaussian GARCH", reversal, scores)
        end
        println(now(), " GARCH ", student, " ", reversal); flush(stdout)
    end
    CSV.write(joinpath(WORK, "rosters-scores-$FIT.csv"), DataFrame(rows))
    CSV.write(joinpath(WORK, "rosters-joint-$FIT.csv"), DataFrame(extra))
end

rosters()
