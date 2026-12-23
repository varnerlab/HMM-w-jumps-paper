# Run replay_single_seeds.jl check WORK FITS or replay_single_seeds.jl run WORK FITS.
include("replay_single.jl")
include("replay_checkpoints.jl")

const SINGLE_SEARCHES = ("Replay", "Replay and reversal", "Imperfect recall and reversal")
const SINGLE_ROWS = (SINGLE_SEARCHES..., "Replay, reversal and jumps")

"""Recover the three training inputs per asset from the fixed single-asset fits."""
function single_inputs(data, fits)

    # The ordinary search uses growth rates and both reversal searches use shocks.
    inputs = NamedTuple[]
    for (i, (ticker, training, _, _)) in enumerate(data)
        f = fits[i]
        @assert ticker == TICKERS[i]
        @assert JumpHMM.remove_reversal(f.reversal, training) == f.shocks
        saved = (f.replay, f.replay_reversal, f.imperfect)

        # Tuning replaces both buffer settings on each candidate.
        for (j, model) in enumerate(SINGLE_SEARCHES)
            series = j == 1 ? training : f.shocks
            push!(inputs, (; ticker, model, series, generator=saved[j]))
        end
    end
    return inputs
end

"""Search all twelve grids with the base itself as the random seed."""
function tune_single(inputs, base)

    # Each search has the same grid and lag count as fit_single.
    tuned = Vector{MyJumpHiddenMarkovModel}(undef, length(inputs))
    Threads.@threads for i in eachindex(inputs)
        input = inputs[i]
        tuned[i] = JumpHMM.tune_replay(input.generator, input.series; seed=base)
    end

    # Index the results by asset and generator, including the no-reversal search.
    models = Dict{Tuple{String,String},MyJumpHiddenMarkovModel}()
    settings = NamedTuple[]
    for (i, input) in enumerate(inputs)
        key = (input.ticker, input.model)
        g = tuned[i]
        base == first(REPLAY_BASES) && check_setting(g, input.generator, key)
        models[key] = g
        push!(settings, (; base, input.ticker, input.model, n=g.N_buffer, p=g.p_replay, recall=g.N_recall))
    end

    # Enable episodes on a copy so both rows use exactly the same search.
    for ticker in TICKERS
        g = deepcopy(models[(ticker, "Replay and reversal")])
        g.ϵ = 1e-4
        models[(ticker, "Replay, reversal and jumps")] = g
    end
    return models, DataFrame(settings)
end

"""Pair all four generators by path number in each of the three evaluation periods."""
function single_scores(data, fits, models)

    # Each period uses a separate block of 100 simulation seeds.
    rows = NamedTuple[]
    for (i, (ticker, periods...)) in enumerate(data)

        # Pair the simulation seeds across models within each asset and period.
        for (period, window) in enumerate(REPLAY_WINDOWS)
            g = periods[period]
            ref = score_reference(g)
            first_seed = FIRST_SEED + (period - 1) * SINGLE_ASSET_PATHS # first path in this period
            paths = Matrix{NamedTuple}(undef, length(SINGLE_ROWS), SINGLE_ASSET_PATHS)

            # Draw and score with the original single-asset functions.
            Threads.@threads for r in 1:SINGLE_ASSET_PATHS
                seed = first_seed + r - 1 # replication one uses first_seed

                # The buffer-only row draws growth directly.
                for (j, model) in enumerate(SINGLE_ROWS)
                    reversal = model == "Replay" ? nothing : fits[i].reversal
                    x = hmm_path(models[(ticker, model)], reversal, length(g), seed)
                    paths[j, r] = (; ticker, window, model, seed, score_single(x, ref)...)
                end
            end
            append!(rows, vec(paths))
        end
    end
    return DataFrame(rows)
end

"""Verify the persisted search settings and every path against the original study."""
function verify_single(directory, inputs)

    # Match the three searches for each ticker to the saved models.
    settings = CSV.read(joinpath(directory, "settings.csv"), DataFrame)
    @assert nrow(settings) == length(inputs) == 12 && all(settings.base .== first(REPLAY_BASES))
    for input in inputs
        match = (settings.ticker .== input.ticker) .& (settings.model .== input.model)
        row = only(eachrow(settings[match, :]))
        saved = input.generator
        @assert (row.n, row.p, row.recall) == (saved.N_buffer, saved.p_replay, saved.N_recall)
    end
    println("Verified ", nrow(settings), " saved single-asset settings")

    # The four generators share one hundred path seeds per asset and period.
    original = reference_table("replay-single-paths.csv")
    scores = CSV.read(joinpath(directory, "paths.csv"), DataFrame)
    keep = in.(original.model, Ref(SINGLE_ROWS))
    check_scores("Single assets", scores, original[keep, :], [:ticker, :window, :model, :seed])
end

"""Write all settings and path scores once per completed search seed."""
function run_single(mode, work, folder)

    # Load the fixed series and fitted emissions once for the whole run.
    bases = search_range(mode, work, folder)
    data = single_series(panel(save_roster=false))
    fits = load(joinpath(folder, "single-fits.jld2"), "fits")
    inputs = single_inputs(data, fits)

    # Run only the seeds whose results are still missing.
    for base in bases
        destination = joinpath(work, "single-$base")

        # Ignore interrupted writes until both files have been renamed together.
        if isdir(destination)
            base == first(REPLAY_BASES) && verify_single(destination, inputs)
            println("Skipping completed single-", base)
            continue
        end
        stage = mkpath(destination * ".part")
        started = time()
        models, settings = tune_single(inputs, base)
        scores = single_scores(data, fits, models)
        CSV.write(joinpath(stage, "settings.csv"), settings)
        CSV.write(joinpath(stage, "paths.csv"), scores)

        # Check the actual files before the first directory rename.
        base == first(REPLAY_BASES) && verify_single(stage, inputs)
        publish_seed(stage, destination, started)
    end
end

# Keep the saved fits and first-seed figure files unchanged.
if abspath(PROGRAM_FILE) == @__FILE__
    run_single(ARGS...)
end
