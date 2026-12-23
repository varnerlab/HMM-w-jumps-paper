# Add a one-day buffer to the SPY comparison of buffer lengths at replay probability 0.8 (Table 4).
# The ten-day rows are simulated again and must equal the saved paths of buffer_length.jl.
# Run from code/general-factor: julia --project=. experiments/replay-review-2026-12-23/buffer_one_day.jl simulate FITS
include("../../replay_single.jl")
BLAS.set_num_threads(1)

const BUFFER_DRAWS = 1000 # paths for each buffer length
const BUFFER_SEED = 20261222 # the seed of the original study
const RESULTS = joinpath(@__DIR__, "results")

"""Score one history with the definitions of buffer_length.jl."""
function buffer_scores(g, ref)

    # A large move is a daily log change above two percent in absolute value.
    large = abs.(g .* (100 / 252)) .> 2
    eligible = repeats = 0

    # The final five days cannot start a complete follow-up window.
    for t in 1:length(g)-5

        # Each large move counts once, whatever the number of large moves that follow it.
        if large[t]
            eligible += 1
            repeats += any(view(large, t+1:t+5))
        end
    end

    # Count the complete 21-day blocks with annualized volatility below ten percent.
    starts = 1:21:length(g)-20
    calm = count(t -> 100 * std(view(g, t:t+20)) / sqrt(252) < 10, starts)
    return (; days=length(g), large=count(large), eligible, repeats, blocks=length(starts), calm,
        kurt=kurtosis(g), signed_error=mean(abs.(lag_correlations(g) .- ref.signed)),
        magnitude_error=mean(abs.(lag_curve(g) .- ref.curve)))
end

"""Simulate and score every path at one buffer length."""
function score_length(fit, n, g, ref)

    # Only the buffer length changes. The transition matrix, emissions and replay probability stay fixed.
    trial = deepcopy(fit)
    trial.N_buffer = n
    paths = JumpHMM.simulate(trial, length(g); number_of_paths=BUFFER_DRAWS, seed=BUFFER_SEED).growth_rates
    return [(; model="Replay", buffer=n, path=i, buffer_scores(x, ref)...) for (i, x) in enumerate(eachcol(paths))]
end

"""Compare the ten-day rows with the saved study and save the one-day rows."""
function one_day_buffer()
    g = first(load(joinpath(ARGS[2], "series-single.jld2"), "series"))
    fit = first(load(joinpath(ARGS[2], "single-fits.jld2"), "fits")).replay
    @assert length(g) == 2263 && fit.ϵ == 0 && fit.N_recall == 0 && fit.p_replay == 0.8
    ref = score_reference(g)

    # The saved study fixes every statistic of the ten-day paths.
    saved = CSV.read(joinpath(@__DIR__, "../../results/buffer-length-paths.csv"), DataFrame)
    saved = sort(saved[(saved.model .== "Replay") .& (saved.buffer .== 10), :], :path)
    again = DataFrame(score_length(fit, 10, g, ref))

    # Compare every numerical column, including the counts.
    for column in (:large, :eligible, :repeats, :calm, :kurt, :signed_error, :magnitude_error)
        @assert maximum(abs.(saved[!, column] .- again[!, column])) < 1e-10
    end
    CSV.write(joinpath(RESULTS, "buffer-length-one-day.csv"), DataFrame(score_length(fit, 1, g, ref)))
    println("The ten-day rows match the saved study.")
end

one_day_buffer()
