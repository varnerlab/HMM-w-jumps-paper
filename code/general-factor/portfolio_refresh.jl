# Refresh the general model through December 2025 and score 2026 as a held-out period.
include("sector_portfolio.jl")

function refresh_data(p)
    dates, stock_prices, spy_prices = jldopen(PRICES, "r") do file
        dates = file["dates"]
        rows = findall(d -> Date(2016,1,1) <= d <= Date(2025,12,31), dates)
        columns = Dict(t => i for (i,t) in enumerate(file["tickers"]))
        prices = file["close"]
        return dates[rows], prices[rows, [columns[t] for t in p.tickers]], prices[rows, columns["SPY"]]
    end
    G = excess_growth_rates(restart_after_gap(stock_prices); rf=0.0)
    market = excess_growth_rates(spy_prices; rf=0.0)
    days = size(p.G,1)
    @assert isequal(G[1:days,:], p.G) && market[1:days] == p.market
    levels = CSV.read(joinpath(ROOT,"fred-levels-2025-asof-20251231.csv"), DataFrame)
    @assert levels.date == dates[days+1:end]
    # Take every difference, including the first one, within the same ALFRED vintage.
    extra = hcat(diff(levels.DGS10), diff(levels.T10YIE), 252 .* diff(log.(levels.DCOILBRENTEU)),
                 252 .* diff(log.(levels.DTWEXBGS)))
    return (; dates, G, market, economic=vcat(p.x, extra), extra, labels=p.labels)
end

function fit_dates(data, first_year, last_year)
    closes = findall(d -> first_year <= year(d) <= last_year, data.dates)
    rows = first(closes):last(closes)-1
    return JumpHMM.build(MyGeneralFactorModel, (growth_rates=data.G[rows,:],
        market_growth_rates=data.market[rows], economic_factors=data.economic[rows,:], sector=data.labels))
end

function project_new_dates(old, data, rows)
    market = data.market[rows]
    x = data.economic[rows,:]
    base_residual = data.G[rows,:] - hcat(ones(length(rows)), market, x) * old.Θ
    sector = JumpHMM.sector_factors(base_residual, data.labels)
    @assert sector.sectors == old.sectors
    factors = hcat(market, x, sector.F)
    Z = (factors .- old.μ') / UpperTriangular(old.A')
    U = base_residual - sector.F * old.Δ
    return (; Z, U)
end

# Re-estimate on the original state boundaries so the same state has the same meaning.
function update_hmm!(transitions, emissions, history)
    g = filter(isfinite, history)
    states = JumpHMM.assign_states(transitions.boundaries, g)
    transitions.transition = JumpHMM.estimate_transition(states, transitions.number_of_states)
    transitions.stationary = JumpHMM.stationary_distribution(transitions.transition)
    e = JumpHMM.estimate_emissions(states, g, emissions.number_of_states; ν=emissions.ν, min_obs=2)
    emissions.emission_μ, emissions.emission_σ = e.μ, e.σ
    emissions.emission_n, emissions.emission_fallback = e.n, e.fallback
end

function refresh_hmms(old, next, first_old)
    transitions, emissions = deepcopy(old), deepcopy(old)
    for j in eachindex(old.factor_models)
        update_hmm!(transitions.factor_models[j], emissions.factor_models[j], vcat(old.Z[first_old:end,j], next.Z[:,j]))
    end
    for j in eachindex(old.own_models)
        if !isnothing(old.own_models[j])
            update_hmm!(transitions.own_models[j], emissions.own_models[j], vcat(old.U[first_old:end,j], next.U[:,j]))
        end
    end
    both = deepcopy(emissions)
    for (src,dst) in zip([transitions.factor_models; transitions.own_models], [both.factor_models; both.own_models])
        if !isnothing(src)
            dst.transition, dst.stationary = src.transition, src.stationary
        end
    end
    return (; transitions, emissions, both)
end

function component_fits(data, old, full, new_rows, first_old, window)
    next = project_new_dates(old, data, new_rows)
    updates = refresh_hmms(old, next, first_old)
    @assert old.sectors == full.sectors
    # Change the common shocks or the stock exposures while replaying the same stochastic draws.
    exposures = deepcopy(old)
    exposures.Θ, exposures.Δ = full.Θ, full.Δ
    common = deepcopy(old)
    common.μ, common.A = full.μ, full.A
    mapping = deepcopy(old)
    mapping.Θ, mapping.Δ, mapping.μ, mapping.A = full.Θ, full.Δ, full.μ, full.A
    return [(; window, name, fit) for (name,fit) in [("Frozen",old),
        ("Transitions only",updates.transitions), ("Emissions only",updates.emissions),
        ("Transitions and emissions",updates.both), ("Stock exposures only",exposures),
        ("Common factor covariance only",common), ("Factor map only",mapping), ("Full update",full)]]
end

function refresh_study()
    BLAS.set_num_threads(1)
    p = panel(save_roster=false)
    data = refresh_data(p)
    new_rows = size(p.G,1)+1:size(data.G,1)
    models = component_fits(data, fit_dates(data,2016,2024), fit_dates(data,2016,2025),
        new_rows, 1, "Expanding")
    # The first 2021 growth rate connects its first and second closes, as in the full rolling fit.
    old_dates = filter(d -> 2020 <= year(d) <= 2024, data.dates)
    first_old = findfirst(d -> year(d) == 2021, old_dates)
    append!(models, component_fits(data, fit_dates(data,2020,2024), fit_dates(data,2021,2025),
        new_rows, first_old, "Five-year"))
    # These two controls distinguish adding 2025 from removing 2020 in the five-year update.
    push!(models, (; window="Window control", name="2020-25", fit=fit_dates(data,2020,2025)))
    push!(models, (; window="Window control", name="2021-24", fit=fit_dates(data,2021,2024)))
    observed, _ = panel_2026(p.tickers)
    holdings = sector_holdings(p.tickers, p.labels, findall(c -> all(isfinite,c),eachcol(p.G)))
    reference = basket_reference(observed[:,holdings],p.labels[holdings])
    cutoff = quantile(basket_holding_period_changes(p.G[:,holdings]),.05)
    function score(G)
        return (; joint_491=joint_losses(G), basket_scores(view(G,:,holdings),reference,cutoff)...)
    end
    results = DataFrame([(; window="Observed", model="Observed", seed=0, score(observed)...)])
    for (window,name,fit) in models
        samples = Vector{NamedTuple}(undef,200)
        Threads.@threads for i in eachindex(samples)
            seed = 7660+i
            G = JumpHMM.sample_dependence(fit,size(observed,1);seed).G
            samples[i] = (; window, model=name, seed, score(G)...)
        end
        append!(results,DataFrame(samples))
    end
    CSV.write(joinpath(OUT,"portfolio-refresh-2026.csv"),results)
    write_refresh_summary(results)
end

function write_refresh_summary(results)
    summary = NamedTuple[]
    for rows in groupby(results, [:window, :model])
        rates = rows.joint_491
        observed = first(rows.model) == "Observed"
        push!(summary, (; window=first(rows.window), model=first(rows.model), histories=length(rates),
            median_joint_pct=median(rates), q10_joint_pct=observed ? missing : quantile(rates,.1),
            q90_joint_pct=observed ? missing : quantile(rates,.9),
            first40_joint_pct=observed ? missing : median(rates[1:40])))
    end
    CSV.write(joinpath(OUT,"portfolio-refresh-summary.csv"),DataFrame(summary))
end

if abspath(PROGRAM_FILE) == @__FILE__
    refresh_study()
end
