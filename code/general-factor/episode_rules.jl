# Compare SPY paths from forced-tail episodes with paths from the severity rule.
include("sector_portfolio.jl")
include("severity_rule.jl")

const LAGS = 1:252

function forced_tail_paths(model, days, first_seed)
    paths = zeros(days, SINGLE_ASSET_PATHS)
    flags = falses(days, SINGLE_ASSET_PATHS)
    records = NamedTuple[]
    single_asset_paths(model, days; first_seed, require_episode=true) do path, info
        paths[:, info.replicate] = vec(path.growth_rates)
        flags[:, info.replicate] = vec(path.episodes)
        push!(records, (; info.seed, info.candidate))
    end
    return (; paths, flags, records)
end

# Retain seeds in order until 100 paths contain an episode, as for the forced-tail rule.
function severity_paths(model, rule, settings, days, first_seed)
    paths = zeros(days, SINGLE_ASSET_PATHS)
    flags = falses(days, SINGLE_ASSET_PATHS)
    records = NamedTuple[]
    candidate = 0
    while length(records) < SINGLE_ASSET_PATHS
        candidate += 1
        seed = first_seed + candidate - 1
        path = severity_path(model, rule, settings, days, seed)
        if any(path.episodes)
            push!(records, (; seed, candidate))
            paths[:, length(records)] = path.growth_rates
            flags[:, length(records)] = path.episodes
        end
    end
    return (; paths, flags, records)
end

# Fraction of days in each bin, divided by the bin width.
function histogram_density(g, edges)
    density = zeros(length(edges) - 1)
    for i in eachindex(density)
        density[i] = count(x -> edges[i] <= x < edges[i+1], g) / (length(g) * (edges[i+1] - edges[i]))
    end
    return density
end

function band(rows)
    return (; mean=mean(rows), low=quantile(rows, 0.05), high=quantile(rows, 0.95))
end

# Score one path on excess kurtosis and on the autocorrelations of signed and absolute growth.
function path_scores(g, observed)
    errors = score(g, score_reference(observed))
    full = StatsBase.autocor(abs.(g), [1, 5, 25])
    return (; acf1=full[1], acf5=full[2], acf25=full[3], kurt=kurtosis(g), sd_ratio=std(g)/std(observed),
        volatility=100*std(g)/sqrt(252), q01=quantile(g, 0.01), abs1=first(lag_curve(g)),
        signed1=first(lag_correlations(g)), signed_error=errors.signed_acf, magnitude_error=errors.acf)
end

function record_scores!(rows, window, group, sample, observed)
    for (r, record) in enumerate(sample.records)
        push!(rows, (; window, group, record..., days=length(observed), episode_days=count(sample.flags[:, r]),
            path_scores(sample.paths[:, r], observed)...))
    end
end

function compare_rules()
    p = panel(save_roster=false)
    _, spy_2026 = panel_2026(p.tickers)
    g = p.market
    days = length(g)
    model = JumpHMM.build(MyJumpHiddenMarkovModel, (growth_rates=g, number_of_states=100, ν=5.0, N_tail=5, p_neg=0.52))
    rule = fit_severity_rule(g)
    grid = CSV.read(joinpath(OUT, "severity-rule-grid.csv"), DataFrame)
    choice = only(eachrow(grid[grid.selected, :]))
    settings = (; epsilon=severity_trigger(0.60, choice.duration), duration=choice.duration,
        extreme_probability=choice.probability, size_weight=choice.body, extreme_weight=choice.event,
        excess_weight=choice.excess_weight)
    println("Severity settings: ", settings)
    println("Thresholds (%): ", rule.threshold .* (100/252), "   loss probabilities: ", rule.loss_probability)

    rows = NamedTuple[]
    severity = severity_paths(model, rule, settings, days, 4_300_001)
    record_scores!(rows, "Training", "severity", severity, g)
    for (window, observed, first_seed) in [("2025", p.future_market, 4_800_001), ("2026", spy_2026, 5_300_001)]
        sample = severity_paths(model, rule, settings, length(observed), first_seed)
        record_scores!(rows, window, "severity", sample, observed)
    end
    fitted = episode_comparator()
    model.ϵ, model.λ = fitted.epsilon, fitted.duration
    forced = forced_tail_paths(model, days, 91001)
    model.ϵ = 10 * fitted.epsilon
    tenfold = forced_tail_paths(model, days, 91001)
    record_scores!(rows, "Training", "fitted", forced, g)
    record_scores!(rows, "Training", "tenfold", tenfold, g)

    # Save the curves, bands and first retained path drawn in Figure 4.
    edges = collect(-32.0:1.0:32.0)
    curves, densities = NamedTuple[], NamedTuple[]
    example = DataFrame(day=1:days, observed=g)
    observed_acf = StatsBase.autocor(abs.(g), LAGS)
    observed_density = histogram_density(g, edges)
    for (group, sample) in [("fitted", forced), ("tenfold", tenfold), ("severity", severity)]
        acf = [StatsBase.autocor(abs.(path), LAGS) for path in eachcol(sample.paths)]
        density = [histogram_density(path, edges) for path in eachcol(sample.paths)]
        for lag in LAGS
            push!(curves, (; group, lag, observed=observed_acf[lag], band([a[lag] for a in acf])...))
        end
        for i in 1:length(edges)-1
            push!(densities, (; group, left=edges[i], right=edges[i+1], observed=observed_density[i],
                band([d[i] for d in density])...))
        end
        example[!, group] = sample.paths[:, 1]
        example[!, group * "_episode"] = Int.(sample.flags[:, 1])
    end
    observed_row = (; window="Training", group="observed", seed=0, candidate=0, days, episode_days=0, path_scores(g, g)...)
    CSV.write(joinpath(OUT, "episode-rules-paths.csv"), DataFrame([observed_row; rows]))
    CSV.write(joinpath(OUT, "episode-rules-acf.csv"), DataFrame(curves))
    CSV.write(joinpath(OUT, "episode-rules-density.csv"), DataFrame(densities))
    CSV.write(joinpath(OUT, "episode-rules-example.csv"), example)
end

compare_rules()
