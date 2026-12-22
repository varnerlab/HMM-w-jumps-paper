module Revision

using JumpHMM, JLD2, CSV, DataFrames, Statistics, StatsBase, Distributions
using LinearAlgebra, Random, TOML, SHA, Printf

const ROOT = @__DIR__
const PAPER_ROOT = get(ENV, "HMM_PAPER_INPUT_ROOT", normpath(joinpath(ROOT, "..", "..")))
const DATA = joinpath(PAPER_ROOT, "code", "downstream-evaluation", "data")
const OUT = joinpath(ROOT, "results")
const CFG = TOML.parsefile(joinpath(ROOT, "config.toml"))
const BASELINE = joinpath(PAPER_ROOT, "code", "downstream-evaluation", "src", "Composers.jl")
include(BASELINE)

function jump_model(m, enabled)
    j = JumpHMM.JumpParameters(enabled ? CFG["epsilon"] : 0.0, CFG["lambda"];
        p_neg=CFG["p_neg"], N_tail=CFG["n_tail"])
    JumpHMM.JumpHiddenMarkovModel(m.partition, m.transition, m.emissions,
        m.stationary, j, m.ν, m.rf, m.dt)
end

"""Exact stationary state weights of the jump process, from renewal rewards.

After an episode the state has law u. Ordinary visits before the next positive
episode have expected row weights u * ((I-(1-a)P)^(-1)-I), a=epsilon*Pr(K>0).
The episode contributes E[K|K>0]u. This calculation does not assert that the
simulator, which starts with counter zero, starts in this augmented law.
"""
function stationary_weights(m)
    m.jump.ϵ == 0 && return copy(m.stationary)
    N=m.partition.N; nt=min(m.jump.N_tail,N)
    u=zeros(N); u[1:nt] .+= m.jump.p_neg/nt; u[N-nt+1:N] .+= (1-m.jump.p_neg)/nt
    q=-expm1(-m.jump.λ); a=m.jump.ϵ*q
    ordinary=((I-(1-a)*m.transition)' \ u) .- u
    v=ordinary .+ (m.jump.λ/q).*u
    v ./ sum(v)
end

function mixture_moments(m, w=stationary_weights(m))
    μ=[e.μ for e in m.emissions]; σ=[e.σ for e in m.emissions]
    ν=m.ν; center=dot(w,μ); d=μ .- center
    v=σ.^2 .* ν/(ν-2)
    m4=3 .* σ.^4 .* ν^2/((ν-2)*(ν-4))
    variance=dot(w,v .+ d.^2)
    fourth=dot(w,m4 .+ 6 .* d.^2 .* v .+ d.^4)
    (mean=center, variance=variance, kurt=fourth/variance^2-3)
end

mixture_sf(m,x,w=stationary_weights(m)) = sum(w[k]*ccdf(TDist(e.ν),(x-e.μ)/e.σ) for (k,e) in enumerate(m.emissions))

function inputs()
    u=load(joinpath(DATA,"universe.jld2")); ticks=u["tickers"]; P=u["prices"]
    sec=CSV.read(joinpath(PAPER_ROOT,"code","sim-experiment","data","SP500-GICS-Sectors.csv"),DataFrame)
    lookup=Dict(String(r.Ticker)=>String(r.Sector) for r in eachrow(sec))
    selected=[t for t in ticks if t!="SPY" && haskey(lookup,t)]
    sectors=[lookup[t] for t in selected]
    exclusions=DataFrame(ticker=String[],reason=String[])
    for t in ticks
        t=="SPY" && continue
        haskey(lookup,t) || push!(exclusions,(t,"no sector in the frozen classification file"))
    end
    # Membership uses training completeness and recorded sector labels only.
    for s in unique(sectors)
        count(==(s),sectors)>=2 || error("sector $s has fewer than two eligible training stocks")
    end
    order=[findfirst(==(t),ticks) for t in ["SPY";selected]]
    raw=load(joinpath(DATA,"SP500-Daily-OHLC-1-2-2025-to-12-31-2025.jld2"))
    # Raw archives store a dictionary of ticker DataFrames under dataset.
    test=haskey(raw,"dataset") ? raw["dataset"] : first(values(raw))
    test=haskey(test,"dataset") ? test["dataset"] : test
    maxobs=maximum(nrow(v) for v in values(test))
    eligible=[haskey(test,t) && nrow(test[t])==maxobs for t in selected]
    Pt=hcat(test["SPY"].close,[eligible[i] ? test[t].close : fill(NaN,maxobs) for (i,t) in enumerate(selected)]...)
    (tickers=selected,sectors=sectors,prices=P[:,order],testprices=Pt,holdout=eligible,
        exclusions=exclusions,alltickers=ticks,allprices=P)
end

function beta_scales(G, gm)
    n,M=size(G); W=CFG["beta_window"]; stride=CFG["beta_stride"]
    estimates=zeros(length(W:stride:n),M)
    for (r,t) in enumerate(W:stride:n), j in 1:M
        estimates[r,j]=cov(view(G,t-W+1:t,j),view(gm,t-W+1:t))/var(view(gm,t-W+1:t))
    end
    sd=vec(std(estimates;dims=1)); a=JumpHMM.ema_rate(CFG["beta_halflife"])
    sd .* sqrt((2-a)/a)
end

function fit_revision()
    pkgversion(JumpHMM)==v"0.4.1" || error("JumpHMM 0.4.1 required; found $(pkgversion(JumpHMM))")
    mkpath(OUT); inp=inputs()
    CSV.write(joinpath(OUT,"universe-exclusions.csv"),inp.exclusions)
    CSV.write(joinpath(OUT,"universe.csv"),DataFrame(ticker=inp.tickers,sector=inp.sectors,complete_2025=inp.holdout))
    fitpath=joinpath(OUT,"fit.jld2")
    isfile(fitpath) && return load(fitpath)["fit"],inp
    @info "Fitting revision" stocks=length(inp.tickers) sectors=length(unique(inp.sectors))
    t0=time()
    m,_=JumpHMM.fit(JumpHMM.SectorFactorModel,["SPY";inp.tickers],inp.prices,"SPY",inp.sectors;
        N=CFG["states"],ν=CFG["nu"],center_steps=CFG["center_steps"],center_seed=CFG["center_seed"])
    # Long-run population centers are deterministic functions of the frozen fit.
    # with_parameters shares the fitted arrays; replacing the center field changes
    # no fitted partition, emission, loading, variance budget or random draw.
    function withjump(m, mask)
        values=Any[getfield(m,f) for f in fieldnames(typeof(m))]
        for (f,v) in [(:market_model,jump_model(m.market_model,mask[1])),
                      (:sector_models,[jump_model(x,mask[2]) for x in m.sector_models]),
                      (:own_models,[jump_model(x,mask[3]) for x in m.own_models])]
            values[findfirst(==(f),fieldnames(typeof(m)))]=v
        end
        values[findfirst(==(:ε_center),fieldnames(typeof(m)))]=[mixture_moments(x).mean for x in values[findfirst(==(:own_models),fieldnames(typeof(m)))]]
        JumpHMM.SectorFactorModel(values...)
    end
    models=Dict{String,JumpHMM.SectorFactorModel}()
    for a in 0:1,b in 0:1,c in 0:1
        models["m$(a)s$(b)o$(c)"]=withjump(m,(a==1,b==1,c==1))
    end
    G=JumpHMM.excess_growth_rates(inp.prices); scale=beta_scales(G[:,2:end],G[:,1])
    for label in ["m0s0o0","m1s1o1"]
        models[label*"_drift"]=JumpHMM.with_parameters(models[label];β_halflife=CFG["beta_halflife"],β_scale=scale)
    end
    fit=(models=models,base=m,beta_scale=scale)
    jldsave(fitpath;fit=fit)
    CSV.write(joinpath(OUT,"parameters.csv"),DataFrame(ticker=inp.tickers,sector=inp.sectors,
        alpha=m.α,beta=m.β,delta=m.δ,psi=m.ψ,psi_drift=models["m0s0o0_drift"].ψ,beta_scale=scale,
        sigma2_own=m.σ²_own,sigma2_u=m.σ²_u))
    open(joinpath(OUT,"fit-metadata.toml"),"w") do io
        TOML.print(io,Dict("package_version"=>string(pkgversion(JumpHMM)),"package_commit"=>CFG["package_commit"],
            "training_stocks"=>length(inp.tickers),"holdout_stocks"=>sum(inp.holdout),
            "sectors"=>length(m.sectors),"wall_seconds"=>time()-t0,"centering"=>"analytic stationary emission-mixture mean"))
    end
    fit,inp
end

function acf25(x)
    y=abs.(x); z=y .- mean(y); den=sum(abs2,z)
    [dot(view(z,1:length(x)-l),view(z,1+l:length(x)))/den for l in 1:25]
end

function hill(x;frac=0.05,min_count=20)
    z=sort(filter(>(0),x);rev=true); k=floor(Int,frac*length(z))
    k>=min_count || return NaN
    ξ=mean(log.(view(z,1:k-1)./z[k])); ξ>0 ? 1/ξ : NaN
end

function reference(x,train)
    (g=x,sorted=sort(x),variance=var(x),sd_train=std(train),mu_train=mean(train),acf=acf25(x),
        left=quantile(train,.01),right=quantile(train,.99),q01=quantile(x,.01))
end

function metrics(x,r)
    z=sort(x); n=length(x)
    # The observed and simulated histories have identical lengths.
    (variance_ratio=var(x)/r.variance,kurt=kurtosis(x),acf_error=mean(abs.(acf25(x).-r.acf)),
        w1_sd=mean(abs.(z.-r.sorted))/r.sd_train,left_exceed=mean(x.<r.left),right_exceed=mean(x.>r.right),
        q01_sd=z[max(1,ceil(Int,.01n))]/r.sd_train,mean_growth=mean(x))
end

function joint_metrics(G, ref, sectors)
    loss=G .< reshape(ref,1,:); n,M=size(loss)
    counts=vec(sum(loss;dims=2)); allpairs=sum(counts.*(counts.-1))/(n*M*(M-1))
    numerator=0.0; denom=0
    for s in unique(sectors)
        ix=findall(==(s),sectors); c=vec(sum(loss[:,ix];dims=2))
        numerator+=sum(c.*(c.-1));denom+=length(ix)*(length(ix)-1)
    end
    within=numerator/(n*denom)
    between=(allpairs*M*(M-1)-within*denom)/(M*(M-1)-denom)
    # Mean pairwise covariance, computed without materializing all M^2 pairs.
    v=vec(var(G;dims=1)); total=var(vec(sum(G;dims=2)))
    covariance=(total-sum(v))/(M*(M-1))
    (joint_within=within,joint_between=between,mean_covariance=covariance)
end

function run_multi(mode="pilot")
    fit,inp=fit_revision(); models=fit.models
    train=JumpHMM.excess_growth_rates(inp.prices)
    test=JumpHMM.excess_growth_rates(inp.testprices)
    full=load(joinpath(DATA,"marginals.jld2"))["marginals"]
    residual=load(joinpath(DATA,"marginals-residuals.jld2"))["marginals"]
    cases=sort(collect(keys(models)))
    append!(cases,["gaussian_sim","residual_hmm","legacy_hybrid"])
    t0=time(); metric_names=keys(metrics(train[:,2],reference(train[:,2],train[:,2])))
    manifest=joinpath(ROOT,"Manifest.toml")
    fingerprints=Dict("manifest"=>bytes2hex(sha256(read(manifest))),"config"=>bytes2hex(sha256(read(joinpath(ROOT,"config.toml")))),
        "source"=>bytes2hex(sha256(read(@__FILE__))),"fit"=>bytes2hex(sha256(read(joinpath(OUT,"fit.jld2")))))
    for file in ["universe.jld2","marginals.jld2","marginals-residuals.jld2","SP500-Daily-OHLC-1-2-2025-to-12-31-2025.jld2"]
        fingerprints[file]=bytes2hex(sha256(read(joinpath(DATA,file))))
    end
    open(joinpath(OUT,"run-provenance.toml"),"w") do io; TOML.print(io,Dict("fingerprints"=>fingerprints,"config"=>CFG,"mode"=>mode));end
    for (window,observed,ix) in [("training",train,collect(eachindex(inp.tickers))),
                                  ("holdout",test,findall(inp.holdout))]
        n=size(observed,1); M=length(ix)
        refs=[reference(observed[:,i+1],train[:,i+1]) for i in ix]
        qleft=[r.left for r in refs]; sectors=inp.sectors[ix]
        obsjoint=joint_metrics(observed[:,ix.+1],qleft,sectors)
        obsport=vec(mean(observed[:,ix.+1];dims=2)); trainport=vec(mean(train[:,ix.+1];dims=2))
        portref=reference(obsport,trainport)
        CSV.write(joinpath(OUT,"observed-$(window).csv"),DataFrame([merge((window=window,),obsjoint,
            (portfolio_var=var(obsport),portfolio_kurt=kurtosis(obsport),portfolio_q01=quantile(obsport,.01),))]))
        reps=mode=="pilot" ? 2 : CFG[window=="training" ? "training_paths_per_seed" : "holdout_paths_per_seed"]
        for (batch,seed) in enumerate(CFG["seeds"])
            target=joinpath(OUT,"$(mode)-$(window)-$(seed).csv")
            isfile(target) && continue
            rows=NamedTuple[]; stockrows=NamedTuple[]; tailrows=NamedTuple[]
            for rep in 1:reps
                id=(window=="training" ? 0 : 1_000_000)+batch*100_000+rep
                off=JumpHMM.sample_draws(models["m0s0o0"],n;seed=id)
                on=JumpHMM.sample_draws(models["m1s1o1"],n;seed=id+5_000_000)
                # Off/on share fits; RNG streams differ. Within a factorial cell,
                # component arrays are reused exactly across all relevant cells.
                residualdraw=hcat([JumpHMM.simulate(jump_model(residual[inp.tickers[i]],false),n;
                    n_paths=1,seed=7*10^12+10^4*id+i).paths[1].observations for i in ix]...)
                fulldraw=hcat([JumpHMM.simulate(jump_model(full[inp.tickers[i]],false),n;
                    n_paths=1,seed=8*10^12+10^4*id+i).paths[1].observations for i in ix]...)
                for label in cases
                    jumpflags=falses(n,M)
                    if startswith(label,"m")
                        mask=(label[2]=='1',label[4]=='1',label[6]=='1')
                        d=(g_m=mask[1] ? on.g_m : off.g_m,m_states=mask[1] ? on.m_states : off.m_states,
                            jumps=mask[1] ? on.jumps : off.jumps,F=mask[2] ? on.F : off.F,
                            sector_jumps=mask[2] ? on.sector_jumps : off.sector_jumps,E=mask[3] ? on.E : off.E,
                            own_jumps=mask[3] ? on.own_jumps : off.own_jumps,Z=off.Z)
                        composed=JumpHMM.compose(models[label],d); G=composed.G[:,ix]; jumpflags=composed.name_jumps[:,ix]
                        market_active=any(d.jumps)
                    else
                        gm=off.g_m; base=fit.base
                        if label=="gaussian_sim"
                            rng=Xoshiro(9*10^12+id)
                            G=zeros(n,M)
                            # Gaussian comparator uses each real single-index residual variance.
                            for (j,i) in enumerate(ix)
                                eps=train[:,i+1].-base.α[i].-base.β[i].*train[:,1]
                                G[:,j]=base.α[i].+base.β[i].*gm.+std(eps).*randn(rng,n)
                            end
                        elseif label=="residual_hmm"
                            G=hcat([base.α[i].+base.β[i].*gm.+residualdraw[:,j] for (j,i) in enumerate(ix)]...)
                        else
                            G=hcat([compose_hybrid(base.α[i],base.β[i],base.r²[i],gm,fulldraw[:,j],var(gm),var(fulldraw[:,j]))[1] for (j,i) in enumerate(ix)]...)
                        end
                        market_active=false
                    end
                    vals=[metrics(view(G,:,j),refs[j]) for j in 1:M]
                    avg=NamedTuple{metric_names}(Tuple(mean(getfield(v,k) for v in vals) for k in metric_names))
                    port=vec(mean(G;dims=2)); pm=metrics(port,portref)
                    joint=joint_metrics(G,qleft,sectors)
                    push!(rows,merge((window=window,seed=seed,rep=rep,case=label,n_stocks=M,market_active=market_active,
                        stock_active_share=mean(any(view(jumpflags,:,j)) for j in 1:M)),avg,joint,
                        (portfolio_variance_ratio=pm.variance_ratio,portfolio_kurt=pm.kurt,portfolio_left_exceed=pm.left_exceed,
                         portfolio_q01=quantile(port,.01),)))
                    for (j,i) in enumerate(ix)
                        push!(stockrows,merge((ticker=inp.tickers[i],case=label,active=any(view(jumpflags,:,j))),vals[j]))
                        if inp.tickers[i] in ["NVDA","JNJ","JPM"]
                            z=(G[:,j].-refs[j].mu_train)./refs[j].sd_train
                            for side in [-1,1], threshold in [2.0,3.0,4.0,6.0,8.0,12.0]
                                push!(tailrows,(ticker=inp.tickers[i],case=label,side=side,threshold=threshold,
                                    exceed=sum(side.*z .> threshold),n=n))
                            end
                        end
                    end
                    z=(port.-mean(trainport))./std(trainport)
                    for side in [-1,1], threshold in [2.0,3.0,4.0,6.0,8.0,12.0]
                        push!(tailrows,(ticker="equal_weight_portfolio",case=label,side=side,threshold=threshold,
                            exceed=sum(side.*z .> threshold),n=n))
                    end
                end
                (rep%16==0 || mode=="pilot") && @info "Multi-asset progress" mode window seed rep seconds=round(time()-t0;digits=1)
            end
            CSV.write(target,DataFrame(rows))
            # Stock and tail summaries retain their seed clusters, not fictitious
            # independent historical observations or unrecorded asset exclusions.
            sdf=DataFrame(stockrows)
            sums=combine(groupby(sdf,[:ticker,:case,:active]),nrow=>:n_paths,
                [k=>mean=>k for k in metric_names]...)
            CSV.write(replace(target,".csv"=>"-stocks.csv"),sums)
            tails=combine(groupby(DataFrame(tailrows),[:ticker,:case,:side,:threshold]),:exceed=>sum=>:exceed,:n=>sum=>:n)
            CSV.write(replace(target,".csv"=>"-tails.csv"),tails)
        end
    end
    @info "Multi-asset complete" mode seconds=time()-t0
end

end # module
