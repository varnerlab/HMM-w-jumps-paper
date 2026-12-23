# Refit the 44-stock portfolio under one change at a time and score every generator on the later periods.
# The cases are a common 453-stock roster, a 2021-2025 fit for partial 2026, other factor orders and other hidden Markov settings.
# Run from code/general-factor for each fit (2021 to 2025, fixed, or refit for the 2021-2025 window):
# julia --project=. -t 4 experiments/replay-review-2026-12-23/cases.jl export WORK FITS FIT
# python experiments/replay-review-2026-12-23/cases_garch.py WORK
# julia --project=. -t 4 experiments/replay-review-2026-12-23/cases.jl score WORK FITS FIT
include("common.jl")
include("../../portfolio_refresh.jl")
using JumpHMM: MyReversalModel, MyJumpHiddenMarkovModel

const FIT = ARGS[4]
const CASE_SEARCHES = FIT == "refit" ? (5660:5669) : (5660:5664) # the first ten or five of the 100 searches
const SETTINGS = (number_of_states=100, ν=5.0, ϵ=1e-4, λ=100.0, Δt=1/252)

"""Build a 60-series model with its reversal models, shocks and random streams."""
function make_case(name, f, periods, streams; kinds=("neither", "both"), garch=true)
    series = generator_series(f)
    reversals = [f.factor_reversals; f.own_reversals]
    @assert length(series) == length(streams) == 60
    shocks = [JumpHMM.remove_reversal(reversals[k], series[k]) for k in 1:60]
    return (; name, f, periods, streams, series, reversals, shocks, kinds, garch)
end

"""Fit the factor model on the 453 stocks with complete histories, over the given growth rates."""
function common_roster_case(name, p, data, rows, complete, periods)
    f = JumpHMM.build(MyGeneralFactorModel, (growth_rates=data.G[rows, complete], market_growth_rates=data.market[rows],
        economic_factors=data.economic[rows, :], sector=p.labels[complete], reversal=true))
    @assert !any(isnothing, f.own_models)
    selected = [only(findall(==(i), complete)) for i in sector_holdings(p.tickers, p.labels, complete)]
    nf = length(f.factor_models)
    return make_case(name, keep_stocks(f, selected), periods, [collect(1:nf); nf .+ selected])
end

"""Change the order in which the factors enter the Cholesky factor, or use the symmetric square root of the covariance."""
function reordered(f, order)

    # Recover the factor series, which do not depend on the coordinates.
    Y = f.Z * f.A' .+ f.μ'
    X = Y .- mean(Y; dims=1)
    A = zeros(size(f.A))
    if order == "symmetric"
        A = Matrix(sqrt(Symmetric(cov(X))))
    else
        # Columns of the mixing matrix stay in the new order, and its rows return to the original order of the factors.
        A[order, :] = Matrix(cholesky(Symmetric(cov(X[:, order]))).L)
    end
    Z = X / A'
    @assert isapprox(cov(Z), I; atol=1e-8) && isapprox(Z * A' .+ mean(Y; dims=1), Y; atol=1e-6)
    changed = deepcopy(f)
    changed.A, changed.Z = A, Z
    changed.factor_reversals .= JumpHMM.estimate_reversal([Z[:, j] for j in axes(Z, 2)])
    return changed
end

"""List the cases of one fit."""
function build_cases()
    p = panel(save_roster=false)
    if FIT == "refit"
        data = refresh_data(p)
        complete = findall(c -> all(isfinite, c), eachcol(p.G))
        holdings = sector_holdings(p.tickers, p.labels, complete)
        later, _ = panel_2026(p.tickers)
        periods = [("2025", p.H[:, holdings], 6660), ("2026", later[:, holdings], 7660)]

        # The first case changes only the roster of the original fixed fit. The second also moves its training window.
        training = 1:size(p.G, 1)
        closes = findall(d -> 2021 <= year(d) <= 2025, data.dates)
        rolling = first(closes):last(closes)-1
        return [common_roster_case("453 stocks, 2016-2024", p, data, training, complete, periods),
            common_roster_case("453 stocks, 2021-2025", p, data, rolling, complete, periods[2:2])]
    end

    # The other cases start from the saved fit with the reversal term.
    w = study_window(p, FIT)
    full = load(joinpath(FITS, "general-$FIT-both.jld2"), "model")
    f = keep_stocks(full, w.selected)
    streams = [collect(1:16); 16 .+ w.selected]
    periods = [x for x in w.periods if x[1] != "Training"]
    economic, sectors = 2:5, 6:16
    return [make_case("order: economic, market, sectors", reordered(f, [economic; 1; sectors]), periods, streams; kinds=("both",)),
        make_case("order: sectors, market, economic", reordered(f, [sectors; 1; economic]), periods, streams; kinds=("both",)),
        make_case("order: symmetric root", reordered(f, "symmetric"), periods, streams; kinds=("both",)),
        [make_case(name, f, periods, streams; kinds=("both",), garch=false) for name in keys(HMM_CHANGES)]...]
end

"""Fit a hidden Markov model to one series under a named change."""
function changed_hmm(x, change)
    states = get(change, :states, 100)
    g = JumpHMM.build(MyJumpHiddenMarkovModel, merge(SETTINGS, (growth_rates=x, number_of_states=states)))
    g.emission_σ = get(change, :scale, 1.0) .* g.emission_σ
    g.N_recall = get(change, :recall, 0)
    prior = get(change, :prior, 0.0)

    # Spread a number of pseudocounts evenly over each row before normalizing it.
    if prior > 0
        s = JumpHMM.assign_states(g.boundaries, x)
        counts = fill(prior / states, states, states)
        for t in 2:length(s)
            counts[s[t-1], s[t]] += 1
        end
        g.transition = counts ./ sum(counts; dims=2)
        g.stationary = JumpHMM.stationary_distribution(g.transition)
    end
    return g
end

const HMM_CHANGES = Dict("base" => (;), "matched emission variance" => (; scale=sqrt(3/5)), "20 states" => (; states=20), "transition pseudocount 5" => (; prior=5.0), "recall width 8, same settings" => (; recall=8, retune=false))

"""Score 1,000 markets of the no-replay and replay models for every search."""
function score_hmm!(rows, c, kind, settings)
    inputs = kind == "both" ? c.shocks : c.series
    change = get(HMM_CHANGES, c.name, (;))
    generators = Vector{MyJumpHiddenMarkovModel}(undef, 60)
    Threads.@threads for k in 1:60
        generators[k] = changed_hmm(inputs[k], change)
    end
    record!(model, base) = for period in c.periods
        draws = [prepare_memory(generators[k], kind == "both" ? c.reversals[k] : nothing) for k in 1:60]
        scores = score_markets(c.f, draws, period)
        push!(rows, (; fit=FIT, case=c.name, window=period[1], model, reversal=kind == "both", base, summarize_markets(scores.ordered, scores.observed)...))
    end
    if c.garch
        for g in generators
            g.ϵ, g.p_replay = 0.0, 0.0
        end
        record!("HMM-NJ", 0)
    end

    # Repeat the search for every series, with the streams of the original fits.
    for base in CASE_SEARCHES
        if get(change, :retune, true)
            Threads.@threads :dynamic for k in 1:60
                generators[k].ϵ = 1e-4
                tuned = JumpHMM.tune_replay(generators[k], inputs[k]; seed=JumpHMM._replay_seed(base, c.streams[k]))
                generators[k].N_buffer, generators[k].p_replay = tuned.N_buffer, tuned.p_replay
            end
        else
            apply_choice!(generators, settings[(FIT, "both", base)])
        end

        # The unchanged case must recover the settings of the original search.
        if c.name == "base"
            @assert [(g.N_buffer, g.p_replay) for g in generators] == settings[(FIT, "both", base)]
        end
        for g in generators
            g.ϵ = 0.0
        end
        record!("Replay", base)
    end
end

"""Score 1,000 markets of both GARCH models."""
function score_garch!(rows, c, kind)
    table = CSV.read(joinpath(WORK, "cases-garch.csv"), DataFrame; types=Dict(:fit => String))
    for student in (false, true)
        d = sort(table[(table.fit .== FIT) .& (table.case .== c.name) .& (table.kind .== kind) .& (table.student .== student), :], :series)
        @assert d.series == 1:60
        fits = collect(eachrow(d))
        for (window, G, first_seed) in c.periods
            observed = basket_log_growth(G)
            magnitude = lag_correlations(abs.(observed))
            scores = Vector{NamedTuple}(undef, PORTFOLIO_MARKETS)
            Threads.@threads for r in 1:PORTFOLIO_MARKETS
                X, _ = garch_market(c.f, fits, student, kind == "both", size(G, 1), first_seed + r)
                scores[r] = history_scores(basket_log_growth(X), magnitude)
            end
            push!(rows, (; fit=FIT, case=c.name, window, model=student ? "Student-t GARCH" : "Gaussian GARCH", reversal=kind == "both", base=0,
                summarize_markets(scores, history_scores(observed, magnitude))...))
        end
    end
end

"""Export the series of each case, or score each case."""
function run_cases()
    BLAS.set_num_threads(1)
    cases = build_cases()
    if ARGS[1] == "export"
        used = [c for c in cases if c.garch]
        jldsave(joinpath(WORK, "cases-$FIT.jld2"); names=[c.name for c in used], series=[c.series for c in used], shocks=[c.shocks for c in used])
        return
    end
    settings = saved_settings()
    rows = NamedTuple[]
    for c in cases, kind in c.kinds
        score_hmm!(rows, c, kind, settings)
        c.garch && score_garch!(rows, c, kind)
        println(now(), " ", c.name, " ", kind); flush(stdout)
        CSV.write(joinpath(WORK, "cases-scores-$FIT.csv"), DataFrame(rows))
    end
end

run_cases()
