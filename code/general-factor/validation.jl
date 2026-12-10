# Repeat the single-index and marginal comparisons on the same calendar as the factor study.
include("run.jl")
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
    a = abs.(g)
    return [cor(view(a,1:length(a)-k), view(a,k+1:length(a))) for k in 1:25]
end

function describe(g)
    r = g .* (100/252)
    return (; n=length(r), mean=mean(r), volatility=std(r)*sqrt(252), skew=skewness(r),
        kurt=kurtosis(r), q01=quantile(r,.01), q99=quantile(r,.99),
        raw1=cor(r[1:end-1],r[2:end]), abs1=first(lag_curve(r)))
end

function score(g, ref)
    return (; distances(g,ref.sorted)..., acf=mean(abs.(lag_curve(g) .- ref.curve)), kurt=kurtosis(g))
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
            ref = (sorted=sort(data),curve=lag_curve(data))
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
        ref = (sorted=sort(data), curve=lag_curve(data))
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
    ref = (sorted=sort(g),curve=lag_curve(g))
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

function small_score(G, ref)
    C = cor(G)
    errors = [abs(C[i,j]-ref.C[i,j]) for j in 2:4 for i in 1:j-1]
    flag = G .< mapslices(x -> quantile(x,.05),G;dims=1)
    days = vec(sum(flag;dims=2))
    return (; pair_error=mean(errors), joint=100*sum(days.*(days.-1))/(12*length(days)),
        stock_ks=mean(distances(G[:,i],ref.sorted[i]).ks for i in 2:4))
end

# Match the within-year growth rates used for the partial-2026 SPY comparison.
function panel_2026(tickers)
    observed = jldopen(PRICES, "r") do f
        dates = f["dates"]
        days = findall(d -> Date(2026,1,2) <= d <= Date(2026,11,24), dates)
        @assert length(days) == 226 && dates[first(days)] == Date(2026,1,2) && dates[last(days)] == Date(2026,11,24)
        columns = Dict(t => i for (i,t) in enumerate(f["tickers"]))
        f["close"][days, [columns[t] for t in ["SPY"; tickers]]]
    end
    @assert all(isfinite, observed) && all(>(0), observed)
    rates = excess_growth_rates(observed; rf=0.0)
    return rates[:,2:end], rates[:,1]
end

function validate_panel(p, roster)
    stock_rows, fit_rows, small, panel_scores = (NamedTuple[] for _ in 1:4)
    training_starts = [findfirst(isfinite,col) for col in eachcol(p.G)]
    selected = [only(findall(==(t),roster.ticker)) for t in ["NVDA","JNJ","JPM"]]
    training_four = hcat(p.market,p.G[:,selected])
    marginal = [JumpHMM.build(MyJumpHiddenMarkovModel,(growth_rates=c,number_of_states=100,ν=5.0,ϵ=1e-4,λ=100.0)) for c in collect.(eachcol(training_four))]
    copulas = [(name,JumpHMM.build(kind,(growth_rates=training_four,))) for (name,kind) in
        [("Gaussian copula",MyGaussianCopulaModel),("Student-t copula",MyStudentTCopulaModel),("Vine copula",MyVineCopulaModel)]]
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
        four_ref = (C=cor(historical),sorted=sort.(collect.(eachcol(historical))))
        Cref = overlap_correlations(G,starts)
        push!(small,(;window,model="Observed",seed=0,small_score(historical,four_ref)...))
        for r in 1:REPLICATIONS
            seed=5660+1000*(wi-1)+r
            drawn = [sort(vec(JumpHMM.simulate(m,length(gm);number_of_paths=1,seed=seed+10000*i).growth_rates)) for (i,m) in enumerate(marginal)]
            for (name,copula) in copulas
                Random.seed!(seed)
                ranks = JumpHMM.sample_dependence(copula,length(gm))
                g = hcat([drawn[i][invperm(sortperm(ranks[:,i]))] for i in 1:4]...)
                push!(small,(;window,model=name,seed,small_score(g,four_ref)...))
            end
        end
        for (model,fit) in [("Market",market),("Single index",market),("General",general)]
            @info "Scoring stock distributions" window model
            ks = zeros(length(refs),REPLICATIONS)
            variance_ratio = similar(ks)
            for r in 1:REPLICATIONS
                seed=5660+1000*(wi-1)+r
                if model=="Single index"
                    m = JumpHMM.simulate(market.factor_models[1],length(gm);number_of_paths=1,seed)
                    factor = vec(m.growth_rates)
                    rng = Xoshiro(100000+seed)
                    sim = hcat([market.Θ[1,i] .+ market.Θ[2,i].*factor .+
                        rand(rng,view(market.U,training_starts[i]:size(p.G,1),i),length(gm)) for i in eachindex(refs)]...)
                else
                    path = JumpHMM.sample_dependence(fit,length(gm);seed)
                    sim, factor = path.G, path.factors[:,1]
                end
                for (i,ref) in enumerate(refs)
                    g = view(sim,starts[i]:size(G,1),i)
                    ks[i,r] = distances(g,ref).ks
                    variance_ratio[i,r] = var(g)/var(ref)
                end
                C = overlap_correlations(sim,starts)
                pair_error = mean(abs(C[i,j]-Cref[i,j]) for j in 2:length(refs) for i in 1:j-1)
                push!(panel_scores,(;window,model,seed,pair_error))
                push!(small,(;window,model,seed,small_score(hcat(factor,sim[:,selected]),four_ref)...))
            end
            for (i,ticker) in enumerate(roster.ticker)
                push!(stock_rows,(;window,model,ticker,ks=median(ks[i,:]),variance_ratio=median(variance_ratio[i,:])))
            end
        end
    end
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
