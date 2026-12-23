# Run with "check WORK FITS" first, then "run WORK FITS". Only WORK receives checkpoints.
include("generator_study.jl")

const SEARCH_SEEDS = 5660:5759
const SEARCH_FITS = ("2021", "2022", "2023", "2024", "2025", "fixed")
const SEARCHES = ("replay", "both", "imperfect")
const VARIANTS = (("Replay", false), ("Replay", true), ("Replay and jumps", true), ("Imperfect recall", true))

"""Recover the original stream indices before restricting the fit to the 44 holdings."""
function search_inputs(folder, fit, search, selected)

    # The full fit counts the factors first and skips stocks without a residual.
    full = load(joinpath(folder, "general-$fit-$search.jld2"), "model")
    nf = length(full.factor_models)
    indices = collect(1:nf)

    # Count only fitted residuals through each selected stock.
    for i in selected

        # The prefix includes column i because generator indices start at one.
        @assert !isnothing(full.own_models[i])
        push!(indices, nf + i - count(isnothing, view(full.own_models, 1:i)))
    end

    # Use exactly the series supplied to the grid search during fitting.
    held = keep_stocks(full, selected)
    series = generator_series(held)
    reversals = [held.factor_reversals; held.own_reversals]
    generators = [held.factor_models; held.own_models]
    @assert nf == 16 && length(series) == length(indices) == 60

    # Apply the saved reversal to each series that has one.
    for j in eachindex(series)
        series[j] = JumpHMM._generator_series(series[j], reversals[j])
    end
    return (; held, indices, series, generators)
end

"""Repeat the package search on each coordinate and retain only its two fitted settings."""
function retune!(input, base)

    # The default grid, 40 paths and 126 lags are identical in build and tune_replay.
    Threads.@threads :dynamic for j in eachindex(input.indices)

        # Seed by the full index even though the simulation uses portfolio order.
        stream = JumpHMM._replay_seed(base, input.indices[j])
        g = input.generators[j]
        tuned = JumpHMM.tune_replay(g, input.series[j]; seed=stream, number_of_paths=40, acf_lags=126)

        # The first search must also recover the settings in the saved fit.
        if base == first(SEARCH_SEEDS)
            @assert (g.N_buffer, g.p_replay) == (tuned.N_buffer, tuned.p_replay)
        end

        # Update only the in-memory copy used by the portfolio.
        g.N_buffer = tuned.N_buffer
        g.p_replay = tuned.p_replay
    end
end

"""Prepare the fixed distributions and location shift once for all markets of a tuned fit."""
function prepare_draw(g, reversal)

    # The default grid contains no one-day buffer, which has a special initial law.
    @assert g.N_buffer > 1
    size = g.p_replay > 0 ? g.N_buffer : 1
    warmup = g.p_replay > 0 ? JumpHMM._warmup_count(size, g.p_replay) : 0
    dropped = isnothing(reversal) ? 0 : JumpHMM._reversal_start_days(reversal)
    shift = JumpHMM._replay_shift(g)

    # Keep the same categorical draws and tail order as JumpHMM.simulate.
    start = Categorical(g.stationary)
    rows = typeof(start)[]

    # Build one sampler for each row of the fitted transition matrix.
    for s in 1:g.number_of_states
        push!(rows, Categorical(g.transition[s, :]))
    end

    # Episodes select one of the two tails before sampling a state.
    bottom = collect(1:g.N_tail)
    top = collect(g.number_of_states-g.N_tail+1:g.number_of_states) # highest N_tail states
    return (; g, reversal, size, warmup, dropped, shift, start, rows, bottom, top, duration=Poisson(g.λ))
end

"""Draw one growth path in package order, reusing the prepared distributions across markets."""
function draw_series(d, days)

    # Initialize the stationary draw and an independent circular buffer.
    g = d.g
    buffer = ones(Int, d.size)
    oldest = 1
    s = rand(d.start)

    # With replay disabled the stationary state supplies day one directly.
    if g.p_replay > 0

        # Seed every buffer slot before the ordinary warm-up.
        for j in eachindex(buffer)
            buffer[j] = rand(d.start)
        end

        # Discard the warm-up states and draw the first ordinary day.
        for t in 1:d.warmup
            s = JumpHMM._ordinary_state(s, d.rows, buffer, g.p_replay, g.N_recall)
            oldest = JumpHMM._store_state!(buffer, oldest, s)
        end
        s = JumpHMM._ordinary_state(s, d.rows, buffer, g.p_replay, g.N_recall)
    end

    # The first day cannot start an episode.
    x = Vector{Float64}(undef, days + d.dropped)
    oldest = JumpHMM._store_state!(buffer, oldest, s)
    x[1] = JumpHMM.sample_emission(g, s) - d.shift
    remaining = 0

    # Start checking for jumps on day two.
    for t in 2:length(x)

        # A zero-duration episode leaves the day ordinary.
        if remaining == 0 && g.ϵ > 0 && rand() < g.ϵ
            remaining = rand(d.duration)
        end

        # Store the state of every day, including days in a forced episode.
        if remaining > 0
            s = rand() < g.p_neg ? rand(d.bottom) : rand(d.top)
            remaining -= 1
        else
            s = JumpHMM._ordinary_state(s, d.rows, buffer, g.p_replay, g.N_recall)
        end

        # Center each emission by the shift for this setting and jump rate.
        oldest = JumpHMM._store_state!(buffer, oldest, s)
        x[t] = JumpHMM.sample_emission(g, s) - d.shift
    end

    # Apply reversal before discarding its initial days.
    if isnothing(d.reversal)
        return x
    end
    return JumpHMM.add_reversal(d.reversal, x)[d.dropped+1:end]
end

"""Draw the coordinates followed by the residuals from a single seeded market stream."""
function draw_portfolio(f, draws, days, seed)

    # The market stream restarts independently of the search seed.
    Random.seed!(seed)
    paths = Matrix{Float64}(undef, days, length(draws))

    # Consume the stream in the portfolio order used by sample_dependence.
    for j in eachindex(draws)
        paths[:, j] = draw_series(draws[j], days)
    end

    # The first columns are shared coordinates, the rest are stock residuals.
    nf = length(f.factor_models)
    G, _ = combine_market(f, paths[:, 1:nf], paths[:, nf+1:end])
    return G
end

"""Score all periods of one portfolio variant with the original market seeds and statistics."""
function score_variant!(rows, f, w, fit, variant, cutoff)

    # Prepare each factor and each stock once, including the shift for this jump rate.
    model, reversal = variant
    generators = [f.factor_models; f.own_models]
    reversals = [f.factor_reversals; f.own_reversals]
    draws = NamedTuple[]

    # Pair each transition matrix with its own reversal.
    for j in eachindex(generators)
        push!(draws, prepare_draw(generators[j], reversals[j]))
    end

    # Rebuild the observed references for each test period.
    for (window, G, first_seed) in w.periods
        ref = basket_reference(G, w.labels)
        days = size(G, 1)
        results = Vector{NamedTuple}(undef, PORTFOLIO_MARKETS)

        # The first replication starts one seed above the period offset.
        Threads.@threads for r in 1:PORTFOLIO_MARKETS

            # Keep market order independent of the order in which workers finish.
            seed = first_seed + r
            X = draw_portfolio(f, draws, days, seed)
            results[r] = (; fit, window, model, reversal, seed, basket_scores(X, ref, cutoff)...,
                holding_scores(basket_log_growth(X))...)
        end
        append!(rows, results)
    end
end

"""Compare every saved score and market key at seed 5660 with the original CSV."""
function check_markets(frame, fit)

    # Match on period, generator, reversal and market seed.
    original = CSV.read(joinpath(OUT, "generator-study-portfolio-$fit.csv"), DataFrame;
        types=Dict(:window => String, :fit => String))
    keep = falses(nrow(original))

    # Exclude the observed and non-replay rows before matching keys.
    for (i, row) in enumerate(eachrow(original))
        keep[i] = (row.model, row.reversal) in VARIANTS
    end
    original = original[keep, :]
    keys = [:fit, :window, :model, :reversal, :seed]
    sort!(original, keys)
    sort!(frame, keys)
    @assert original[:, keys] == frame[:, keys] && allunique(frame, keys)

    # Check all statistics more strictly than the precision printed in either table.
    for field in setdiff(propertynames(original), keys)
        difference = maximum(abs.(original[!, field] .- frame[!, field]))
        @assert difference < 1e-10 (fit, field, difference)
    end
    println("Verified ", fit, " against ", nrow(original), " original markets")
    flush(stdout)
end

"""Save a complete checkpoint by renaming only after the CSV has been written."""
function save_checkpoint(path, rows)

    # A partial file is never counted as a finished fit.
    CSV.write(path * ".part", rows)
    mv(path * ".part", path; force=true)
end

"""Retune three variants and save their settings and four sets of market scores."""
function evaluate_seed(inputs, w, fit, base, cutoff)

    # Save indices in portfolio order alongside the indices that define the streams.
    settings = NamedTuple[]
    for (search, input) in zip(SEARCHES, inputs)
        retune!(input, base)

        # Position indexes the 60 draws, while k indexes the full fit.
        for (position, g) in enumerate(input.generators)
            push!(settings, (; base, fit, search, position, k=input.indices[position], n=g.N_buffer, p=g.p_replay))
        end
    end
    save_checkpoint(joinpath(WORK, "settings-$fit-$base.csv"), DataFrame(settings))

    # Both jump rates use the same search with reversal and perfect recall.
    models = (set_jumps(inputs[1].held, 0.0), set_jumps(inputs[2].held, 0.0),
        set_jumps(inputs[2].held, 1e-4), set_jumps(inputs[3].held, 0.0))
    rows = NamedTuple[]

    # Collect scores for the four distinct table rows.
    for (variant, f) in zip(VARIANTS, models)
        score_variant!(rows, f, w, fit, variant, cutoff)
    end

    # A mismatch stops the experiment before any later seed is attempted.
    frame = DataFrame(rows)
    if base == first(SEARCH_SEEDS)
        check_markets(frame, fit)
    end
    save_checkpoint(joinpath(WORK, "markets-$fit-$base.csv"), frame)
end

"""Check the first seed in all windows or resume the remaining seeds one window at a time."""
function run_searches(mode, folder)

    # Limit parallelism to the independent Julia draws.
    BLAS.set_num_threads(1)
    @assert Threads.nthreads() <= 20 && mode in ("check", "run")
    mkpath(WORK)
    first_base = first(SEARCH_SEEDS)

    # Require the six original comparisons to pass before any further searches.
    if mode == "run"

        # Revalidate the completed test before resuming or starting a full run.
        for fit in SEARCH_FITS
            path = joinpath(WORK, "markets-$fit-$first_base.csv")
            check_markets(CSV.read(path, DataFrame; types=Dict(:window => String, :fit => String)), fit)
        end
    end

    # Load the deterministic part of each fit only once.
    p = panel(save_roster=false)
    for fit in SEARCH_FITS
        w = study_window(p, fit)
        cutoff = quantile(basket_holding_period_changes(w.data.growth_rates[:, w.selected]), .05)
        inputs = NamedTuple[]

        # Retain separate fits for both recall rules and the case without reversal.
        for search in SEARCHES
            push!(inputs, search_inputs(folder, fit, search, w.selected))
        end

        # A market checkpoint is written last, after all settings and scores are complete.
        for base in SEARCH_SEEDS

            # Run the test alone or skip the verified test and any completed seeds.
            if mode == "check" && base != first_base
                break
            end

            # Both files must be present before the run can skip this seed.
            if mode == "run" && isfile(joinpath(WORK, "markets-$fit-$base.csv")) &&
                    isfile(joinpath(WORK, "settings-$fit-$base.csv"))
                continue
            end

            # Log each completed checkpoint immediately.
            elapsed = @elapsed evaluate_seed(inputs, w, fit, base, cutoff)
            println(now(), " completed ", fit, " ", base, " in ", round(elapsed; digits=2), " s")
            flush(stdout)
        end
    end
end

# The second argument is the checkpoint directory used by the shared study code.
if abspath(PROGRAM_FILE) == @__FILE__
    run_searches(ARGS[1], ARGS[3])
end
