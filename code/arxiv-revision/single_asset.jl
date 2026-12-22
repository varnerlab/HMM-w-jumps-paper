include("Revision.jl")
using .Revision, JumpHMM, Statistics, StatsBase, Distributions, JLD2, DataFrames, CSV, Random

function single_asset()
    R=Revision; cfg=R.CFG; out=R.OUT; mkpath(out)
    u=load(joinpath(R.DATA,"universe.jld2")); full=load(joinpath(R.DATA,"marginals.jld2"))["marginals"]
    raw=load(joinpath(R.DATA,"SP500-Daily-OHLC-1-2-2025-to-12-31-2025.jld2"))["dataset"]
    hub=load(joinpath(R.PAPER_ROOT,"code/spy-experiment/data/HMM-WJ-SPY-N-100-daily-aggregate.jld2"))
    pathrows=NamedTuple[]; curves=NamedTuple[]; hills=NamedTuple[]; summary=NamedTuple[]; exact=NamedTuple[]
    t0=time()
    for ticker in ["SPY","NVDA","JNJ","JPM"]
        index=findfirst(==(ticker),u["tickers"]); train=u["growth_rates"][:,index]
        test=JumpHMM.excess_growth_rates(raw[ticker].close)
        m=full[ticker]; μ=mean(train); σ=std(train)
        for enabled in [false,true]
            model=R.jump_model(m,enabled)
            weights=R.stationary_weights(model); moments=R.mixture_moments(model,weights)
            for x in 10.0 .^ range(0,4;length=81)
                push!(exact,(ticker=ticker,jumps=enabled,z=x,
                    right=R.mixture_sf(model,μ+x*σ,weights),
                    left=sum(weights[k]*cdf(TDist(e.ν),(μ-x*σ-e.μ)/e.σ) for (k,e) in enumerate(model.emissions)),
                    population_kurt=moments.kurt,population_variance=moments.variance))
            end
            for (window,obs,npaths) in [("training",train,cfg["single_asset_paths"]),
                                       ("holdout",test,cfg["single_asset_paths"]),
                                       ("long",Float64[],cfg["long_tail_paths"])]
                n=window=="long" ? cfg["long_tail_steps"] : length(obs)
                pools=Dict(k=>Float64[] for k in ["all","active","inactive","forced","ordinary"])
                kurts=Dict(k=>Float64[] for k in ["all","active","inactive"])
                acfs=Dict(k=>Float64[] for k in ["all","active","inactive"]); nactive=0; nforced=0
                for rep in 1:npaths
                    seed=30_000_000+index*100_000+rep+(enabled ? 5_000_000 : 0)+(window=="holdout" ? 10_000_000 : window=="long" ? 20_000_000 : 0)
                    p=JumpHMM.simulate(model,n;n_paths=1,seed=seed).paths[1]; x=p.observations
                    active=any(p.jumps); nactive+=active; nforced+=sum(p.jumps)
                    stratum=active ? "active" : "inactive"
                    append!(pools["all"],x);append!(pools[stratum],x)
                    append!(pools["forced"],x[p.jumps]);append!(pools["ordinary"],x[.!p.jumps])
                    κ=kurtosis(x); push!(kurts["all"],κ);push!(kurts[stratum],κ)
                    ae=window=="long" ? NaN : mean(abs.(R.acf25(x).-R.acf25(obs)))
                    push!(acfs["all"],ae);push!(acfs[stratum],ae)
                    push!(pathrows,(ticker=ticker,window=window,jumps=enabled,rep=rep,active=active,
                        forced_fraction=mean(p.jumps),kurt=κ,variance=var(x),acf_error=ae,
                        left_exceed=mean(x.<quantile(train,.01)),right_exceed=mean(x.>quantile(train,.99))))
                end
                for (stratum,x) in pools
                    isempty(x) && continue
                    z=(x.-μ)./σ
                    for side in [-1,1], threshold in [1.0,1.5,2.0,3.0,4.0,6.0,8.0,12.0,16.0]
                        push!(curves,(ticker=ticker,window=window,jumps=enabled,stratum=stratum,side=side,
                            threshold=threshold,probability=mean(side.*z.>threshold),n=length(x)))
                    end
                    for side in [-1,1], f in [.005,.01,.02,.05,.10]
                        positive=filter(>(0),side.*(x.-μ))
                        push!(hills,(ticker=ticker,window=window,jumps=enabled,stratum=stratum,side=side,
                            fraction=f,n=length(positive),alpha=R.hill(positive;frac=f,min_count=100)))
                    end
                    if haskey(kurts,stratum) && !isempty(kurts[stratum])
                        k=kurts[stratum]
                        push!(summary,(ticker=ticker,window=window,jumps=enabled,stratum=stratum,
                            n_paths=length(k),n_active=stratum=="inactive" ? 0 : nactive,n_forced=stratum=="inactive" ? 0 : nforced,
                            mean_kurt=mean(k),median_kurt=median(k),p10_kurt=quantile(k,.1),p90_kurt=quantile(k,.9),
                            pooled_kurt=kurtosis(x),mean_acf_error=mean(acfs[stratum])) )
                    end
                end
                @info "Single-asset progress" ticker enabled window seconds=round(time()-t0;digits=1)
            end
        end
    end
    CSV.write(joinpath(out,"single-paths.csv"),DataFrame(pathrows))
    CSV.write(joinpath(out,"single-summary.csv"),DataFrame(summary))
    CSV.write(joinpath(out,"single-tail-curves.csv"),DataFrame(curves))
    CSV.write(joinpath(out,"single-hill.csv"),DataFrame(hills))
    CSV.write(joinpath(out,"single-exact-tail.csv"),DataFrame(exact))
    # Preserve the original volume-weighted SPY analysis as a separate source.
    mm=hub["model_wj"]; old=DataFrame()
    for enabled in [false,true]
        model=R.jump_model(mm,enabled); w=R.stationary_weights(model); mo=R.mixture_moments(model,w)
        append!(old,DataFrame([(series="SPY_VWAP",jumps=enabled,nu=model.ν,population_kurt=mo.kurt,population_variance=mo.variance)]))
    end
    CSV.write(joinpath(out,"legacy-spy-vwap-moments.csv"),old)
end

single_asset()
