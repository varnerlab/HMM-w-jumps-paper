# Repeat the single-index and marginal comparisons on the same calendar as the factor study.
include("run.jl")
include("temporal_scores.jl")
using Random

function distances(g, ordered)
    simulated = sort(g)
    n = length(ordered)
    @assert length(simulated) == n
    i = j = largest = 0
    while i < n || j < n
        x = min(i < n ? ordered[i+1] : Inf, j < n ? simulated[j+1] : Inf)
        while i < n && ordered[i+1] <= x
            i += 1
        end
        while j < n && simulated[j+1] <= x
            j += 1
        end
        largest = max(largest, abs(i-j))
    end
    return (; ks=largest/n, w1=mean(abs.(simulated .- ordered))*100/252)
end

function lag_curve(g)
    return lag_correlations(abs.(g))
end

function describe(g)
    r = g .* (100/252)
    return (; n=length(r), mean=mean(r), volatility=std(r)*sqrt(252), skew=skewness(r),
        kurt=kurtosis(r), q01=quantile(r,.01), q99=quantile(r,.99),
        raw1=cor(r[1:end-1],r[2:end]), abs1=first(lag_curve(r)))
end

function score_reference(g)
    return (; sorted=sort(g), curve=lag_curve(g), signed=lag_correlations(g))
end

function score(g, ref)
    return (; distances(g,ref.sorted)..., acf=mean(abs.(lag_curve(g) .- ref.curve)),
        signed_acf=mean(abs.(lag_correlations(g) .- ref.signed)), kurt=kurtosis(g))
end

# Use the observed run lengths within each of eight states as a duration baseline.
function dwell_fit(training)
    m = JumpHMM.build(MyJumpHiddenMarkovModel,(growth_rates=training, number_of_states=8, ν=5.0))
    states = JumpHMM.assign_states(m.boundaries,training)
    runs = [Int[] for _ in 1:8]
    exits = [Int[] for _ in 1:8]
    first_day = 1
    for t in 2:length(states)
        if states[t] != states[t-1]
            push!(runs[states[t-1]],t-first_day)
            push!(exits[states[t-1]],states[t])
            first_day = t
        end
    end
    @assert all(!isempty, runs) && all(!isempty, exits)
    return (; m, states, runs, exits)
end

function dwell_draw(fit, days, seed)
    Random.seed!(seed)
    state = rand(fit.states)
    g = Vector{Float64}(undef,days)
    t = 1
    while t <= days
        last = min(days,t + rand(fit.runs[state]) - 1)
        for day in t:last
            g[day] = JumpHMM.sample_emission(fit.m,state)
        end
        t = last + 1
        state = rand(fit.exits[state])
    end
    return g
end

function validate_single(p,tickers)
    jump = episode_comparator()
    scores, observed, market_series, episodes = (NamedTuple[] for _ in 1:4)
    for ticker in ["SPY","NVDA","JNJ","JPM"]
        col = findfirst(==(ticker),tickers)
        training, later = ticker == "SPY" ? (p.market,p.future_market) : (p.G[:,col],p.H[:,col])
        @assert all(isfinite, training)
        for (window,data) in [("Training",training),("2025",later)]
            push!(observed,(;ticker,window,describe(data)...))
            ref = score_reference(data)
            if ticker == "SPY"
                append!(market_series,[(;window, day=i, daily_percent=v*100/252) for (i,v) in enumerate(data)])
                fit = dwell_fit(training)
                for j in 1:SINGLE_ASSET_PATHS
                    seed = 15660+j
                    rng = Xoshiro(seed)
                    bootstrap = rand(rng,training,length(data))
                    gaussian = mean(training) .+ std(training;corrected=false) .* randn(rng,length(data))
                    for (model,g) in [("Resample",bootstrap),("Gaussian iid",gaussian),("Semi-Markov",dwell_draw(fit,length(data),seed))]
                        push!(scores,(;ticker,window,model,states=model=="Semi-Markov" ? 8 : 0,seed,score(g,ref)...))
                    end
                end
            end
            for states in (ticker == "SPY" ? [40,60,100,200] : [100]), (model,epsilon) in [("Ordinary",0.0),("Episodes",jump.epsilon)]
                m = JumpHMM.build(MyJumpHiddenMarkovModel, (growth_rates=training,number_of_states=states,
                    ν=5.0,ϵ=epsilon,λ=jump.duration,N_tail=states÷20))
                single_asset_paths(m,length(data); first_seed=15661, require_episode=epsilon>0) do path, record
                    seed = record.seed
                    push!(episodes,(;ticker,window,model,states,record...))
                    push!(scores,(;ticker,window,model,states,seed,score(vec(path.growth_rates),ref)...))
                    if ticker == "SPY" && states==100 && model=="Episodes"
                        s = vec(path.states)
                        g = m.emission_μ[s] .+ m.emission_σ[s] .* randn(Xoshiro(seed+100000),length(s))
                        push!(scores,(;ticker,window,model="Gaussian episodes",states,seed,score(g,ref)...))
                    end
                end
            end
        end
    end
    for (file,rows) in [("single-validation",scores),("observed-series",observed),("spy-daily",market_series),("episode-incidence",episodes)]
        CSV.write(joinpath(OUT,file*".csv"), DataFrame(rows))
    end
end

# Apply the two lecture settings to the same practicum SPY fit as the clustering comparison.
function validate_spy_reference(p)
    rows = NamedTuple[]
    for (window,data) in [("Training",p.market),("2025",p.future_market)], epsilon in (1e-4,.001)
        ref = score_reference(data)
        m = build(MyJumpHiddenMarkovModel,(growth_rates=p.market,number_of_states=100,ν=5.,ϵ=epsilon,λ=100.))
        single_asset_paths(m,length(data);first_seed=15661,require_episode=true) do path,record
            g = vec(path.growth_rates)
            stats = describe(g)
            comparison = score(g, ref)
            push!(rows,(;window,epsilon,duration=100.,record...,stats.volatility,stats.q01,stats.kurt,stats.abs1,
                         comparison.ks,comparison.w1,comparison.acf))
        end
    end
    CSV.write(joinpath(OUT,"spy-reference-paths.csv"),DataFrame(rows))
end

# Keep 2026 as its own partial-year SPY evaluation; reuse the 2016–2024 benchmark fits.
function validate_spy_2026(p)
    dates, close = jldopen(PRICES, "r") do f
        idx = only(findall(==("SPY"),f["tickers"]))
        f["dates"], f["close"][:,idx]
    end
    g = excess_growth_rates(close[year.(dates) .== 2026];rf=0.0)
    CSV.write(joinpath(OUT,"spy-2026-daily.csv"),DataFrame(window=fill("2026",length(g)),
        day=eachindex(g),daily_percent=g .* (100/252)))
    ref = score_reference(g)
    fit = dwell_fit(p.market)
    rows = NamedTuple[]
    for seed in 15661:15760
        rng = Xoshiro(seed)
        bootstrap = rand(rng,p.market,length(g))
        gaussian = mean(p.market) .+ std(p.market;corrected=false).*randn(rng,length(g))
        for (model,path) in [("Resample",bootstrap),("Gaussian iid",gaussian),("Semi-Markov",dwell_draw(fit,length(g),seed))]
            push!(rows,(;ticker="SPY",window="2026",model,states=model=="Semi-Markov" ? 8 : 0,seed,score(path,ref)...))
        end
    end
    CSV.write(joinpath(OUT,"spy-2026-benchmarks.csv"),DataFrame(rows))
end

# Daily rebalancing holds equal dollars in all assets at each close.
basket_log_growth(G) = log.(vec(mean(exp.(G ./ 252); dims=2)))

const HOLDING_DAYS = 21

function holding_period_log_changes(log_growth)
    # One observation for each complete holding, starting at the first trading day of this window.
    return [100 * sum(view(log_growth, last-HOLDING_DAYS+1:last)) for last in HOLDING_DAYS:length(log_growth)]
end

basket_holding_period_changes(G) = holding_period_log_changes(basket_log_growth(G))

function small_score(G, ref, stress_cutoff)
    C = cor(G)
    errors = [abs(C[i,j]-ref.C[i,j]) for j in 2:4 for i in 1:j-1]
    flag = G .< mapslices(x -> quantile(x,.05),G;dims=1)
    days = vec(sum(flag;dims=2))
    changes = basket_holding_period_changes(G)
    return (; holding_days=HOLDING_DAYS, stress_q05=quantile(changes, .05), stress_rate=100 * mean(changes .< stress_cutoff),
        pair_error=mean(errors), joint=100*sum(days.*(days.-1))/(12*length(days)),
        stock_ks=mean(distances(G[:,i],ref.sorted[i]).ks for i in 2:4))
end

function fit_copula_benchmarks(training)
    marginal = [JumpHMM.build(MyJumpHiddenMarkovModel,(growth_rates=c,number_of_states=100,ν=5.0,ϵ=1e-4,λ=100.0)) for c in collect.(eachcol(training))]
    copulas = [(name,JumpHMM.build(kind,(growth_rates=training,))) for (name,kind) in
        [("Gaussian copula",MyGaussianCopulaModel),("Student-t copula",MyStudentTCopulaModel),("Vine copula",MyVineCopulaModel)]]
    return marginal, copulas
end

function draw_marginals(marginals, days, seed)
    paths = zeros(days, length(marginals))
    for (i, fit) in enumerate(marginals)
        path = JumpHMM.simulate(fit, days; number_of_paths=1, seed=seed+10000*i)
        paths[:,i] = vec(path.growth_rates)
    end
    return paths
end

function reorder_paths(paths, copula, seed)
    Random.seed!(seed)
    ranks = JumpHMM.sample_dependence(copula, size(paths,1))
    ordered = similar(paths)
    for i in axes(paths,2)
        ordered[sortperm(ranks[:,i]),i] = sort(paths[:,i])
    end
    return ordered
end

function draw_factor_market(fit, model, days, seed, starts)
    if model == "Single index"
        path = JumpHMM.simulate(fit.factor_models[1], days; number_of_paths=1, seed)
        factor = vec(path.growth_rates)
        rng = Xoshiro(100000+seed)
        stocks = zeros(days, length(starts))
        for i in eachindex(starts)
            residual = view(fit.U, starts[i]:size(fit.U,1), i)
            stocks[:,i] = fit.Θ[1,i] .+ fit.Θ[2,i] .* factor .+ rand(rng, residual, days)
        end
        return stocks, factor
    end
    path = JumpHMM.sample_dependence(fit, days; seed)
    return path.G, path.factors[:,1]
end

function validate_panel(p, roster)
    temporal = NamedTuple[]
    stock_rows, fit_rows, small, panel_scores = (NamedTuple[] for _ in 1:4)
    training_starts = [findfirst(isfinite,col) for col in eachcol(p.G)]
    selected = [only(findall(==(t),roster.ticker)) for t in ["NVDA","JNJ","JPM"]]
    training_four = hcat(p.market,p.G[:,selected])
    stress_cutoff = quantile(basket_holding_period_changes(training_four), .05)
    daily = DataFrame[]
    marginal, copulas = fit_copula_benchmarks(training_four)
    market = JumpHMM.build(MyGeneralFactorModel,(growth_rates=p.G, market_growth_rates=p.market, cholesky_step=false))
    general = JumpHMM.build(MyGeneralFactorModel,(growth_rates=p.G,market_growth_rates=p.market,economic_factors=p.x,sector=p.labels))
    for (i,ticker) in enumerate(roster.ticker)
        rows = training_starts[i]:size(p.G,1)
        y = p.G[rows,i]
        later = p.H[:,i]
        predicted = market.Θ[1,i] .+ market.Θ[2,i] .* p.future_market
        later_r2 = 1-sum(abs2,later.-predicted)/sum(abs2,later.-mean(later))
        push!(fit_rows,(;ticker,sector=roster.sector[i],market_beta=market.Θ[2,i],market_intercept=100*market.Θ[1,i]/252,
            holdout_market_r2=later_r2, full_r2=1-sum(abs2,general.U[rows,i])/sum(abs2,y.-mean(y))))
    end
    stocks2026, spy2026 = panel_2026(roster.ticker)
    windows = [("Training",p.G,p.market), ("2025",p.H,p.future_market), ("2026",stocks2026,spy2026)]
    for (wi,(window,G,gm)) in enumerate(windows)
        refs = [sort(filter(isfinite,c)) for c in eachcol(G)]
        starts = [findfirst(isfinite,c) for c in eachcol(G)]
        historical = hcat(gm,G[:,selected])
        observed = DataFrame(historical, ["SPY","NVDA","JNJ","JPM"])
        observed.window = fill(window, size(historical,1))
        observed.day = axes(historical,1)
        push!(daily, observed)
        four_ref = (C=cor(historical),sorted=sort.(collect.(eachcol(historical))))
        Cref = overlap_correlations(G,starts)
        record_four_assets!(temporal, window, "Observed", 0, historical)
        push!(small,(;window,model="Observed",seed=0,small_score(historical,four_ref,stress_cutoff)...))
        for r in 1:REPLICATIONS
            seed=5660+1000*(wi-1)+r
            paths = draw_marginals(marginal, length(gm), seed)
            record_four_assets!(temporal, window, "Marginals in time order", seed, paths)
            for (name,copula) in copulas
                g = reorder_paths(paths, copula, seed)
                record_four_assets!(temporal, window, name, seed, g)
                push!(small,(;window,model=name,seed,small_score(g,four_ref,stress_cutoff)...))
            end
        end
        for (model,fit) in [("Market",market),("Single index",market),("General",general)]
            @info "Scoring stock distributions" window model
            ks = zeros(length(refs),REPLICATIONS)
            variance_ratio = similar(ks)
            for r in 1:REPLICATIONS
                seed=5660+1000*(wi-1)+r
                sim, factor = draw_factor_market(fit, model, length(gm), seed, training_starts)
                for (i,ref) in enumerate(refs)
                    g = view(sim,starts[i]:size(G,1),i)
                    ks[i,r] = distances(g,ref).ks
                    variance_ratio[i,r] = var(g)/var(ref)
                end
                C = overlap_correlations(sim,starts)
                pair_error = mean(abs(C[i,j]-Cref[i,j]) for j in 2:length(refs) for i in 1:j-1)
                push!(panel_scores,(;window,model,seed,pair_error))
                four_paths = hcat(factor, sim[:, selected])
                record_four_assets!(temporal, window, model, seed, four_paths)
                push!(small,(;window,model,seed,small_score(four_paths,four_ref,stress_cutoff)...))
            end
            for (i,ticker) in enumerate(roster.ticker)
                push!(stock_rows,(;window,model,ticker,ks=median(ks[i,:]),variance_ratio=median(variance_ratio[i,:])))
            end
        end
    end
    CSV.write(joinpath(OUT,"four-asset-daily.csv"), vcat(daily...))
    CSV.write(joinpath(OUT,"four-asset-acf.csv.gz"), DataFrame(temporal); compress=true)
    for (file,rows) in [("stock-validation",stock_rows),("factor-fits",fit_rows),("four-asset",small),("index-comparison",panel_scores)]
        CSV.write(joinpath(OUT,file*".csv"),DataFrame(rows))
    end
end

function validate_study()
    mkpath(OUT)
    BLAS.set_num_threads(1)
    p = panel()
    roster = CSV.read(joinpath(OUT,"universe.csv"),DataFrame)
    validate_single(p,roster.ticker)
    validate_spy_2026(p)
    validate_panel(p,roster)
end

if abspath(PROGRAM_FILE) == @__FILE__
    validate_study()
end
