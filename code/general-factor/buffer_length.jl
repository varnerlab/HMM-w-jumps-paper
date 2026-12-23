# Load the same SPY fits and scoring functions used in the single-asset study.
include("replay_single.jl")
BLAS.set_num_threads(1)
const BUFFER_DRAWS = 1000
const BUFFER_SEED = 20261222

# Score the daily distribution, ordering of moves and complete 21-day blocks of one history.
function buffer_scores(g, ref)

    # A large move is a daily log change above two percent in absolute value.
    large = abs.(g .* (100 / 252)) .> 2 # annualized log growth to daily percent
    eligible = repeats = 0

    # Exclude the final five days as starting dates, since the follow-up would be incomplete.
    for t in 1:length(g)-5

        # Each trigger counts once even if several later moves exceed the threshold.
        if large[t]
            eligible += 1
            repeats += any(view(large, t+1:t+5)) # the next five trading days
        end
    end

    # Count complete nonoverlapping blocks and report both lag errors and sample excess kurtosis.
    starts = 1:21:length(g)-20
    calm = count(t -> 100 * std(view(g,t:t+20)) / sqrt(252) < 10, starts) # annualized percent volatility
    return (; days=length(g), large=count(large), eligible, repeats, blocks=length(starts), calm,
            kurt=kurtosis(g), signed_error=mean(abs.(lag_correlations(g) .- ref.signed)),
            magnitude_error=mean(abs.(lag_curve(g) .- ref.curve)))
end

# Save each score with its path index. An optional directory holds raw draws for independent checks.
function record_paths!(rows, name, n, paths, ref)

    # Keep each column intact so that a recurrence window cannot straddle simulated histories.
    for (i, g) in enumerate(eachcol(paths))
        push!(rows, (; model=name, buffer=n, path=i, buffer_scores(g, ref)...))
    end

    # Store annualized growth rates by path in column-major order when checking the calculation.
    if length(ARGS) == 3
        write(joinpath(ARGS[3], "buffer-$(name)-$(n).bin"), paths)
    end
end

# Hold the transition matrix, emissions and replay probability fixed across the tuning grid.
function run_buffer_study()

    # The first series is SPY. The replay-only fit uses the original growth rates before reversal.
    g = first(load(joinpath(WORK, "series-single.jld2"), "series"))
    fit = first(load(joinpath(WORK, "single-fits.jld2"), "fits")).replay
    p = fit.p_replay
    @assert length(g) == 2263 && fit.ϵ == 0 && fit.N_recall == 0 && p == 0.8
    ref = score_reference(g)
    rows = NamedTuple[]
    record_paths!(rows, "Observed", 0, reshape(g,:,1), ref)

    # Check the stationary balance using the exact mirror of each state.
    weights = JumpHMM.replay_distribution(fit)
    expected = (1-p) * fit.transition' * weights + p * (weights + reverse(weights)) / 2
    @assert isapprox(weights, expected; atol=1e-9, rtol=0)
    @assert isapprox(sum(weights), 1; atol=1e-12)

    # Reset the simulation seed for each buffer length. Keep all paths in the sample.
    for n in (5, 10, 21, 42, 63, 126)

        # Verify that the new memory length leaves the stationary probabilities unchanged.
        trial = deepcopy(fit)
        trial.N_buffer = n
        @assert maximum(abs.(JumpHMM.replay_distribution(trial) .- weights)) < 1e-12
        paths = JumpHMM.simulate(trial, length(g); number_of_paths=BUFFER_DRAWS, seed=BUFFER_SEED)
        record_paths!(rows, "Replay", n, paths.growth_rates, ref)
    end

    # Use the same historical window and disable reversal for both fitted GARCH benchmarks.
    fits = CSV.read(joinpath(WORK, "single-garch.csv"), DataFrame)
    spy = fits[(fits.series .== 1) .& .!fits.reversal, :]
    @assert sort(spy.student) == [false, true]
    for row in eachrow(spy)

        # Give each GARCH history its own seed and preserve the study's variance warm-up.
        name = row.student ? "t-GARCH" : "GARCH"
        paths = [garch_single(row, nothing, length(g), BUFFER_SEED+i) for i in 1:BUFFER_DRAWS]
        record_paths!(rows, name, 0, reduce(hcat, paths), ref)
    end

    # Retain counts so the recurrence probability can be pooled over eligible dates.
    CSV.write(joinpath(OUT, "buffer-length-paths.csv"), DataFrame(rows))
end

# Run after replay_single.jl fit and generator_study_garch.py single.
run_buffer_study()
