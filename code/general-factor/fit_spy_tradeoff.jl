# Reproduce the L13a joint loss on the training growth rates, then freeze the fit.
include("validation.jl")

function fit_spy(training)
    model = build(MyJumpHiddenMarkovModel, (growth_rates=training, number_of_states=100,
        ν=5.0, N_tail=5, p_neg=0.52))
    probabilities = range(1e-4, 5e-3; length=6)
    durations = range(10.0, 160.0; length=6)
    seed = 5660
    tuned = JumpHMM.tune(model, training; ϵ_range=probabilities, λ_range=durations,
        number_of_paths=100, acf_lags=25, w_κ=0.20, seed)
    lags = collect(1:25)
    target_acf = autocor(abs.(training), lags)
    target_kurt = kurtosis(training)
    # Replay the identical candidate draws to record both components and the denominator of each score.
    Random.seed!(seed)
    grid = NamedTuple[]
    trial = deepcopy(model)
    for e in probabilities, d in durations
        trial.ϵ, trial.λ = e, d
        batch = simulate(trial, length(training); number_of_paths=100)
        accepted = findall(vec(any(batch.episodes; dims=1)))
        clustering = Float64[]
        tails = Float64[]
        excess = Float64[]
        for j in accepted
            g = view(batch.growth_rates,:,j)
            push!(clustering, sum(abs2, autocor(abs.(g),lags) .- target_acf))
            k = kurtosis(g)
            push!(excess,k)
            push!(tails, (k-target_kurt)^2)
        end
        acf_loss, tail_mse = isempty(accepted) ? (Inf,Inf) : (mean(clustering),mean(tails))
        push!(grid,(;epsilon=e,duration=d,candidates=100,scored=length(accepted),acf_loss,tail_mse,
            joint_loss=acf_loss + .20*tail_mse, mean_excess=isempty(excess) ? NaN : mean(excess)))
    end
    ranking = sort(DataFrame(grid), [:joint_loss,:epsilon,:duration])
    firstrow = first(ranking)
    @assert (firstrow.epsilon,firstrow.duration) == (tuned.ϵ,tuned.λ) && isfinite(firstrow.joint_loss)
    CSV.write(joinpath(OUT,"spy-tuning-grid.csv"),ranking)
    CSV.write(joinpath(OUT,"spy-tuning-setting.csv"),ranking[1:1,:])
    # Independent sensitivity run with the same number of realized episodes per candidate.
    fixed_count = NamedTuple[]
    for e in probabilities, d in durations
        trial.ϵ, trial.λ = e, d
        components = NamedTuple[]
        attempted = single_asset_paths(trial,length(training);first_seed=30001,require_episode=true) do path, sample
            x = vec(path.growth_rates)
            curve = autocor(abs.(x),lags)
            k = kurtosis(x)
            push!(components,(;acf_loss=sum(abs2,curve .- target_acf),tail_mse=(k-target_kurt)^2,
                excess=k,lag5=curve[5],lag25=curve[25]))
        end
        sample = DataFrame(components)
        a,t = mean(sample.acf_loss),mean(sample.tail_mse)
        push!(fixed_count,(;epsilon=e,duration=d,candidates=attempted,scored=nrow(sample),acf_loss=a,tail_mse=t,
            joint_loss=a+.20*t,mean_excess=mean(sample.excess),lag5=mean(sample.lag5),lag25=mean(sample.lag25)))
    end
    CSV.write(joinpath(OUT,"spy-tuning-fixed-count.csv"),sort(DataFrame(fixed_count),:joint_loss))
    return tuned
end

function tradeoff()
    BLAS.set_num_threads(1)
    dates, prices = jldopen(PRICES,"r") do f
        idx = only(findall(==("SPY"),f["tickers"]))
        f["dates"], f["close"][:,idx]
    end
    training_dates = findall(d -> 2016 <= year(d) <= 2024, dates)
    training = excess_growth_rates(prices[training_dates];rf=0.0)
    tuned = fit_spy(training)
    rows = NamedTuple[]
    for (window,idx) in [("Training",training_dates),("2025",findall(d -> year(d)==2025, dates)),
                          ("2026",findall(d -> year(d)==2026, dates))]
        g = excess_growth_rates(prices[idx];rf=0.0)
        target = (sorted=sort(g),curve=lag_curve(g))
        function record!(name,e,d,seed,candidate,forced,x)
            push!(rows,(;window,first_close=first(dates[idx]),last_close=last(dates[idx]),days=length(g),
                model=name,epsilon=e,duration=d,seed,candidate,forced,score(x,target)...,
                volatility=100*std(x)/sqrt(252),q01=quantile(x,.01),abs1=first(lag_curve(x)),
                lag5=autocor(abs.(x),[5])[1],lag25=autocor(abs.(x),[25])[1]))
        end
        record!("Observed",0.,0.,0,0,0,g)
        for (label,e,d) in [("Ordinary",0.,0.),("Tuned",tuned.ϵ,tuned.λ)]
            trial = deepcopy(tuned)
            trial.ϵ, trial.λ = e,d
            single_asset_paths(trial,length(g);first_seed=15661,require_episode=e>0) do path,sample
                record!(label,e,d,sample.seed,sample.candidate,sample.forced_days,vec(path.growth_rates))
            end
        end
    end
    CSV.write(joinpath(OUT,"spy-tuned-paths.csv"),DataFrame(rows))
    @info "Training fit" tuned.ϵ tuned.λ
end

if abspath(PROGRAM_FILE) == @__FILE__
    tradeoff()
end
