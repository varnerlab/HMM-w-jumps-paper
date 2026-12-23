# Simulate the SPY paths for the comparison with block resampling and for the buffer lengths with the reversal term.
# Run from code/general-factor: julia --project=. -t 6 experiments/peer-review-2026-12-23/paths.jl simulate FITS PATHS
# FITS holds the saved single-asset fits. The script writes one binary file of daily growth rates per model and period to PATHS.
include("../../replay_single.jl")
BLAS.set_num_threads(1)

const PATHS = ARGS[3]
const DRAWS = 1000 # paths for each model and period
const PERIODS = [("Training", 2263, 700_000), ("2025", 249, 710_000), ("2026", 225, 720_000)] # days and the seed before the first path
const LENGTH_SEED = 800_000 # the seed before the first path for every buffer length
const LENGTHS = (1, 5, 10, 21, 42, 63, 126)

"""Simulate one path per seed and save the growth rates, one path after the other."""
function save_paths(name, draw, days, seeds)
    paths = Matrix{Float64}(undef, days, length(seeds))
    Threads.@threads for r in eachindex(seeds)
        paths[:, r] = draw(days, seeds[r])
    end
    write(joinpath(PATHS, "$(name).bin"), paths)
end

"""Return a function that draws a path of each model, given the number of days and the seed."""
function spy_models(f, garch)
    plain = garch[(garch.series .== 1) .& .!garch.reversal, :]
    gaussian = only(eachrow(plain[.!plain.student, :]))
    student = only(eachrow(plain[plain.student, :]))
    return [("HMM-NJ", (days, seed) -> hmm_path(f.ordinary, nothing, days, seed)),
        ("Buffer", (days, seed) -> hmm_path(f.replay, nothing, days, seed)),
        ("Replay", (days, seed) -> hmm_path(f.replay_reversal, f.reversal, days, seed)),
        ("GARCH", (days, seed) -> garch_single(gaussian, nothing, days, seed)),
        ("t-GARCH", (days, seed) -> garch_single(student, nothing, days, seed))]
end

function simulate_spy()
    f = first(load(joinpath(WORK, "single-fits.jld2"), "fits"))
    models = spy_models(f, CSV.read(joinpath(WORK, "single-garch.csv"), DataFrame))
    replay = f.replay_reversal
    @assert replay.N_buffer == 10 && replay.p_replay == 0.8 && replay.ϵ == 0 && replay.N_recall == 0

    # Each period has its own seeds, and every model uses the same seeds within a period.
    for (period, (window, days, base)) in enumerate(PERIODS), (name, draw) in models
        save_paths("$(name)-$(window)", draw, days, base .+ (1:DRAWS))

        # Repeat the 100 paths of the main study, so that scores.py can compare its scores with the saved ones.
        first_seed = FIRST_SEED + (period - 1) * SINGLE_ASSET_PATHS
        save_paths("control-$(name)-$(window)", draw, days, first_seed:first_seed+SINGLE_ASSET_PATHS-1)
    end

    # Only the buffer length changes. The shocks have the same long-run distribution for every length.
    shares = JumpHMM.replay_distribution(replay)
    for n in LENGTHS
        trial = deepcopy(replay)
        trial.N_buffer = n
        @assert maximum(abs.(JumpHMM.replay_distribution(trial) .- shares)) < 1e-12
        save_paths("length-$(n)", (days, seed) -> hmm_path(trial, f.reversal, days, seed), 2263, LENGTH_SEED .+ (1:DRAWS))
    end
end

simulate_spy()
