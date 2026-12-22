# Change only the daily generator inside the general factor model and score the 44-stock portfolio.
# Run "fit" for each window, then generator_study_garch.py, then "simulate" for each window.
include("replay_common.jl")

const WORK = ARGS[2]
const FIT_WINDOW = ARGS[3]

function fitted(data, name, keys)
    file = joinpath(WORK, "general-$(FIT_WINDOW)-$(name).jld2")
    if !isfile(file)
        jldsave(file; model=JumpHMM.build(MyGeneralFactorModel, merge(data, keys)))
    end
    return load(file, "model")
end

function fit_models(data)
    return (original=fitted(data, "original", (;)), original_reversal=fitted(data, "original-reversal", (; reversal=true)),
        replay=fitted(data, "replay", (; replay=true)), replay_reversal=fitted(data, "both", REPLAY_KEYS),
        imperfect=fitted(data, "imperfect", merge(REPLAY_KEYS, (hmm_options=(N_recall=IMPERFECT_RECALL,),))))
end

function export_series(models, selected)
    f = FIT_WINDOW == "fixed" ? models.replay_reversal : keep_stocks(models.replay_reversal, selected)
    series = generator_series(f)
    reversals = [f.factor_reversals; f.own_reversals]
    shocks = [JumpHMM.remove_reversal(reversals[k], series[k]) for k in eachindex(series)]
    jldsave(joinpath(WORK, "series-$(FIT_WINDOW).jld2"); series, shocks)
end

function garch_market(f, fits, student, reversal, days, seed)
    paths = zeros(days, length(fits))
    reversals = [f.factor_reversals; f.own_reversals]
    for k in eachindex(fits)
        path_seed = seed * 1_000_000_000 + k
        if reversal
            dropped = JumpHMM._reversal_start_days(reversals[k])
            shocks = garch_path(fits[k], student, dropped + days, path_seed)
            paths[:, k] = JumpHMM.add_reversal(reversals[k], shocks)[dropped+1:end]
        else
            paths[:, k] = garch_path(fits[k], student, days, path_seed)
        end
    end
    factors = length(f.factor_models)
    return combine_market(f, paths[:, 1:factors], paths[:, factors+1:end])
end

# One simulated market per generator, returned with the generator's name and whether it has the reversal term.
function draw_markets(models, jumps, garch, days, seed)
    draws = Any[]
    for (name, f, reversal) in [("Original", models.original, false), ("Original", models.original_reversal, true),
                                ("No jumps", models.no_jumps, false), ("No jumps", models.no_jumps_reversal, true),
                                ("Replay", models.replay, false), ("Replay", models.replay_reversal, true),
                                ("Replay and jumps", jumps, true), ("Imperfect recall", models.imperfect, true)]
        path = JumpHMM.sample_dependence(f, days; seed)
        push!(draws, (name, reversal, path.G, path.factors[:, 1]))
    end
    for (name, student) in [("GARCH", false), ("t-GARCH", true)], reversal in (false, true)
        G, factors = garch_market(models.replay_reversal, garch[(student, reversal)], student, reversal, days, seed)
        push!(draws, (name, reversal, G, factors[:, 1]))
    end
    return draws
end

function garch_fits(columns)
    table = CSV.read(joinpath(WORK, "generator-garch.csv"), DataFrame)
    table = table[string.(table.window) .== FIT_WINDOW, :]
    fits = Dict{Tuple{Bool,Bool},Any}()
    for student in (false, true), reversal in (false, true)
        rows = table[(table.student .== student) .& (table.reversal .== reversal), :]
        fits[(student, reversal)] = [only(eachrow(rows[rows.series .== k, :])) for k in columns]
    end
    return fits
end

# The tuned models start with jumps switched on at the default settings, so switch them off here.
function set_jumps(f, epsilon)
    return with_episodes(f, epsilon, 100.0)
end

# The original JumpHMM keeps its jump episodes. The replay models are scored without them, and the replay model with jumps is
# drawn separately. The original fits are also scored with the episodes switched off, to separate the jumps from the buffer.
function without_jumps(models)
    return merge(models, (no_jumps=set_jumps(models.original, 0.0), no_jumps_reversal=set_jumps(models.original_reversal, 0.0),
        replay=set_jumps(models.replay, 0.0), replay_reversal=set_jumps(models.replay_reversal, 0.0),
        imperfect=set_jumps(models.imperfect, 0.0)))
end

function portfolio_scores(p, models, w)
    factors = length(models.original.factor_models)
    columns = FIT_WINDOW == "fixed" ? [1:factors; factors .+ w.selected] : collect(1:factors+44)
    garch = garch_fits(columns)
    held = map(f -> keep_stocks(f, w.selected), models)
    held = without_jumps(held)
    jumps = set_jumps(held.replay_reversal, 1e-4)
    training = w.data.growth_rates[:, w.selected]
    cutoff = quantile(basket_holding_period_changes(training), .05)
    rows = NamedTuple[]
    for (period, G, first_seed) in w.periods
        ref = basket_reference(G, w.labels)
        score_basket(X) = (; basket_scores(X, ref, cutoff)..., holding_scores(basket_log_growth(X))...)
        push!(rows, (; fit=FIT_WINDOW, window=period, model="Observed", reversal=false, seed=0, score_basket(G)...))
        results = Vector{Any}(undef, PORTFOLIO_MARKETS)
        Threads.@threads for r in 1:PORTFOLIO_MARKETS
            seed = first_seed + r
            results[r] = [(; fit=FIT_WINDOW, window=period, model=name, reversal, seed, score_basket(X)...)
                          for (name, reversal, X, _) in draw_markets(held, jumps, garch, size(G, 1), seed)]
        end
        append!(rows, reduce(vcat, results))
    end
    CSV.write(joinpath(OUT, "generator-study-portfolio-$(FIT_WINDOW).csv"), DataFrame(rows))
end

# Score all 491 stocks with the statistics of the factor-specification tables.
function panel_scores(p, models)
    garch = garch_fits(1:length(models.original.factor_models)+length(p.tickers))
    on = without_jumps(models)
    jumps = set_jumps(models.replay_reversal, 1e-4)
    within = [CartesianIndex(i,j) for j in eachindex(p.labels) for i in 1:j-1 if p.labels[i] == p.labels[j]]
    across = [CartesianIndex(i,j) for j in eachindex(p.labels) for i in 1:j-1 if p.labels[i] != p.labels[j]]
    complete = findall(c -> all(isfinite, c), eachcol(p.G))
    holdings = sector_holdings(p.tickers, p.labels, complete)
    cutoff = quantile(basket_holding_period_changes(p.G[:, holdings]), 0.05)
    later, later_spy = panel_2026(p.tickers)
    rows = NamedTuple[]
    for (window, G, spy, first_seed) in [("Training", p.G, p.market, 5660), ("2025", p.H, p.future_market, 6660), ("2026", later, later_spy, 7660)]
        context = window_context(p, holdings, cutoff, G, spy, within, across)
        push!(rows, (; window, model="Observed", reversal=false, seed=0, score_market(G, spy, context)...))
        results = Vector{Any}(undef, REPLICATIONS)
        Threads.@threads for r in 1:REPLICATIONS
            results[r] = [(; window, model=name, reversal, seed=first_seed+r, score_market(X, m, context)...)
                          for (name, reversal, X, m) in draw_markets(on, jumps, garch, size(G, 1), first_seed + r)]
        end
        append!(rows, reduce(vcat, results))
    end
    CSV.write(joinpath(OUT, "generator-study-panel.csv"), DataFrame(rows))
end

if abspath(PROGRAM_FILE) == @__FILE__
    BLAS.set_num_threads(1)
    p = panel(save_roster=false)
    w = study_window(p, FIT_WINDOW)
    models = fit_models(w.data)
    if ARGS[1] == "fit"
        export_series(models, w.selected)
    elseif ARGS[1] == "simulate"
        portfolio_scores(p, models, w)
    else
        panel_scores(p, models)
    end
end
