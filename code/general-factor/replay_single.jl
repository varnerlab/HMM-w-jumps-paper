# Compare generators fitted directly to SPY, NVDA, JNJ and JPM.
# Run "fit", then generator_study_garch.py with "single", then "simulate". Every simulated path is scored.
include("replay_common.jl")

const WORK = ARGS[2]
const TICKERS = ["SPY", "NVDA", "JNJ", "JPM"]
const FIRST_SEED = 88001
const CURVE_LAGS = 100
const DENSITY_EDGES = -30:1:30

# Include the exact calm-month cutoff so Figure 3 counts the same blocks as the text.
const MONTH_LEVELS = sort!(push!(exp.(range(log(3), log(100); length=60)), 10.0))

function single_series(p)
    later, later_spy = panel_2026(p.tickers)
    data = [("SPY", p.market, p.future_market, later_spy)]
    for ticker in TICKERS[2:end]
        i = findfirst(==(ticker), p.tickers)
        push!(data, (ticker, p.G[:, i], p.H[:, i], later[:, i]))
    end
    return data
end

function fit_single(g)
    settings = (number_of_states=100, ν=5.0, ϵ=0.0, λ=100.0)
    ordinary = JumpHMM.build(MyJumpHiddenMarkovModel, (; growth_rates=g, settings...))
    reversal = JumpHMM.estimate_reversal([g])[1]
    shocks = JumpHMM.remove_reversal(reversal, g)
    replay = JumpHMM.tune_replay(ordinary, g; seed=5660)
    shock_model = JumpHMM.build(MyJumpHiddenMarkovModel, (; growth_rates=shocks, settings...))
    replay_reversal = JumpHMM.tune_replay(shock_model, shocks; seed=5660)
    imperfect = deepcopy(shock_model)
    imperfect.N_recall = IMPERFECT_RECALL
    imperfect = JumpHMM.tune_replay(imperfect, shocks; seed=5660)
    return (; ordinary, replay, replay_reversal, imperfect, reversal, shocks)
end

function hmm_path(model, reversal, days, seed)
    Random.seed!(seed)
    return JumpHMM._generator_path(model, reversal, days).growth_rates
end

function garch_single(row, reversal, days, seed)
    if isnothing(reversal)
        return row.mu .+ garch_path(row, row.student, days, seed)
    end
    dropped = JumpHMM._reversal_start_days(reversal)
    shocks = row.mu .+ garch_path(row, row.student, dropped + days, seed)
    return JumpHMM.add_reversal(reversal, shocks)[dropped+1:end]
end

function draw_single(f, garch, days, seed)
    with_jumps = deepcopy(f.replay_reversal)
    with_jumps.ϵ = 1e-4
    draws = Any[("Ordinary", hmm_path(f.ordinary, nothing, days, seed)), ("Replay", hmm_path(f.replay, nothing, days, seed)),
        ("Replay and reversal", hmm_path(f.replay_reversal, f.reversal, days, seed)),
        ("Imperfect recall and reversal", hmm_path(f.imperfect, f.reversal, days, seed)),
        ("Replay, reversal and jumps", hmm_path(with_jumps, f.reversal, days, seed))]
    for row in eachrow(garch)
        name = row.student ? "t-GARCH" : "GARCH"
        if row.reversal
            push!(draws, (name * " and reversal", garch_single(row, f.reversal, days, seed)))
        else
            push!(draws, (name, garch_single(row, nothing, days, seed)))
        end
    end
    return draws
end

function score_single(g, ref)
    signed = lag_correlations(g)
    return (; score(g, ref)..., signed1=signed[1], magnitude1=lag_curve(g)[1], magnitude5=lag_curve(g)[5],
        magnitude25=lag_curve(g)[25], holding_scores(g ./ 252)...)
end

# The autocorrelation plots use the full-path mean and variance, as in the earlier SPY figures.
curve(g) = StatsBase.autocor(g, 1:CURVE_LAGS)
bin_density(g) = [count(x -> DENSITY_EDGES[j] <= x < DENSITY_EDGES[j+1], g) / length(g) for j in 1:length(DENSITY_EDGES)-1]

# Share of 21-day blocks with annualized volatility below each level.
function month_shares(g)

    # Use consecutive complete blocks, starting at the first daily growth rate.
    volatility = [100 * std(view(g, t:t+20)) / sqrt(252) for t in 1:21:length(g)-20] # annual rate to annualized percent volatility
    return [mean(volatility .< level) for level in MONTH_LEVELS]
end

function add_bands!(table, model, x, observed, simulated)
    for i in eachindex(x)
        values = [y[i] for y in simulated]
        push!(table, (; model, x=x[i], observed=observed[i], center=mean(values), low=quantile(values, .05), high=quantile(values, .95)))
    end
end

function summarize_figure!(signed, curves, density, months, model, g, paths)
    add_bands!(signed, model, 1:CURVE_LAGS, curve(g), [curve(x) for x in paths])
    add_bands!(curves, model, 1:CURVE_LAGS, curve(abs.(g)), [curve(abs.(x)) for x in paths])
    add_bands!(density, model, collect(DENSITY_EDGES)[1:end-1], bin_density(g), [bin_density(x) for x in paths])
    add_bands!(months, model, MONTH_LEVELS, month_shares(g), [month_shares(x) for x in paths])
end

function simulate_single(data, fits, garch)
    rows, signed, curves, density, months, examples, settings = (NamedTuple[] for _ in 1:7)
    for (k, (ticker, periods...)) in enumerate(data)
        f = fits[k]
        for (name, m) in [("Replay", f.replay), ("Replay and reversal", f.replay_reversal), ("Imperfect recall and reversal", f.imperfect)]
            push!(settings, (; ticker, model=name, m.N_buffer, m.p_replay, m.N_recall, a=f.reversal.a, kappa=f.reversal.κ, rho=f.reversal.ρ))
        end
        rates = garch[garch.series .== k, :]

        # Give each evaluation period its own seeds while pairing models within a period.
        for (period, (window, g)) in enumerate(zip(("Training", "2025", "2026"), periods))
            first_seed = FIRST_SEED + (period - 1) * SINGLE_ASSET_PATHS # one block per period
            ref = score_reference(g)
            push!(rows, (; ticker, window, model="Observed", seed=0, score_single(g, ref)...))
            draws = Vector{Any}(undef, SINGLE_ASSET_PATHS)

            # Use the same path number for every generator in the comparison.
            Threads.@threads for r in 1:SINGLE_ASSET_PATHS
                draws[r] = draw_single(f, rates, length(g), first_seed + r - 1) # path 1 uses first_seed
            end

            # Record the actual seed of each simulated path alongside its scores.
            for r in 1:SINGLE_ASSET_PATHS, (model, x) in draws[r]
                push!(rows, (; ticker, window, model, seed=first_seed+r-1, score_single(x, ref)...))
            end
            if ticker == "SPY" && window == "Training"
                for j in eachindex(draws[1])
                    summarize_figure!(signed, curves, density, months, draws[1][j][1], g, [draws[r][j][2] for r in 1:SINGLE_ASSET_PATHS])
                end
                for (model, x) in [("Observed", g); draws[1]], (day, rate) in enumerate(x)
                    # The first simulated path is the example, whatever it looks like.
                    push!(examples, (; model, day, growth_rate=rate))
                end
            end
        end
    end
    for (name, table) in [("paths", rows), ("signed-acf", signed), ("acf", curves), ("density", density), ("months", months), ("example", examples), ("settings", settings)]
        CSV.write(joinpath(OUT, "replay-single-$(name).csv"), DataFrame(table))
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    BLAS.set_num_threads(1)
    data = single_series(panel(save_roster=false))
    file = joinpath(WORK, "single-fits.jld2")
    if ARGS[1] == "fit"
        fits = [fit_single(d[2]) for d in data]
        jldsave(file; fits)
        jldsave(joinpath(WORK, "series-single.jld2"); series=[d[2] for d in data], shocks=[f.shocks for f in fits])
    else
        simulate_single(data, load(file, "fits"), CSV.read(joinpath(WORK, "single-garch.csv"), DataFrame))
    end
end
