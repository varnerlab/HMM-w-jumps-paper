# Estimate the SPY clustering/tail trade-off using every path generated at each setting.
include("validation.jl")
using ParetoEnsembles

const TAIL_FRACTION = 0.10
const BATCH_SIZE = 100
const GRID_EPSILON = [0.00001, 0.00003, 0.0001, 0.0003, 0.001, 0.003, 0.01, 0.025]
const GRID_DURATION = [5., 15., 40., 70., 100., 130., 160., 220.]
const ACFLAGS = 25

function evaluate_candidate(model, g, epsilon, duration, seeds)
    batches = map(seeds) do seed
        episode_fit_score(model, g; ϵ=epsilon, λ=duration, lag_count=ACFLAGS, seed,
            number_of_paths=BATCH_SIZE, condition_on_episode=false)
    end
    curve = mean(b.simulated_acf for b in batches)
    excess = mean(b.mean_excess for b in batches)
    obs = first(batches)
    return (; epsilon, duration, paths=length(seeds)*BATCH_SIZE,
        clustering=mean(abs.(curve .- obs.observed_acf)), tail=abs(excess-obs.observed_excess),
        excess, lag5=curve[5], lag25=curve[25],
        (Symbol("rho",k)=>curve[k] for k in eachindex(curve))...)
end

function nondominated(rows)
    # Both errors are minimized. Equal objective vectors have the same rank.
    return [r for r in rows if !any(s.clustering <= r.clustering && s.tail <= r.tail &&
        (s.clustering < r.clustering || s.tail < r.tail) for s in rows)]
end

function choose(rows, tolerance)
    feasible = filter(r -> r.tail <= tolerance, rows)
    isempty(feasible) && return nothing
    return first(sort(feasible; by=r -> (r.clustering,r.tail,r.epsilon,r.duration)))
end

function calibrate(model, g)
    tolerance = TAIL_FRACTION * abs(kurtosis(g))
    candidates = Dict{Tuple{Float64,Float64},NamedTuple}()
    function screen(e,d,source)
        e, d = round(e;sigdigits=10), round(d;sigdigits=10)
        return get!(candidates,(e,d)) do
            (; source, evaluate_candidate(model,g,e,d,[61001])...)
        end
    end
    screen(0.,0.,"Ordinary")
    for e in GRID_EPSILON, d in GRID_DURATION
        screen(e,d,"Grid")
    end
    grid = collect(values(candidates))
    starts = [argmin(s -> s.clustering, grid), argmin(s -> s.tail,grid), choose(grid,tolerance)]
    for (chain,start) in enumerate(starts)
        rng = Xoshiro(73000+chain)
        x0 = isnothing(start) || start.epsilon == 0 ? [-3.5,80.] : [log10(start.epsilon),start.duration]
        function objective(x)
            row = screen(clamp(10.0^x[1],extrema(GRID_EPSILON)...),x[2],"POETs")
            return [row.clustering,row.tail]
        end
        neighbor(x) = [clamp(x[1]+0.30*randn(rng),log10.(extrema(GRID_EPSILON))...),
                       clamp(x[2]+24*randn(rng),extrema(GRID_DURATION)...)]
        estimate_ensemble(objective,neighbor,(r,t)->exp(-last(r)/t),t->0.65*t,x0;
            maximum_number_of_iterations=6,temperature_min=0.12,rng,show_trace=false)
    end
    screened = sort(collect(values(candidates));by=r -> (r.epsilon,r.duration))
    CSV.write(joinpath(OUT,"spy-pareto-search.csv"),DataFrame(screened))
    # Re-evaluate every proposal, including those discarded by the annealer.
    confirmed = map(screened) do r
        (; r.source, evaluate_candidate(model,g,r.epsilon,r.duration,62001:62004)...)
    end
    front = nondominated(confirmed)
    selected = choose(front,tolerance)
    CSV.write(joinpath(OUT,"spy-pareto-confirmation.csv"),DataFrame([
        (;r...,front=r in front,selected=r==selected,tolerance) for r in confirmed]))
    isnothing(selected) && error("No tested setting meets the training tail tolerance of $tolerance")
    # The selected setting is frozen here. Independent batches assess the selection.
    gridwinner = choose(filter(r -> r.source!="POETs",confirmed),tolerance)
    audit = unique([front; filter(r -> r.epsilon == 0,confirmed);
        isnothing(gridwinner) ? eltype(front)[] : [gridwinner]])
    audit_rows = NamedTuple[]
    for r in audit
        for batch in 1:10
            push!(audit_rows,(;r.source,batch,selected=r==selected,
                evaluate_candidate(model,g,r.epsilon,r.duration,[63000+batch])...))
        end
    end
    CSV.write(joinpath(OUT,"spy-pareto-audit.csv"),DataFrame(audit_rows))
    return selected
end

function evaluate_windows(model, dates, prices, setting)
    temporal = NamedTuple[]
    rows = NamedTuple[]
    for (window,idx) in [("Training",findall(d->2016<=year(d)<=2024,dates)),
                         ("2025",findall(d->year(d)==2025,dates)),("2026",findall(d->year(d)==2026,dates))]
        g = excess_growth_rates(prices[idx];rf=0.0)
        ref = score_reference(g)
        function record(label,e,d,seed,candidate,forced,x)
            record_autocorrelations!(temporal, window, label, seed, "SPY", x)
            curve = lag_curve(x)
            push!(rows,(;window,first_close=first(dates[idx]),last_close=last(dates[idx]),days=length(x),
                model=label,epsilon=e,duration=d,seed,candidate,forced,score(x,ref)...,
                volatility=100*std(x)/sqrt(252),q01=quantile(x,.01),abs1=curve[1],lag5=curve[5],lag25=curve[25],
                (Symbol("rho",k)=>curve[k] for k in eachindex(curve))...))
        end
        record("Observed",0.,0.,0,0,0,g)
        trial = deepcopy(model)
        for label in ["Ordinary","Unconditional","Episode"]
            trial.ϵ,trial.λ = label=="Ordinary" ? (0.,0.) : (setting.epsilon,setting.duration)
            if label=="Unconditional"
                for i in 1:SINGLE_ASSET_PATHS
                    seed = 88000+i
                    draw = simulate(trial,length(g);number_of_paths=1,seed)
                    record(label,trial.ϵ,trial.λ,seed,i,count(draw.episodes),vec(draw.growth_rates))
                end
            elseif label=="Ordinary" || (trial.ϵ>0 && trial.λ>0)
                single_asset_paths(trial,length(g);first_seed=91001,require_episode=label=="Episode") do draw, info
                    record(label,trial.ϵ,trial.λ,info.seed,info.candidate,info.forced_days,vec(draw.growth_rates))
                end
            end
        end
    end
    CSV.write(joinpath(OUT,"spy-pareto-paths.csv"),DataFrame(rows))
    CSV.write(joinpath(OUT,"single-spy-acf.csv.gz"), DataFrame(temporal); compress=true)
end

function run_pareto()
    BLAS.set_num_threads(1)
    dates,prices = jldopen(PRICES,"r") do f
        idx = only(findall(==("SPY"),f["tickers"]))
        f["dates"], f["close"][:,idx]
    end
    train = findall(d->2016<=year(d)<=2024,dates)
    g = excess_growth_rates(prices[train];rf=0.0)
    model = build(MyJumpHiddenMarkovModel,(growth_rates=g,number_of_states=100,ν=5.,N_tail=5,p_neg=.52))
    setting = calibrate(model,g)
    evaluate_windows(model,dates,prices,setting)
    @info "Frozen SPY setting" setting
end

if abspath(PROGRAM_FILE) == @__FILE__
    run_pareto()
end
