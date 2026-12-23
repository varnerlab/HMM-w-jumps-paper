# Run replay_panel_seeds.jl check WORK FITS or replay_panel_seeds.jl run WORK FITS.
include("replay_specs.jl")
include("correlation_blocks.jl")
include("replay_checkpoints.jl")

const PANEL_SPECS = ("Market", "Sector raw", "Sectors", "Economic", "Unmixed", "General")
const PANEL_ROWS = ("Replay", "Replay and jumps", "Imperfect recall")
const HEATMAPS = ("Unmixed", "General")

"""Compare all fields, including transition probabilities, emissions and recall width."""
function same_parameters(a, b)

    # The fitted models are mutable, so identity of the objects is insufficient.
    for field in fieldnames(typeof(a))
        isequal(getfield(a, field), getfield(b, field)) || return false
    end
    return true
end

"""Index a search by its full-fit position and its exact inputs before tuning."""
function register_search!(jobs, at_index, k, raw, reversal, generator)

    # Only a common index k gives the same package stream for every base.
    candidates = get!(at_index, k, Int[])
    for id in candidates
        other = jobs[id]

        # Test the series and reversal separately, even for the first factor.
        if isequal(raw, other.raw) && same_parameters(reversal, other.reversal) &&
                same_parameters(generator, other.generator)
            return id
        end
    end

    # Keep the original generator unchanged for all searches.
    shocks = JumpHMM._generator_series(raw, reversal)
    push!(jobs, (; k, raw, reversal, generator, shocks))
    push!(candidates, length(jobs))
    return length(jobs)
end

"""Build each regression once and identify the common searches across fits."""
function panel_searches(p)

    # Hold separate simulation models so updates cannot change the search inputs.
    fits = Dict{String,MyGeneralFactorModel}()
    ids = Dict{String,Vector{Int}}()
    jobs = NamedTuple[]
    at_index = Dict{Int,Vector{Int}}()

    # Only the general model has a second recall rule.
    for name in (PANEL_SPECS..., "Imperfect recall")

        # Changing recall width leaves the General regression and reversals fixed.
        if name == "Imperfect recall"
            f = deepcopy(fits["General"])

            # Restore the package build defaults before comparing generator inputs.
            for g in [f.factor_models; f.own_models]
                g.N_recall = IMPERFECT_RECALL
                g.ϵ = 1e-4
            end
        else

            # Estimate the reversals and emissions without running a grid search.
            data = merge(specification(p, name, "original"), (reversal=true, replay=false))
            f = JumpHMM.build(MyGeneralFactorModel, data)
        end

        # This panel has one fitted residual per stock, so k counts every stock.
        @assert length(f.own_models) == 491 && !any(isnothing, f.own_models)
        raw = generator_series(f)
        reversals = [f.factor_reversals; f.own_reversals]
        generators = [f.factor_models; f.own_models]
        ids[name] = Int[]

        # Register the factors first and stock residuals second.
        for k in eachindex(generators)
            id = register_search!(jobs, at_index, k, raw[k], reversals[k], generators[k])
            push!(ids[name], id)
        end
        fits[name] = with_episodes(f, 0.0, 100.0)
    end

    # Equal job indices certify the stream, series, reversal and all generator fields.
    for (direct, mixed) in (("Sector raw", "Sectors"), ("Unmixed", "General"))
        @assert isequal(fits[direct].U, fits[mixed].U)
        first_own = length(fits[direct].factor_models) + 1 # first residual after the factors
        @assert ids[direct][first_own:end] == ids[mixed][first_own:end]
    end
    println(length(jobs), " distinct searches for ", sum(length, values(ids)), " coordinates")
    flush(stdout)
    return (; fits, ids, jobs)
end

"""Retune distinct generators, then distribute their settings in full-fit order."""
function tune_panel(plan, base)

    # The default grid, 40 paths and 126 lags match JumpHMM.build.
    chosen = Vector{Tuple{Int,Float64}}(undef, length(plan.jobs))
    Threads.@threads :dynamic for id in eachindex(plan.jobs)
        job = plan.jobs[id]
        stream = JumpHMM._replay_seed(base, job.k)
        tuned = JumpHMM.tune_replay(job.generator, job.shocks; seed=stream)
        chosen[id] = (tuned.N_buffer, tuned.p_replay)
    end

    # Save every coordinate, including the settings shared by two specifications.
    settings = NamedTuple[]
    for (name, f) in plan.fits
        generators = [f.factor_models; f.own_models]

        # Record the common search index as well as the package stream index.
        for k in eachindex(generators)
            id = plan.ids[name][k]
            n, p = chosen[id]
            push!(settings, (; base, model=name, k, search=id, n, p))
        end
    end

    return DataFrame(settings)
end

"""Restore a complete set of searches and verify its correspondence with the fixed fits."""
function apply_settings!(plan, settings, base, folder)

    # Check one row per coordinate, including settings shared between specifications.
    @assert nrow(settings) == sum(length, values(plan.ids))
    @assert allunique(settings, [:model, :k])
    seen = Dict{Int,Tuple{Int,Float64}}()
    for row in eachrow(settings)
        @assert row.base == base && row.search == plan.ids[row.model][row.k]
        choice = (row.n, row.p)
        @assert get!(seen, row.search, choice) == choice
        f = plan.fits[row.model]
        nf = length(f.factor_models)
        g = row.k <= nf ? f.factor_models[row.k] : f.own_models[row.k - nf] # residuals follow factors
        g.N_buffer, g.p_replay = choice
    end
    @assert length(seen) == length(plan.jobs)

    # Check both full fits before using their simulated markets.
    if base == first(REPLAY_BASES)

        # Load the references without modifying the fitted models.
        for (name, file) in (("General", "both"), ("Imperfect recall", "imperfect"))
            saved = load(joinpath(folder, "general-fixed-$file.jld2"), "model")
            reference = [saved.factor_models; saved.own_models]
            f = plan.fits[name]
            generators = [f.factor_models; f.own_models]
            @assert length(reference) == length(generators) == 507

            # Compare all factors and residuals in the saved order.
            for k in eachindex(generators)
                check_setting(generators[k], reference[k], (name, k))
            end
            println(name, " verified 507 saved settings")
        end
    end
end

"""Fix observed benchmarks, overlapping histories and market seeds across searches."""
function panel_windows(p)

    # Classify each upper-triangle pair once.
    within = CartesianIndex{2}[]
    across = CartesianIndex{2}[]
    for j in eachindex(p.labels), i in 1:j-1
        group = p.labels[i] == p.labels[j] ? within : across
        push!(group, CartesianIndex(i, j))
    end

    # The half-year study and portfolio use stocks with complete training histories.
    complete = Int[]
    for (i, column) in enumerate(eachcol(p.G))
        all(isfinite, column) && push!(complete, i)
    end
    holdings = sector_holdings(p.tickers, p.labels, complete)
    cutoff = quantile(basket_holding_period_changes(p.G[:, holdings]), .05)
    later, spy = panel_2026(p.tickers)
    sectors = sort(unique(p.labels))
    members = Vector{Int}[]

    # Keep the sector order of the original block files.
    for sector in sectors
        push!(members, findall(==(sector), p.labels))
    end

    # Each stock is scored against its own observed days in this period.
    windows = NamedTuple[]
    for (window, G, market, offset) in (("Training", p.G, p.market, 5660),
            ("2025", p.H, p.future_market, 6660), ("2026", later, spy, 7660))
        c = window_context(p, holdings, cutoff, G, market, within, across)
        refs = Vector{Float64}[]

        # Sort once for the empirical distribution comparisons.
        for column in eachcol(G)
            push!(refs, sort(filter(isfinite, column)))
        end
        push!(windows, (; window, offset, days=size(G, 1), c, refs, complete, sectors, members, tickers=p.tickers))
    end
    return windows
end

"""Compute the specification scores and retain each market's matrix for resampling."""
function specification_draw(X, w, seed)

    # Match each pair on the later of the two stocks' first observed days.
    c = w.c
    D = overlap_correlations(X, c.starts)
    row = metrics(X, D, c.C, c.within, c.across, c.starts)
    ks = zeros(length(w.refs))
    ratio = similar(ks)

    # Use the stock's own dates for the marginal comparisons.
    for i in eachindex(ks)
        g = X[c.starts[i]:end, i]
        ks[i] = distances(g, w.refs[i]).ks
        ratio[i] = var(g) / var(w.refs[i])
    end
    return (; seed, D, row, ks, ratio)
end

"""Draw one market for all comparisons that use the same fitted generator."""
function panel_draw(f, name, w, starts, seed)

    # The resampled index shares SPY with the modeled single index.
    path = JumpHMM.sample_dependence(f, w.days; seed)
    spy = path.factors[:, 1]
    spec = extra = panel_row = half = nothing

    # Score only the seven printed replay specifications.
    if name in PANEL_SPECS
        spec = specification_draw(path.G, w, seed)

        # Only the Market regression supplies resampled residuals.
        if name == "Market"
            extra = specification_draw(resampled_index(f, spy, starts, seed), w, seed)
        end
    end

    # General without episodes supplies both the panel and specification tables.
    if name in ("General", "Replay and jumps", "Imperfect recall")
        model = name == "General" ? "Replay" : name
        panel_row = (; window=w.window, model, reversal=true, seed, score_market(path.G, spy, w.c)...)

        # The half-year statistics use the same training draw.
        if w.window == "Training"
            half = (; model, reversal=true, seed, block_statistics(path.G[:, w.complete], spy)...)
        end
    end
    return (; spec, extra, panel_row, half)
end

"""Reduce one set of 40 markets, with repeated indices allowed in bootstrap samples."""
function summarize_draws!(tables, pairs, draws, indices, w, model, repeat)

    # Average correlations before measuring the error of the average matrix.
    average = zeros(size(w.c.C))
    ks = zeros(length(indices), length(w.tickers))
    ratio = similar(ks)
    for (row, index) in enumerate(indices)
        d = draws[index]
        average .+= d.D
        ks[row, :] = d.ks
        ratio[row, :] = d.ratio
    end
    average ./= length(indices)
    errors = abs.(average .- w.c.C)
    within, across = w.c.within, w.c.across
    window = w.window
    push!(tables.averages, (; window, model, repeat, average_error=mean(errors[[within; across]]),
        average_within=mean(errors[within]), average_across=mean(errors[across])))

    # Take medians over markets separately for each stock before combining stocks.
    for (i, ticker) in enumerate(w.tickers)
        push!(tables.stocks, (; window, model, repeat, ticker, ks=median(view(ks, :, i)),
            variance_ratio=median(view(ratio, :, i))))
    end

    # Report the sector blocks of each mean matrix, including Real Estate and Utilities.
    blocks = sector_blocks(average, w.members)
    for j in eachindex(w.sectors), i in 1:j
        push!(tables.blocks, (; window, model, repeat, first=w.sectors[i], second=w.sectors[j],
            correlation=blocks[i, j]))
    end

    # Preserve the two training heatmaps in the original upper-triangle order.
    if !isnothing(pairs)
        index = 0

        # Store each distinct pair once.
        for j in eachindex(w.tickers), i in 1:j-1
            index += 1
            pairs[index, repeat+1] = average[i, j] # column one is the unresampled mean
        end
    end
end

"""Check the compressed first-seed means in the same order as the original pair file."""
function verify_pairs(directory, model, tickers)

    # Five consecutive Float64 vectors hold the mean and its four bootstrap estimates.
    compressed = read(joinpath(directory, "pairs-$model.f64.gz"))
    bytes = transcode(CSV.CodecZlib.GzipDecompressor, compressed)
    pairs = reshape(reinterpret(Float64, bytes), :, 5)
    reference = reference_table("specs-replay-$model-pairs.csv.gz")
    @assert size(pairs, 1) == nrow(reference) == binomial(length(tickers), 2)
    @assert all(isfinite, pairs)

    # Match both ticker names for every upper-triangle entry.
    index = 0
    for j in eachindex(tickers), i in 1:j-1
        index += 1
        @assert (reference.first[index], reference.second[index]) == (tickers[i], tickers[j])
    end
    delta = maximum(abs.(reference.correlation .- pairs[:, 1]))
    @assert delta <= 1e-10
    println(model, " verified ", index, " pairs, maximum difference ", delta)
end

"""Save per-market scores and recompute the nonlinear summaries on four resamples."""
function record_spec!(tables, stage, w, model, draws, samples)

    # Preserve all 40 market rows in simulation order.
    for d in draws
        push!(tables.markets, (; window=w.window, model, seed=d.seed, d.row...))
    end

    # Only the two training heatmaps require individual pair values on disk.
    keep_pairs = w.window == "Training" && model in HEATMAPS
    pairs = keep_pairs ? zeros(binomial(length(w.tickers), 2), 5) : nothing
    summarize_draws!(tables, pairs, draws, 1:REPLICATIONS, w, model, 0)
    for repeat in axes(samples, 2)
        summarize_draws!(tables, pairs, draws, samples[:, repeat], w, model, repeat)
    end

    # Write the pair means before releasing this specification's market matrices.
    if keep_pairs
        bytes = collect(reinterpret(UInt8, vec(pairs)))
        write(joinpath(stage, "pairs-$model.f64.gz"), transcode(CSV.CodecZlib.GzipCompressor, bytes))
    end
end

"""Score all variants on the same market seeds and bootstrap indices within a window."""
function score_window!(tables, plan, stage, w, starts, samples)

    # Reuse the General search when switching on jump episodes.
    for name in (PANEL_SPECS..., "Replay and jumps", "Imperfect recall")
        f = name == "Replay and jumps" ? with_episodes(plan.fits["General"], 1e-4, 100.0) : plan.fits[name]
        results = Vector{NamedTuple}(undef, REPLICATIONS)

        # Index by replication to keep market order independent of scheduling.
        Threads.@threads for r in 1:REPLICATIONS
            results[r] = panel_draw(f, name, w, starts, w.offset + r)
        end

        # A training market can contribute to all three comparisons.
        for result in results
            isnothing(result.panel_row) || push!(tables.panel, result.panel_row)
            isnothing(result.half) || push!(tables.half, result.half)
        end

        # The resampled index has its own scores but uses the Market search.
        if name in PANEL_SPECS
            record_spec!(tables, stage, w, name, getproperty.(results, :spec), samples)

            # Score the second use of the same simulated SPY path.
            if name == "Market"
                record_spec!(tables, stage, w, "Single index", getproperty.(results, :extra), samples)
            end
        end
    end
end

"""Check the three panel rows and all seven specifications, including stock summaries."""
function verify_panel(directory, tickers)

    # Read back the files that the collector will use, including the compressed pairs.
    frames = Dict{Symbol,DataFrame}()
    for kind in (:panel, :half, :markets, :stocks, :blocks, :averages)
        frames[kind] = CSV.read(joinpath(directory, "$kind.csv"), DataFrame)
    end

    # Verify both panels of the heatmap.
    for model in HEATMAPS
        verify_pairs(directory, model, tickers)
    end

    # Include only the printed panel generators, all with reversal.
    for (file, frame, keys) in (("generator-study-panel.csv", frames[:panel], [:window, :model, :reversal, :seed]),
            ("correlation-blocks.csv", frames[:half], [:model, :reversal, :seed]))
        original = reference_table(file)
        keep = original.reversal .& in.(original.model, Ref(PANEL_ROWS))
        check_scores(file, copy(frame), original[keep, :], keys)
    end

    # Combine all six source files so the resampled index is checked as well.
    for (kind, fields) in ((:markets, [:seed]), (:stocks, [:ticker]), (:blocks, [:first, :second]), (:averages, Symbol[]))
        files = DataFrame[]

        # Market contains both single-index models.
        for name in PANEL_SPECS
            tag = replace(name, " " => "-")
            push!(files, reference_table("specs-replay-$tag-$kind.csv"))
        end
        original = vcat(files...)
        frame = frames[kind]

        # Only the unresampled estimates have first-seed references.
        if kind != :markets
            frame = select(frame[frame.repeat .== 0, :], Not(:repeat))
        end
        check_scores(kind, copy(frame), original[original.model .!= "Observed", :], [:window, :model, fields...])
    end
end

"""Write one complete search to a staging directory and publish it atomically."""
function evaluate_panel(plan, windows, base, folder, stage, destination)

    # Save the fitted settings inside the unpublished directory.
    started = time()
    file = joinpath(stage, "settings.csv")

    # Reuse only a complete set of settings.
    if isfile(file)

        # An interruption during simulation need not repeat the searches.
        println("Restoring completed searches for ", base)
    else

        # A partial settings file cannot pass as a complete set of searches.
        settings = tune_panel(plan, base)
        CSV.write(file * ".part", settings)
        mv(file * ".part", file)
        println(now(), " tuned ", base, " in ", round(time() - started; digits=2), " s")
    end
    flush(stdout)
    apply_settings!(plan, CSV.read(file, DataFrame), base, folder)
    tables = (panel=NamedTuple[], half=NamedTuple[], markets=NamedTuple[], stocks=NamedTuple[],
        blocks=NamedTuple[], averages=NamedTuple[], samples=NamedTuple[])

    # A separate reproducible stream per search makes resampling independent of restarts.
    rng = Xoshiro(11 + base - first(REPLAY_BASES))
    for w in windows
        samples = rand(rng, 1:REPLICATIONS, REPLICATIONS, 4)

        # Store the actual seeds so Python can resample scalar scores on the same markets.
        for repeat in axes(samples, 2), r in axes(samples, 1)
            push!(tables.samples, (; window=w.window, repeat, seed=w.offset + samples[r, repeat]))
        end
        score_window!(tables, plan, stage, w, windows[1].c.starts, samples)
    end

    # All files, including both heatmaps, belong to the same directory rename.
    for (kind, rows) in pairs(tables)
        CSV.write(joinpath(stage, "$kind.csv"), DataFrame(rows))
    end
    base == first(REPLAY_BASES) && verify_panel(stage, windows[1].tickers)
    publish_seed(stage, destination, started)
end

"""Resume in base-seed order and verify the first checkpoint on every invocation."""
function run_panel(mode, work, folder; last_base=last(REPLAY_BASES))

    # A bounded prefix supports a two-seed interruption test.
    bases = search_range(mode, work, folder)
    p = panel(save_roster=false)
    windows = panel_windows(p)
    plan = panel_searches(p)

    # A completed seed needs no further searches or simulations.
    for base in bases
        base > last_base && break
        destination = joinpath(work, "panel-$base")

        # Only a fully written directory has the final name.
        if isdir(destination)

            # Recheck the persisted scores and fitted settings even in check mode.
            if base == first(REPLAY_BASES)
                settings = CSV.read(joinpath(destination, "settings.csv"), DataFrame)
                apply_settings!(plan, settings, base, folder)
                verify_panel(destination, p.tickers)
            end
            println("Skipping completed panel-", base)
            continue
        end
        stage = mkpath(destination * ".part")
        println(now(), " starting panel-", base)
        flush(stdout)
        evaluate_panel(plan, windows, base, folder, stage, destination)
    end
end

# The original CSVs and saved fits are read-only in both modes.
if abspath(PROGRAM_FILE) == @__FILE__
    run_panel(ARGS...)
end
