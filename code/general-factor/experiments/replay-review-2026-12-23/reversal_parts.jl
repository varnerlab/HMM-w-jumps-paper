# Separate the two parts of the reversal term: the coefficient on the preceding day and the slow pull.
# Each variant refits the shocks, the hidden Markov models, the replay settings and the GARCH models.
# Run from code/general-factor for each fit (2021 to 2025, or fixed), in this order:
# julia --project=. -t 4 experiments/replay-review-2026-12-23/reversal_parts.jl fit WORK FITS FIT
# python experiments/replay-review-2026-12-23/reversal_garch.py WORK
# julia --project=. -t 4 experiments/replay-review-2026-12-23/reversal_parts.jl garch WORK FITS FIT
include("common.jl")
using JumpHMM: MyReversalModel, MyJumpHiddenMarkovModel

const FIT = ARGS[4]
const SEARCHES_USED = 5660:5679 # the first 20 of the 100 searches, fixed before any result was seen
const PARTS = ("daily only", "slow only", "both", "both, daily part without 2020")
const PULLS = [0.0, 0.002, 0.004, 0.006, 0.008, 0.01, 0.0125, 0.015, 0.02, 0.025, 0.03, 0.04]
const DECAYS = [0.95, 0.97, 0.98, 0.985, 0.99, 0.995]
const HORIZONS = [10, 21, 42, 63, 126]

"""Lag-one autocorrelation, optionally from the pairs of days that both fall outside 2020."""
function lag_one(series, years; skip_2020=false)
    if !skip_2020
        return JumpHMM.autocor(series, [1])[1]
    end

    # Center and scale by the kept days only.
    keep = years .!= 2020
    y = series .- mean(series[keep])
    products = 0.0
    for t in 2:length(y)
        if keep[t] && keep[t-1]
            products += y[t] * y[t-1]
        end
    end
    return products / sum(abs2, y[keep])
end

"""Mean squared gap between the group's average variance ratios and one, for one pull and one decay."""
function pull_error(series, averages, daily, pull, decay)

    # Skip pairs that are unstable for any series in the group.
    if pull >= (1 + minimum(daily)) * (1 + decay)
        return Inf
    end
    ratios = zeros(length(HORIZONS))
    for k in eachindex(series)
        m = JumpHMM.build(MyReversalModel, (μ=averages[k], a=daily[k], κ=pull, ρ=decay))
        shocks = JumpHMM.remove_reversal(m, series[k])
        for h in eachindex(HORIZONS)
            ratios[h] += JumpHMM.variance_ratio(shocks, HORIZONS[h]) / length(series)
        end
    end
    return mean((ratios .- 1) .^ 2)
end

"""Repeat the package's grid search for the shared pull and decay at given daily coefficients."""
function shared_pull(series, daily)
    averages = mean.(series)
    pairs = [(pull, decay) for decay in DECAYS for pull in PULLS] # the order of the package, so ties resolve in the same way
    errors = fill(Inf, length(pairs))
    Threads.@threads for i in eachindex(pairs)
        errors[i] = pull_error(series, averages, daily, pairs[i]...)
    end
    best = argmin(errors)
    return (; κ=pairs[best][1], ρ=pairs[best][2], error=errors[best])
end

"""Estimate one variant of the reversal for a group of series."""
function reversal_group(series, years, part)

    # The slow-only variant has no daily coefficient, and the daily-only variant has no pull.
    daily = zeros(length(series))
    if part != "slow only"
        daily = [lag_one(series[k], years[k]; skip_2020=part == "both, daily part without 2020") for k in eachindex(series)]
    end
    pull = part == "daily only" ? (; κ=0.0, ρ=0.95, error=NaN) : shared_pull(series, daily)
    models = [JumpHMM.build(MyReversalModel, (μ=mean(series[k]), a=daily[k], κ=pull.κ, ρ=pull.ρ)) for k in eachindex(series)]
    return models, pull
end

"""Load the full fit and return its series, their calendar years and the 60 positions of the portfolio."""
function portfolio_series(p, w)
    full = load(joinpath(FITS, "general-$FIT-both.jld2"), "model")
    nf = length(full.factor_models)
    series = generator_series(full)
    @assert !any(isnothing, full.own_models)

    # Each growth rate belongs to the date of its closing price.
    dates = training_closes()
    if FIT == "fixed"
        ends = dates[2:end]
    else
        train, _, _ = rolling_window(p, dates, findall(c -> all(isfinite, c), eachcol(p.G)), parse(Int, FIT))
        ends = dates[train.+1]
    end
    years = [year.(ends[end-length(s)+1:end]) for s in series]
    return (; full, nf, series, years, positions=[collect(1:nf); nf .+ w.selected])
end

"""Estimate every variant on the full groups and return the 60 reversal models and shock series of the portfolio."""
function estimate_parts(s)
    parts = Dict{String,Any}()
    rows = NamedTuple[]
    for part in PARTS
        models = MyReversalModel[]
        for (group, range) in (("factors", 1:s.nf), ("residuals", s.nf+1:length(s.series)))
            fitted, pull = reversal_group(s.series[range], s.years[range], part)
            append!(models, fitted)
            a = [m.a for m in fitted]
            push!(rows, (; fit=FIT, part, group, κ=pull.κ, ρ=pull.ρ, error=pull.error, spy=group == "factors" ? a[1] : NaN,
                daily_median=median(a), daily_low=quantile(a, .1), daily_high=quantile(a, .9)))
        end

        # The full variant must reproduce the saved fit exactly.
        if part == "both"
            saved = [s.full.factor_reversals; s.full.own_reversals]
            for k in eachindex(models)
                @assert (models[k].κ, models[k].ρ) == (saved[k].κ, saved[k].ρ)
                @assert isapprox(models[k].a, saved[k].a; atol=1e-12)
            end
            models = MyReversalModel[m for m in saved]
        end
        held = models[s.positions]
        parts[part] = (; reversals=held, shocks=[JumpHMM.remove_reversal(held[k], s.series[s.positions[k]]) for k in 1:60])
    end
    CSV.write(joinpath(WORK, "reversal-parts-settings-$FIT.csv"), DataFrame(rows))
    return parts
end

"""Fit the generators of one variant to its shocks, tune them for each search and score 1,000 markets."""
function score_part!(rows, held, w, s, part, fitted)
    generators = Vector{MyJumpHiddenMarkovModel}(undef, 60)
    Threads.@threads for k in 1:60
        generators[k] = JumpHMM.build(MyJumpHiddenMarkovModel, (growth_rates=fitted.shocks[k],
            number_of_states=100, ν=5.0, ϵ=1e-4, λ=100.0, Δt=1/252))
    end
    choices = NamedTuple[]
    for base in SEARCHES_USED
        Threads.@threads :dynamic for k in 1:60
            stream = JumpHMM._replay_seed(base, s.positions[k])
            tuned = JumpHMM.tune_replay(generators[k], fitted.shocks[k]; seed=stream)
            generators[k].N_buffer, generators[k].p_replay = tuned.N_buffer, tuned.p_replay
        end

        # The full variant must recover the settings that the original search saved.
        if part == "both"
            @assert [(g.N_buffer, g.p_replay) for g in generators] == s.settings[(FIT, "both", base)]
        end
        for k in 1:60
            push!(choices, (; fit=FIT, part, base, position=k, n=generators[k].N_buffer, p=generators[k].p_replay))
        end
        for g in generators
            g.ϵ = 0.0
        end
        draws = [prepare_memory(generators[k], fitted.reversals[k]) for k in 1:60]
        for period in w.periods
            scores = score_markets(held, draws, period)
            push!(rows, (; fit=FIT, window=period[1], base, model="Replay", part, summarize_markets(scores.ordered, scores.observed)...))
        end
        for g in generators
            g.ϵ = 1e-4 # the tuning input of the original fits
        end
    end
    return choices
end

"""Score the replay model without a reversal term from the saved searches."""
function score_neither!(rows, w, settings)
    input = search_inputs(FITS, FIT, "replay", w.selected)
    for base in SEARCHES_USED
        apply_choice!(input.generators, settings[(FIT, "replay", base)])
        draws = [prepare_memory(g, nothing) for g in input.generators]
        for period in w.periods
            scores = score_markets(input.held, draws, period)
            push!(rows, (; fit=FIT, window=period[1], base, model="Replay", part="neither", summarize_markets(scores.ordered, scores.observed)...))
        end
    end
end

"""Draw one market from GARCH fits, with the variance recursion and random streams of the original study."""
function garch_holdings(f, fits, student, reversals, days, seed)
    paths = zeros(days, 60)
    for k in 1:60
        dropped = isnothing(reversals) ? 0 : JumpHMM._reversal_start_days(reversals[k])
        shocks = garch_path(fits[k], student, dropped + days, seed * 1_000_000_000 + k)
        paths[:, k] = isnothing(reversals) ? shocks : JumpHMM.add_reversal(reversals[k], shocks)[dropped+1:end]
    end
    nf = length(f.factor_models)
    G, _ = combine_market(f, paths[:, 1:nf], paths[:, nf+1:end])
    return G
end

"""Score Gaussian and Student-t GARCH with each variant of the reversal term."""
function score_garch!(rows, held, w, parts)
    table = CSV.read(joinpath(WORK, "reversal-parts-garch.csv"), DataFrame; types=Dict(:fit => String, :part => String))
    for part in ("neither", PARTS...), student in (false, true)
        d = sort(table[(table.fit .== FIT) .& (table.part .== part) .& (table.student .== student), :], :series)
        @assert d.series == 1:60
        fits = collect(eachrow(d))
        reversals = part == "neither" ? nothing : parts[part].reversals
        for (window, G, first_seed) in w.periods
            observed = basket_log_growth(G)
            magnitude = lag_correlations(abs.(observed))
            scores = Vector{NamedTuple}(undef, PORTFOLIO_MARKETS)
            Threads.@threads for r in 1:PORTFOLIO_MARKETS
                X = garch_holdings(held, fits, student, reversals, size(G, 1), first_seed + r)
                scores[r] = history_scores(basket_log_growth(X), magnitude)
            end
            push!(rows, (; fit=FIT, window, base=0, model=student ? "Student-t GARCH" : "Gaussian GARCH", part,
                summarize_markets(scores, history_scores(observed, magnitude))...))
        end
    end
end

"""Run one mode for one fit."""
function reversal_parts()
    BLAS.set_num_threads(1)
    p = panel(save_roster=false)
    w = study_window(p, FIT)
    s = merge(portfolio_series(p, w), (; settings=saved_settings()))
    held = keep_stocks(s.full, w.selected)
    parts = estimate_parts(s)
    rows = NamedTuple[]
    if ARGS[1] == "fit"

        # Save the series and shocks first, so that the GARCH fits can start.
        series = s.series[s.positions]
        jldsave(joinpath(WORK, "reversal-parts-$FIT.jld2"); names=collect(PARTS), series, shocks=[parts[x].shocks for x in PARTS])
        println("shocks saved"); flush(stdout)
        score_neither!(rows, w, s.settings)
        choices = NamedTuple[]
        for part in PARTS
            append!(choices, score_part!(rows, held, w, s, part, parts[part]))
            println(now(), " ", part); flush(stdout)
        end
        CSV.write(joinpath(WORK, "reversal-parts-choices-$FIT.csv"), DataFrame(choices))
        CSV.write(joinpath(WORK, "reversal-parts-replay-$FIT.csv"), DataFrame(rows))
    else
        score_garch!(rows, held, w, parts)
        CSV.write(joinpath(WORK, "reversal-parts-garch-scores-$FIT.csv"), DataFrame(rows))
    end
end

reversal_parts()
