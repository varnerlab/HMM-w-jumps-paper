include("Revision.jl")
using .Revision, JumpHMM, JLD2, DataFrames, CSV, Statistics, StatsBase

function mechanisms()
    R=Revision; fit,inp=R.fit_revision(); cfg=R.CFG
    train=JumpHMM.excess_growth_rates(inp.prices); test=JumpHMM.excess_growth_rates(inp.testprices)
    rows=NamedTuple[]; curves=NamedTuple[]; hills=NamedTuple[]
    observedrows=NamedTuple[];observedmoments=NamedTuple[]
    for (window,G) in [("training",train),("holdout",test)]
        for ticker in ["SPY","NVDA","JNJ","JPM","equal_weight_portfolio"]
            j=ticker=="SPY" ? 1 : ticker=="equal_weight_portfolio" ? 0 : findfirst(==(ticker),inp.tickers)+1
            x=j==0 ? vec(mean(G[:,2:end];dims=2)) : G[:,j]
            hist=j==0 ? vec(mean(train[:,2:end];dims=2)) : train[:,j]
            μ=mean(hist);σ=std(hist)
            push!(observedmoments,(window=window,ticker=ticker,n=length(x),kurt=kurtosis(x),variance=var(x)))
            for side in [-1,1],threshold in [1.,1.5,2.,3.,4.,6.,8.,12.,16.]
                push!(observedrows,(window=window,ticker=ticker,side=side,threshold=threshold,probability=mean(side.*((x.-μ)./σ).>threshold),n=length(x)))
            end
        end
    end
    CSV.write(joinpath(R.OUT,"observed-tail-curves.csv"),DataFrame(observedrows))
    CSV.write(joinpath(R.OUT,"observed-moments.csv"),DataFrame(observedmoments))
    for (window,observed) in [("training",train),("holdout",test)]
        n=size(observed,1); reps=cfg[window=="training" ? "training_paths_per_seed" : "holdout_paths_per_seed"]
        for ticker in ["NVDA","JNJ","JPM"]
            j=findfirst(==(ticker),inp.tickers); s=fit.base.sector_index[j]
            μ=mean(train[:,j+1]); σ=std(train[:,j+1])
            for enabled in [false,true]
                label=enabled ? "m1s1o1" : "m0s0o0"; m=fit.models[label]
                pools=Dict(k=>Float64[] for k in ["all","active","inactive","forced","ordinary"])
                for (batch,seed) in enumerate(cfg["seeds"]),rep in 1:reps
                    id=(window=="training" ? 0 : 1_000_000)+batch*100_000+rep+(enabled ? 5_000_000 : 0)
                    market=JumpHMM.simulate(m.market_model,n;n_paths=1,seed=id).paths[1]
                    sector=JumpHMM.simulate(m.sector_models[s],n;n_paths=1,seed=10^12+10^4*id+s).paths[1]
                    own=JumpHMM.simulate(m.own_models[j],n;n_paths=1,seed=2*10^12+10^4*id+j).paths[1]
                    x=JumpHMM.compose_name(fill(m.α[j],n),fill(m.β[j],n),m.δ[j],market.observations,sector.observations,own.observations;
                        ψ=m.ψ[j],ε_center=m.ε_center[j]).g
                    flags=market.jumps .| sector.jumps .| own.jumps; active=any(flags)
                    append!(pools["all"],x); append!(pools[active ? "active" : "inactive"],x)
                    append!(pools["forced"],x[flags]);append!(pools["ordinary"],x[.!flags])
                    push!(rows,(ticker=ticker,window=window,case=label,seed=seed,rep=rep,active=active,
                        forced_fraction=mean(flags),kurt=kurtosis(x),variance=var(x)))
                end
                for (stratum,x) in pools
                    isempty(x) && continue
                    for side in [-1,1],threshold in [1.,1.5,2.,3.,4.,6.,8.,12.,16.]
                        push!(curves,(ticker=ticker,window=window,case=label,stratum=stratum,side=side,
                            threshold=threshold,probability=mean(side.*((x.-μ)./σ).>threshold),n=length(x)))
                    end
                    for side in [-1,1],fraction in [.005,.01,.02,.05,.1]
                        y=filter(>(0),side.*(x.-μ))
                        push!(hills,(ticker=ticker,window=window,case=label,stratum=stratum,side=side,
                            fraction=fraction,n=length(y),alpha=R.hill(y;frac=fraction,min_count=100)))
                    end
                end
            end
            @info "Multi-asset tail mechanism" window ticker
        end
    end
    CSV.write(joinpath(R.OUT,"multi-tail-paths.csv"),DataFrame(rows))
    CSV.write(joinpath(R.OUT,"multi-tail-curves.csv"),DataFrame(curves))
    CSV.write(joinpath(R.OUT,"multi-hill.csv"),DataFrame(hills))
    # Diagnose the existing conditional objective without choosing a new fit.
    m=fit.base.market_model; obs=train[:,1]; targetacf=R.acf25(obs); targetκ=kurtosis(obs)
    tuning=NamedTuple[]
    for epsilon in [1e-4,5e-4,1e-3]
        jp=JumpHMM.JumpParameters(epsilon,90.;p_neg=.52,N_tail=5)
        cand=JumpHMM.JumpHiddenMarkovModel(m.partition,m.transition,m.emissions,m.stationary,jp,m.ν,m.rf,m.dt)
        scores=Float64[];active=Bool[]
        for rep in 1:1000
            p=JumpHMM.simulate(cand,length(obs);n_paths=1,seed=60_000_000+rep).paths[1]
            push!(active,any(p.jumps));push!(scores,sum((R.acf25(p.observations).-targetacf).^2)+.2*(kurtosis(p.observations)-targetκ)^2)
        end
        push!(tuning,(epsilon=epsilon,lambda=90.,n_paths=length(active),n_active=sum(active),
            conditional_objective=mean(scores[active]),unconditional_objective=mean(scores)))
    end
    CSV.write(joinpath(R.OUT,"epsilon-diagnostic.csv"),DataFrame(tuning))
end

mechanisms()
