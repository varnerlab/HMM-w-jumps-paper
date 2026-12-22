# Hold the general factor model fixed and change only the generator of its factors and stock residuals.
# Run "export" first, then factor_generators_garch.py, then "simulate" for Training, 2025 and 2026.
include("sector_portfolio.jl")
include("severity_rule.jl")

const SERIES_FILE = joinpath(OUT, "factor-generator-series.jld2")
const GARCH_FILE = joinpath(OUT, "factor-generator-garch.csv")
const GARCH_BURN = 1000

function fitted_general_model(p)
    return JumpHMM.build(MyGeneralFactorModel, (growth_rates=p.G, market_growth_rates=p.market,
        economic_factors=p.x, sector=p.labels))
end

# Collect the 16 factor coordinates and the stock residuals, each on its own observed dates.
function training_series(p, model)
    series = Vector{Float64}[]
    for j in axes(model.Z, 2)
        push!(series, model.Z[:, j])
    end
    for i in axes(model.U, 2)
        first_day = findfirst(isfinite, p.G[:, i])
        push!(series, model.U[first_day:end, i])
    end
    return series
end

function severity_settings()
    grid = CSV.read(joinpath(OUT, "severity-rule-grid.csv"), DataFrame)
    choice = only(eachrow(grid[grid.selected, :]))
    return (; epsilon=severity_trigger(0.60, choice.duration), duration=choice.duration,
        extreme_probability=choice.probability, size_weight=choice.body, extreme_weight=choice.event,
        excess_weight=choice.excess_weight)
end

# Draw a GARCH(1,1) path around zero, the mean of every factor coordinate and residual.
function garch_path(fit, student, days, seed)
    rng = Xoshiro(seed)
    variance = fit.omega / (1 - fit.alpha - fit.beta)
    g = zeros(days)
    for t in 1:(GARCH_BURN + days)
        if student
            shock = rand(rng, TDist(fit.nu)) * sqrt((fit.nu - 2) / fit.nu)
        else
            shock = randn(rng)
        end
        innovation = sqrt(variance) * shock
        variance = fit.omega + fit.alpha * innovation^2 + fit.beta * variance
        if t > GARCH_BURN
            g[t - GARCH_BURN] = innovation
        end
    end
    return g
end

function with_episodes(model, epsilon, duration)
    changed = deepcopy(model)
    for m in [changed.factor_models; changed.own_models]
        m.ϵ = epsilon
        m.λ = duration
    end
    return changed
end

# Score the excess kurtosis and both autocorrelations of every stock, then take medians across stocks.
function stock_facts(G, starts, reference)
    stocks = size(G, 2)
    kurt, signed1, magnitude1, signed_error, magnitude_error = (zeros(stocks) for _ in 1:5)
    for i in 1:stocks
        g = G[starts[i]:end, i]
        signed = lag_correlations(g)
        magnitude = lag_correlations(abs.(g))
        kurt[i] = kurtosis(g)
        signed1[i] = signed[1]
        magnitude1[i] = magnitude[1]
        signed_error[i] = mean(abs.(signed .- reference.signed[:, i]))
        magnitude_error[i] = mean(abs.(magnitude .- reference.magnitude[:, i]))
    end
    return (; stock_kurt=median(kurt), stock_signed1=median(signed1), stock_magnitude1=median(magnitude1),
        stock_signed_error=median(signed_error), stock_magnitude_error=median(magnitude_error))
end

function score_market(G, spy, context)
    basket = view(G, :, context.holdings)
    b = basket_scores(basket, context.basket, context.cutoff)
    C = overlap_correlations(G, context.starts)
    panel_scores = metrics(G, C, context.C, context.within, context.across, context.starts)
    s = score(spy, context.spy)
    return (; within_error=b.within_error, across_error=b.across_error, basket_joint=b.joint,
        basket_signed1=b.signed1, basket_magnitude1=b.magnitude1, basket_signed_error=b.signed,
        basket_magnitude_error=b.magnitude, basket_kurt=b.excess_kurtosis, basket_q05=b.q05,
        basket_volatility=100*std(basket_log_growth(basket))*sqrt(252),
        basket_mean=100*252*mean(basket_log_growth(basket)),
        pair_error=panel_scores.pair_error, panel_joint=panel_scores.joint,
        stock_facts(G, context.starts, context.stocks)...,
        spy_kurt=s.kurt, spy_signed_error=s.signed_acf, spy_magnitude_error=s.acf, spy_volatility=100*std(spy)/sqrt(252))
end

function window_context(p, holdings, cutoff, G, spy, within, across)
    starts = [findfirst(isfinite, col)::Int for col in eachcol(G)]
    signed = hcat([lag_correlations(G[starts[i]:end, i]) for i in axes(G, 2)]...)
    magnitude = hcat([lag_correlations(abs.(G[starts[i]:end, i])) for i in axes(G, 2)]...)
    return (; holdings, cutoff, starts, within, across, C=overlap_correlations(G, starts),
        basket=basket_reference(G[:, holdings], p.labels[holdings]), spy=score_reference(spy),
        stocks=(; signed, magnitude))
end

function simulate_generators(p, model, chosen, replications)
    series = training_series(p, model)
    factors = size(model.Z, 2)
    @assert factors == 16 && length(series) == factors + 491 && all(!isnothing, model.own_models)
    rules = [fit_severity_rule(y) for y in series]
    models = [model.factor_models; model.own_models]
    settings = severity_settings()
    garch = CSV.read(GARCH_FILE, DataFrame)
    likelihood = garch[garch.student .&& garch.method .== "likelihood", :]
    student_t = garch[garch.student .&& garch.method .== "targeted", :]
    gaussian = garch[.!garch.student .&& garch.method .== "targeted", :]
    @assert likelihood.series == student_t.series == gaussian.series == 1:length(series)
    spy_setting = episode_comparator()
    off = with_episodes(model, 0.0, 0.0)
    fitted = with_episodes(model, spy_setting.epsilon, spy_setting.duration)
    loadings = vcat(model.Θ[2:end, :], model.Δ)
    mixing = UpperTriangular(Matrix(model.A'))

    complete = findall(c -> all(isfinite, c), eachcol(p.G))
    holdings = sector_holdings(p.tickers, p.labels, complete)
    cutoff = quantile(basket_holding_period_changes(p.G[:, holdings]), 0.05)
    within = [CartesianIndex(i,j) for j in eachindex(p.labels) for i in 1:j-1 if p.labels[i] == p.labels[j]]
    across = [CartesianIndex(i,j) for j in eachindex(p.labels) for i in 1:j-1 if p.labels[i] != p.labels[j]]
    later, later_spy = panel_2026(p.tickers)
    rows = NamedTuple[]
    for (window, G, spy, first_seed) in [("Training", p.G, p.market, 5660), ("2025", p.H, p.future_market, 6660),
                                         ("2026", later, later_spy, 7660)]
        if window != chosen
            continue
        end
        days = size(G, 1)
        context = window_context(p, holdings, cutoff, G, spy, within, across)
        push!(rows, (; window, model="Observed", seed=0, score_market(G, spy, context)...))
        results = Vector{Vector{NamedTuple}}(undef, replications)
        Threads.@threads for r in 1:replications
            seed = first_seed + r
            original = JumpHMM.sample_dependence(model, days; seed)
            Z = (original.factors .- model.μ') / mixing
            severity = zeros(days, length(series))
            untargeted = zeros(days, length(series))
            student = zeros(days, length(series))
            normal = zeros(days, length(series))
            for k in eachindex(series)
                path_seed = seed * 1_000_000_000 + k
                severity[:, k] = severity_path(models[k], rules[k], settings, days, path_seed).growth_rates
                untargeted[:, k] = garch_path(likelihood[k, :], true, days, path_seed + 500_000_000)
                student[:, k] = garch_path(student_t[k, :], true, days, path_seed + 500_000_000)
                normal[:, k] = garch_path(gaussian[k, :], false, days, path_seed + 500_000_000)
            end
            shared = 1:factors
            own = factors+1:length(series)
            market_only = copy(Z)
            market_only[:, 1] = severity[:, 1]
            draws = [("Severity, market only", market_only, original.U),
                     ("Severity, all factors", severity[:, shared], original.U),
                     ("Severity, factors and stocks", severity[:, shared], severity[:, own]),
                     ("t-GARCH as in the SPY benchmark", untargeted[:, shared], untargeted[:, own]),
                     ("t-GARCH, all factors", student[:, shared], original.U),
                     ("t-GARCH, factors and stocks", student[:, shared], student[:, own]),
                     ("GARCH, factors and stocks", normal[:, shared], normal[:, own])]
            scored = NamedTuple[]
            push!(scored, (; window, model="Original", seed, score_market(original.G, original.factors[:, 1], context)...))
            for (name, fit) in [("Jumps off", off), ("Original, SPY frequency", fitted)]
                path = JumpHMM.sample_dependence(fit, days; seed)
                push!(scored, (; window, model=name, seed, score_market(path.G, path.factors[:, 1], context)...))
            end
            @assert isapprox((Z * model.A' .+ model.μ') * loadings .+ model.Θ[1, :]' .+ original.U, original.G; rtol=1e-8)
            for (name, coordinates, residuals) in draws
                shared_paths = coordinates * model.A' .+ model.μ'
                simulated = shared_paths * loadings .+ model.Θ[1, :]' .+ residuals
                push!(scored, (; window, model=name, seed, score_market(simulated, shared_paths[:, 1], context)...))
            end
            results[r] = scored
        end
        for scored in results
            append!(rows, scored)
        end
    end
    CSV.write(joinpath(OUT, "factor-generators-$(chosen).csv"), DataFrame(rows))
end

if abspath(PROGRAM_FILE) == @__FILE__
    BLAS.set_num_threads(1)
    p = panel(save_roster=false)
    model = fitted_general_model(p)
    if first(ARGS) == "export"
        jldsave(SERIES_FILE; series=training_series(p, model))
    else
        # Give the window and, for a quick check, a smaller number of markets.
        replications = length(ARGS) > 2 ? parse(Int, ARGS[3]) : REPLICATIONS
        simulate_generators(p, model, ARGS[2], replications)
    end
end
