# Checks of the SPY replay model: blocks of nearly equal moves, emission scale, number of states, sparse rows and recall width.
# Run from code/general-factor: julia --project=. -t 8 experiments/replay-review-2026-12-23/spy_checks.jl run WORK FITS
include("common.jl")
include("../../replay_single.jl") # series, fits and GARCH paths of the original SPY study
using JumpHMM: MyJumpHiddenMarkovModel

const PATHS = 100
const SEED = 88001 # the first path seed of the original SPY study
const CUTS = 0.30:0.05:0.60 # standard deviation of the 21 absolute changes over their mean

"""Draw the original study's number of SPY paths from one generator."""
function spy_paths(g, reversal, days; slots=g.N_buffer)
    d = prepare_memory(g, reversal; slots)
    paths = Vector{Vector{Float64}}(undef, PATHS)
    Threads.@threads for r in 1:PATHS
        Random.seed!(SEED + r - 1)
        paths[r] = draw_memory(d, days)
    end
    return paths
end

"""Share of 21-day blocks whose absolute changes vary little, for one first day and one cutoff."""
function equal_share(x, first_day, cut)
    shares = [std(abs.(view(x, t:t+20))) / mean(abs.(view(x, t:t+20))) < cut for t in first_day:21:length(x)-20]
    return 100 * mean(shares)
end

"""Vary the cutoff and the first day of the blocks for the observed and simulated histories."""
function block_checks(g, sets)
    rows = NamedTuple[]
    for first_day in 1:21, cut in CUTS
        push!(rows, (; model="Observed", first_day, cut, low=equal_share(g, first_day, cut), median=equal_share(g, first_day, cut),
            high=equal_share(g, first_day, cut), paths_with_any=equal_share(g, first_day, cut) > 0 ? 100.0 : 0.0))
        for (model, paths) in sets
            x = [equal_share(path, first_day, cut) for path in paths]
            push!(rows, (; model, first_day, cut, low=quantile(x, .05), median=median(x), high=quantile(x, .95), paths_with_any=100 * mean(x .> 0)))
        end
    end
    CSV.write(joinpath(NEW, "spy-equal-blocks.csv"), DataFrame(rows))

    # Cross-classify the original blocks by the 10% volatility cutoff and the 0.45 cutoff.
    rows = NamedTuple[]
    for (model, paths) in [("Observed", [g]); sets]
        counts = zeros(2, 2)
        for x in paths, t in 1:21:length(x)-20
            block = view(x, t:t+20)
            calm = 100 * std(block) / sqrt(252) < 10
            equal = std(abs.(block)) / mean(abs.(block)) < .45
            counts[1+calm, 1+equal] += 1
        end
        push!(rows, (; model, blocks=sum(counts), calm_equal=counts[2,2], calm_other=counts[2,1], other_equal=counts[1,2], other_other=counts[1,1]))
    end
    CSV.write(joinpath(NEW, "spy-equal-by-volatility.csv"), DataFrame(rows))
end

"""Score one refitted generator on the training and later SPY histories."""
function score_variant(rows, name, model, reversal, periods; slots=model.N_buffer)
    for (window, g) in periods
        ref = score_reference(g)
        observed = history_scores(g ./ 252, lag_correlations(abs.(g)))
        paths = spy_paths(model, reversal, length(g); slots)
        s = [score_single_path(x, ref, observed) for x in paths]
        column(f) = median(getproperty.(s, f))
        push!(rows, (; variant=name, window, n=slots, p=model.p_replay, kurt=column(:kurt), kurt_mean=mean(getproperty.(s, :kurt)), volatility=column(:volatility), ks=column(:ks), w1=column(:w1),
            magnitude=column(:acf), signed=column(:signed_acf), equal=mean(getproperty.(s, :equal)) * 100, calm=mean(getproperty.(s, :calm)) * 100,
            q05=column(:q05), observed_kurt=kurtosis(g), observed_q05=observed.q05))
    end
end

"""Scores of one path in the units of the SPY table."""
function score_single_path(x, ref, observed)
    s = score(x, ref)
    h = history_scores(x ./ 252, zeros(25))
    return (; s.kurt, s.ks, s.w1, s.acf, s.signed_acf, h.volatility, h.equal, h.calm, h.q05)
end

"""Refit the replay model under one change to the hidden Markov model, and choose the replay settings again."""
function refit(shocks; states=100, scale=1.0, recall=0, prior=0.0, tune=true, fixed=(10, 0.8))
    model = JumpHMM.build(MyJumpHiddenMarkovModel, (growth_rates=shocks, number_of_states=states, ν=5.0, ϵ=0.0, λ=100.0))
    model.emission_σ = scale .* model.emission_σ
    model.N_recall = recall

    # Add equal pseudocounts to every transition before normalizing the rows.
    if prior > 0
        s = JumpHMM.assign_states(model.boundaries, shocks)
        counts = fill(prior / states, states, states)
        for t in 2:length(s)
            counts[s[t-1], s[t]] += 1
        end
        model.transition = counts ./ sum(counts; dims=2)
        model.stationary = JumpHMM.stationary_distribution(model.transition)
    end
    if tune
        return JumpHMM.tune_replay(model, shocks; seed=5660)
    end
    model.N_buffer, model.p_replay = fixed
    return model
end

"""Count the transitions that support each row, weighting rows by the long-run share of their state."""
function row_support(name, model, series)
    s = JumpHMM.assign_states(model.boundaries, series)
    N = model.number_of_states
    counts = zeros(Int, N, N)
    for t in 2:length(s)
        counts[s[t-1], s[t]] += 1
    end
    departures = vec(sum(counts; dims=2))
    weights = JumpHMM.replay_distribution(model)
    return (; name, states=N, transitions=length(s) - 1, fewest=minimum(departures), median=median(departures), most=maximum(departures),
        empty_rows=count(==(0), departures), empty_weight=100 * sum(weights[departures .== 0]), occupied=count(>(0), counts),
        single_counts=count(==(1), counts), emission_fallbacks=count(model.emission_fallback))
end

"""Run all checks."""
function spy_checks()
    BLAS.set_num_threads(1)
    data = first(single_series(panel(save_roster=false)))
    periods = collect(zip(("Training", "2025", "2026"), data[2:end]))
    g = data[2]
    f = first(load(joinpath(FITS, "single-fits.jld2"), "fits"))
    days = length(g)
    sets = [("HMM-NJ", spy_paths(f.ordinary, nothing, days)), ("Buffer only", spy_paths(f.replay, nothing, days)),
        ("Replay model", spy_paths(f.replay_reversal, f.reversal, days)), ("Replay model, imperfect recall", spy_paths(f.imperfect, f.reversal, days))]

    # Add both GARCH benchmarks of the original study to the block comparison.
    garch = CSV.read(joinpath(FITS, "single-garch.csv"), DataFrame)
    for row in eachrow(garch[(garch.series .== 1) .& .!garch.reversal, :])
        push!(sets, (row.student ? "Student-t GARCH" : "Gaussian GARCH", [garch_single(row, nothing, days, SEED + r - 1) for r in 1:PATHS]))
    end
    block_checks(g, sets)

    # Change one part of the hidden Markov model at a time. The reversal and its shocks stay the same.
    rows = NamedTuple[]
    x = f.shocks
    score_variant(rows, "Replay model", f.replay_reversal, f.reversal, periods)
    score_variant(rows, "One slot, same probability", f.replay_reversal, f.reversal, periods; slots=1)
    score_variant(rows, "Matched emission variance, same settings", refit(x; scale=sqrt(3/5), tune=false), f.reversal, periods)
    score_variant(rows, "Matched emission variance", refit(x; scale=sqrt(3/5)), f.reversal, periods)
    for states in (20, 50)
        score_variant(rows, "$states states", refit(x; states), f.reversal, periods)
    end
    for prior in (1.0, 5.0, 20.0)
        score_variant(rows, "Transition pseudocount $prior per row", refit(x; prior), f.reversal, periods)
    end
    for recall in (3, 5, 8, 12)
        score_variant(rows, "Recall width $recall, same settings", refit(x; recall, tune=false), f.reversal, periods)
        score_variant(rows, "Recall width $recall", refit(x; recall), f.reversal, periods)
    end
    CSV.write(joinpath(NEW, "spy-sensitivity.csv"), DataFrame(rows))

    # Describe the support of the transition rows for SPY and for every generator of the 2016-2024 factor model.
    support = [row_support("SPY growth rates", f.replay, g), row_support("SPY shocks", f.replay_reversal, x),
        row_support("SPY shocks, 20 states", refit(x; states=20), x), row_support("SPY shocks, 50 states", refit(x; states=50), x)]
    full = load(joinpath(FITS, "general-fixed-both.jld2"), "model")
    series = generator_series(full)
    reversals = [full.factor_reversals; full.own_reversals]
    generators = [full.factor_models; full.own_models]
    for k in eachindex(series)
        push!(support, row_support(k <= 16 ? "factor $k" : "residual $(k-16)", generators[k], JumpHMM.remove_reversal(reversals[k], series[k])))
    end
    CSV.write(joinpath(NEW, "row-support.csv"), DataFrame(support))
end


spy_checks()
