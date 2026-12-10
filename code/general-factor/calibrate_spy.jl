# Choose the episode trigger probability and mean duration using only pre-2025 SPY observations.
include("run.jl")

function calibrate_spy()
    BLAS.set_num_threads(1)
    dates, closes = jldopen(PRICES, "r") do f
        column = only(findall(==("SPY"), f["tickers"]))
        f["dates"], f["close"][:,column]
    end
    use = findall(d -> 2016 <= year(d) <= 2025, dates)
    returns = JumpHMM.excess_growth_rates(closes[use]; rf=0.0)
    years = year.(dates[use[2:end]])
    probabilities = [0.0001,0.0003,0.001,0.002,0.003,0.005,0.01,0.015,0.02,0.025,0.03,0.04,0.05,0.1,0.2,0.3,0.4,0.5,0.6,0.75,0.9,1.0]
    durations = [0.125,0.25,0.375,0.5,0.625,0.75,1.,1.25,1.5,2.,3.,5.,10.,20.,40.,60.,80.,100.,120.,160.,200.,250.,320.]
    grid = vcat([(0.,0.)], [(e,d) for e in probabilities for d in durations])
    function evaluate!(rows, grid, first_year, last_year; within_year=false, path_scores=nothing)
        start = findfirst(==(first_year),years) + Int(within_year)
        stop = findlast(==(last_year),years)
        prefix = findlast(<(first_year), years)
        m = build(MyJumpHiddenMarkovModel,(growth_rates=returns[1:prefix], number_of_states=100,
            ν=5., p_neg=.52, N_tail=5))
        for (epsilon,duration) in grid
            scores = episode_log_scores(m,view(returns,1:stop); ϵ=epsilon, λ=duration)
            push!(rows,(;first_year,last_year,training_days=prefix,days=stop-start+1,epsilon,duration,
                log_score=sum(view(scores,start:stop))))
        end
        isnothing(path_scores) && return
        for batch in 1:2
            seed = 5660 + 1000 * (first_year - 2019) + batch
            profiles = episode_acf_grid(m,view(returns,start:stop),grid; number_of_paths=100,seed)
            for profile in profiles, k in eachindex(profile.observed_acf)
                push!(path_scores,(;first_year,last_year,days=stop-start+1,profile.epsilon,profile.duration,
                    batch,seed,lag=k,observed=profile.observed_acf[k],simulated=profile.simulated_acf[k]))
            end
        end
    end
    rows = NamedTuple[]
    path_scores = NamedTuple[]
    for first_year in (2019,2021,2023)
        evaluate!(rows,grid,first_year,first_year+1; path_scores)
    end
    scores = DataFrame(rows)
    total = combine(groupby(scores,[:epsilon,:duration]),:log_score=>sum=>:log_score)
    sort!(total,[:log_score,:epsilon,:duration],rev=[true,false,false])
    density_winner = first(total)
    curves = DataFrame(path_scores)
    pooled = combine(groupby(curves,[:epsilon,:duration,:first_year,:lag]),:simulated=>mean=>:curve,
        :observed=>first=>:observed)
    pooled.error = abs.(pooled.curve .- pooled.observed)
    ordering = combine(groupby(pooled,[:epsilon,:duration]),:error=>mean=>:acf_error)
    sort!(ordering,[:acf_error,:epsilon,:duration])
    winner = first(ordering)
    CSV.write(joinpath(OUT,"spy-calibration-acf.csv"),curves)
    CSV.write(joinpath(OUT,"spy-density-selected.csv"),total[1:1,:])
    CSV.write(joinpath(OUT,"spy-calibration.csv"),scores)
    CSV.write(joinpath(OUT,"spy-selected.csv"),ordering[1:1,:])
    # The selection above is complete before the later-year comparison.
    later = NamedTuple[]
    later_curves = NamedTuple[]
    evaluate!(later,unique([(0.,0.),(1e-4,100.),(.001,100.),(winner.epsilon,winner.duration),(density_winner.epsilon,density_winner.duration)]),
        2025,2025; within_year=true,path_scores=later_curves)
    CSV.write(joinpath(OUT,"spy-calibration-acf-2025.csv"),DataFrame(later_curves))
    CSV.write(joinpath(OUT,"spy-calibration-2025.csv"), DataFrame(later))
    println(first(ordering,10))
end

if abspath(PROGRAM_FILE) == @__FILE__
    calibrate_spy()
end
