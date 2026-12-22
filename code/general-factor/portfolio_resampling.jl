# Resample complete trading days so the market and every stock share each sampled shock.
include("sector_portfolio.jl")

function block_dates(rng, training_days, days, block)
    @assert 1 <= block <= training_days && days > 0
    indices = Vector{Int}(undef, days)
    for first in 1:block:days
        start = rand(rng, 1:training_days-block+1)
        stop = min(first + block - 1, days)
        indices[first:stop] = start:start+stop-first
    end
    return indices
end

# Score historical blocks on exactly the same portfolio as the factor and copula models.
function history_benchmark(p)
    complete = findall(col -> all(isfinite, col), eachcol(p.G))
    stocks = sector_holdings(p.tickers, p.labels, complete)
    labels = p.labels[stocks]
    later, _ = panel_2026(p.tickers)
    dates = training_closes()
    scores = NamedTuple[]
    for fit_window in ["fixed"; string.(2021:2025)]
        if fit_window == "fixed"
            training = p.G[:, stocks]
            windows = [("Training", training, 5660), ("2025", p.H[:, stocks], 6660),
                       ("2026", later[:, stocks], 7660)]
        else
            year = parse(Int, fit_window)
            train, observed, _ = rolling_window(p, dates, stocks, year)
            training = p.G[train, stocks]
            windows = [(fit_window, observed, 30000 + 1000*(year-2021))]
        end
        cutoff = quantile(basket_holding_period_changes(training), 0.05)
        replications = fit_window == "fixed" ? REPLICATIONS : ROLLING_REPLICATIONS
        for (window, observed, first_seed) in windows
            ref = basket_reference(observed, labels)
            for block in (10, 21, 42), rep in 1:replications
                seed = first_seed + rep
                indices = block_dates(Xoshiro(seed), size(training,1), size(observed,1), block)
                score = basket_scores(training[indices,:], ref, cutoff)
                push!(scores, (; fit_window, window, block, seed, cutoff, score...))
            end
        end
    end
    CSV.write(joinpath(OUT, "portfolio-history-blocks.csv"), DataFrame(scores))
end

# Use only adjacent source dates from the same sampled block for transition counts.
function refit_transitions!(model, growth, from, to)
    start = findfirst(isfinite, growth)
    states = JumpHMM.assign_states(model.boundaries, growth[start:end])
    T = model.transition
    fill!(T, 0)
    for (a,b) in zip(from,to)
        if a >= start && b >= start
            T[states[a-start+1],states[b-start+1]] += 1
        end
    end
    for row in eachrow(T)
        total = sum(row)
        if total == 0
            fill!(row, 1/length(row))
        else
            row ./= total
        end
    end
    model.stationary = JumpHMM.stationary_distribution(T)
end

function refit_market(p, indices, block)
    # The fitter expects missing pre-listing values first. Restore availability order
    # for the regressions, then map the genuine within-block pairs onto that order.
    available = vec(sum(isfinite, p.G; dims=2))
    order = sortperm(available[indices])
    position = invperm(order)
    dates = indices[order]
    fit = JumpHMM.build(MyGeneralFactorModel, (growth_rates=p.G[dates,:],
        market_growth_rates=p.market[dates], economic_factors=p.x[dates,:], sector=p.labels))
    adjacent = [i for i in 1:length(indices)-1 if i % block != 0]
    @assert all(indices[adjacent.+1] .== indices[adjacent].+1)
    from, to = position[adjacent], position[adjacent.+1]
    for (model, growth) in zip(fit.factor_models, eachcol(fit.Z))
        refit_transitions!(model, growth, from, to)
    end
    for (model, growth) in zip(fit.own_models, eachcol(fit.U))
        if !isnothing(model)
            refit_transitions!(model, growth, from, to)
        end
    end
    return fit
end

function refit_scores(p, later, stocks, refs, cutoff, rep)
    seed = 912000 + rep
    days = length(p.market)
    indices = block_dates(Xoshiro(seed), days, days, HOLDING_DAYS)
    fit = refit_market(p, indices, HOLDING_DAYS)
    scores = NamedTuple[]
    for (window, observed, first_seed) in [("2025", p.H, 6660), ("2026", later, 7660)]
        for r in 1:REPLICATIONS
            # Paired random streams compare refits under the same scenario draws.
            path_seed = first_seed + r
            G = JumpHMM.sample_dependence(fit, size(observed,1); seed=path_seed).G
            score = basket_scores(view(G,:,stocks), refs[window], cutoff)
            push!(scores, (; window, refit=rep, fit_seed=seed, seed=path_seed, block=HOLDING_DAYS,
                panel_joint=joint_losses(G), score...))
        end
    end
    return scores
end

function refit_study(p, reps)
    complete = findall(col -> all(isfinite, col), eachcol(p.G))
    stocks = sector_holdings(p.tickers, p.labels, complete)
    later, _ = panel_2026(p.tickers)
    refs = Dict(w => basket_reference(G[:,stocks], p.labels[stocks])
        for (w,G) in [("2025",p.H), ("2026",later)])
    cutoff = quantile(basket_holding_period_changes(p.G[:,stocks]), 0.05)
    results = Vector{Vector{NamedTuple}}(undef,length(reps))
    Threads.@threads for i in eachindex(reps)
        results[i] = refit_scores(p, later, stocks, refs, cutoff, reps[i])
    end
    return DataFrame(reduce(vcat,results))
end

if abspath(PROGRAM_FILE) == @__FILE__
    BLAS.set_num_threads(1)
    if length(ARGS) > 1 || (!isempty(ARGS) && first(ARGS) ∉ ("history", "refit"))
        error("Use history or refit, or omit the argument to run both experiments.")
    end
    p = panel(save_roster=false)
    if isempty(ARGS) || first(ARGS) == "history"
        history_benchmark(p)
    end
    if isempty(ARGS) || first(ARGS) == "refit"
        scores = refit_study(p, 1:100)
        CSV.write(joinpath(OUT, "portfolio-refits.csv"), scores)
    end
end
