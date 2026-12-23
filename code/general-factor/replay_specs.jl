# Score the six factor specifications on 491 stocks with one generator for every factor and residual.
# Usage: julia -t 4 replay_specs.jl GENERATOR SPECIFICATION, where GENERATOR is original, replay or imperfect.
include("replay_common.jl")

const GENERATOR = ARGS[1]
const SPECIFICATION = ARGS[2]

"""Select the regression, mixing and generator options for one specification."""
function specification(p, name=SPECIFICATION, method=GENERATOR)

    # The two direct specifications with sectors use the original factor coordinates.
    options = Dict("Market" => (; cholesky_step=false), "Sector raw" => (; sector=p.labels, cholesky_step=false),
        "Sectors" => (; sector=p.labels), "Economic" => (; economic_factors=p.x),
        "Unmixed" => (; sector=p.labels, economic_factors=p.x, cholesky_step=false),
        "General" => (; sector=p.labels, economic_factors=p.x))
    generators = Dict("original" => (;), "replay" => REPLAY_KEYS, "imperfect" => merge(REPLAY_KEYS, (hmm_options=(N_recall=IMPERFECT_RECALL,),)))
    generator = generators[method]
    return merge((growth_rates=p.G, market_growth_rates=p.market), options[name], generator)
end

# Resample the observed regression residuals around the simulated SPY path.
function resampled_index(f, spy, starts, seed)
    rng = Xoshiro(100000 + seed)
    G = zeros(length(spy), length(starts))
    for i in eachindex(starts)
        G[:, i] = f.Θ[1, i] .+ f.Θ[2, i] .* spy .+ rand(rng, view(f.U, starts[i]:size(f.U, 1), i), length(spy))
    end
    return G
end

function score_specification(p, f)
    starts = [findfirst(isfinite, c)::Int for c in eachcol(p.G)]
    within = [CartesianIndex(i,j) for j in eachindex(p.labels) for i in 1:j-1 if p.labels[i] == p.labels[j]]
    across = [CartesianIndex(i,j) for j in eachindex(p.labels) for i in 1:j-1 if p.labels[i] != p.labels[j]]
    sectors = sort(unique(p.labels))
    members = [findall(==(s), p.labels) for s in sectors]
    later, _ = panel_2026(p.tickers)
    names = SPECIFICATION == "Market" ? ["Market", "Single index"] : [SPECIFICATION]
    markets, stocks, blocks, averages = (NamedTuple[] for _ in 1:4)
    pairs = Dict{String,Matrix{Float64}}()
    for (window, G, first_seed) in [("Training", p.G, 5660), ("2025", p.H, 6660), ("2026", later, 7660)]
        first_days = [findfirst(isfinite, c)::Int for c in eachcol(G)]
        C = overlap_correlations(G, first_days)
        refs = [sort(filter(isfinite, c)) for c in eachcol(G)]
        if SPECIFICATION == "Market"
            push!(markets, (; window, model="Observed", seed=0, metrics(G, C, C, within, across, first_days)...))
        end
        results = Vector{Any}(undef, REPLICATIONS)
        Threads.@threads for r in 1:REPLICATIONS
            seed = first_seed + r
            path = JumpHMM.sample_dependence(f, size(G, 1); seed)
            results[r] = map(names) do name
                X = name == "Single index" ? resampled_index(f, path.factors[:, 1], starts, seed) : path.G
                D = overlap_correlations(X, first_days)
                distance = [distances(X[first_days[i]:end, i], refs[i]).ks for i in eachindex(refs)]
                ratio = [var(view(X, first_days[i]:size(X, 1), i)) / var(refs[i]) for i in eachindex(refs)]
                (; seed, D, distance, ratio, row=metrics(X, D, C, within, across, first_days))
            end
        end
        for (k, name) in enumerate(names)
            average = mean(x[k].D for x in results)
            for x in results
                push!(markets, (; window, model=name, x[k].seed, x[k].row...))
            end
            errors = abs.(average .- C)
            push!(averages, (; window, model=name, average_error=mean(errors[[within; across]]),
                average_within=mean(errors[within]), average_across=mean(errors[across])))
            for i in eachindex(refs)
                push!(stocks, (; window, model=name, ticker=p.tickers[i], ks=median(x[k].distance[i] for x in results),
                    variance_ratio=median(x[k].ratio[i] for x in results)))
            end
            simulated = sector_blocks(average, members)
            for j in eachindex(sectors), i in 1:j
                push!(blocks, (; window, model=name, first=sectors[i], second=sectors[j], correlation=simulated[i, j]))
            end
            if window == "Training"
                pairs[name] = average
            end
        end
    end
    tag = "$(GENERATOR)-$(replace(SPECIFICATION, " " => "-"))"
    for (name, table) in [("markets", markets), ("stocks", stocks), ("blocks", blocks), ("averages", averages)]
        CSV.write(joinpath(OUT, "specs-$(tag)-$(name).csv"), DataFrame(table))
    end
    if SPECIFICATION in ("Unmixed", "General")
        table = [(; first=p.tickers[i], second=p.tickers[j], correlation=pairs[SPECIFICATION][i, j]) for j in eachindex(p.tickers) for i in 1:j-1]
        CSV.write(joinpath(OUT, "specs-$(tag)-pairs.csv.gz"), DataFrame(table); compress=true)
    end
end

# Allow the seed study to reuse the specification and resampling functions.
if abspath(PROGRAM_FILE) == @__FILE__

    # Fit the requested generator and specification.
    BLAS.set_num_threads(1)
    p = panel(save_roster=false)
    model = JumpHMM.build(MyGeneralFactorModel, specification(p))

    # The generator comparison scores replay with jump episodes separately.
    if GENERATOR != "original"
        model = with_episodes(model, 0.0, 100.0)
    end
    score_specification(p, model)
end
