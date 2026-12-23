# Follow the states of the 100 SPY training paths in Figure 3 to see what the buffer holds in months of nearly equal moves.
# Run from code/general-factor: julia --project=. experiments/replay-review-2026-12-23/buffer_contents.jl run WORK FITS
include("common.jl")
include("../../replay_single.jl")

const PATHS = 100
const SEED = 88001 # the first path seed of the original SPY study
const CUT = 0.45 # standard deviation of the 21 absolute growth rates over their mean
const LEVELS = 0.20:0.02:2.0 # levels of the same ratio for the figure

"""Ratio of the standard deviation of the absolute growth rates to their mean, for each complete 21-day block."""
function dispersion(x)
    return [std(abs.(view(x, t:t+20))) / mean(abs.(view(x, t:t+20))) for t in 1:21:length(x)-20]
end

"""Number of the first lag at which an autocorrelation lies inside the white-noise bounds."""
function first_inside(curve, days)
    k = findfirst(r -> abs(r) < 1.96 / sqrt(days), curve)
    return isnothing(k) ? length(curve) + 1 : k
end

"""Autocorrelation of the absolute growth rates with the mean and squared deviations of the full series."""
function full_curve(x, lags)
    y = abs.(x) .- mean(abs.(x))
    return [sum(view(y, 1:length(y)-k) .* view(y, k+1:length(y))) / sum(abs2, y) for k in 1:lags]
end

"""Record the buffer contents of one path and return its growth rates."""
function trace_path!(rows, f, days, r)
    model, reversal = f.replay_reversal, f.reversal
    dropped = JumpHMM._reversal_start_days(reversal)
    n = model.N_buffer

    # Return the states as well as the shocks, then apply the reversal term as in the original study.
    draw = JumpHMM.simulate(model, days + dropped; number_of_paths=1, seed=SEED + r - 1)
    x = JumpHMM.add_reversal(reversal, draw.growth_rates[:, 1])[dropped+1:end]
    s = draw.states[:, 1]

    # Two mirror states form one pair, numbered by the distance from the nearer end of the distribution.
    pairs = min.(s, model.number_of_states + 1 .- s)
    ratio = dispersion(x)
    for (b, t) in enumerate(1:21:days-20)
        distinct, largest = Float64[], Float64[]

        # The buffer of a day holds the states of the preceding ten days.
        for u in t:t+20
            held = view(pairs, dropped+u-n:dropped+u-1)
            push!(distinct, length(unique(held)))
            push!(largest, maximum(count(==(k), held) for k in held) / n)
        end
        push!(rows, (; path=r, block=b, ratio=ratio[b], flagged=ratio[b] < CUT, volatility=100 * std(view(x, t:t+20)) / sqrt(252),
            distinct=mean(distinct), largest_share=100 * mean(largest)))
    end
    return x
end

"""Run the checks and save the tables of the two figures."""
function buffer_contents()
    BLAS.set_num_threads(1)
    g = first(single_series(panel(save_roster=false)))[2]
    f = first(load(joinpath(FITS, "single-fits.jld2"), "fits"))
    days = length(g)
    rows = NamedTuple[]
    replay = [trace_path!(rows, f, days, r) for r in 1:PATHS]
    blocks = DataFrame(rows)

    # The paths must equal those of the original study.
    saved = CSV.read(joinpath(OUT, "replay-single-paths.csv"), DataFrame; types=Dict(:window => String))
    saved = sort(saved[(saved.ticker .== "SPY") .& (saved.window .== "Training") .& (saved.model .== "Replay and reversal"), :], :seed)
    @assert maximum(abs.(saved.kurt .- kurtosis.(replay))) < 1e-8
    @assert maximum(abs.(saved.equal_months .- [mean(blocks.flagged[blocks.path .== r]) for r in 1:PATHS])) < 1e-10
    CSV.write(joinpath(NEW, "spy-buffer-contents.csv"), blocks)

    # Share of blocks below each level of the ratio, with the pointwise 5th and 95th percentiles over paths.
    ordinary = [vec(JumpHMM.simulate(f.ordinary, days; number_of_paths=1, seed=SEED + r - 1).growth_rates) for r in 1:PATHS]
    observed = dispersion(g)
    levels = NamedTuple[]
    for (model, paths) in [("Ordinary", ordinary), ("Replay and reversal", replay)]
        ratios = dispersion.(paths)
        for x in LEVELS
            y = [mean(q .< x) for q in ratios]
            push!(levels, (; model, x, observed=mean(observed .< x), center=mean(y), low=quantile(y, .05), high=quantile(y, .95)))
        end
    end
    CSV.write(joinpath(NEW, "spy-dispersion.csv"), DataFrame(levels))

    # First lag inside the white-noise bounds, for each path and for SPY.
    crossings = [(; model="Observed", path=0, lag=first_inside(full_curve(g, 252), days))]
    for (model, paths) in [("Ordinary", ordinary), ("Replay and reversal", replay)], (r, x) in enumerate(paths)
        push!(crossings, (; model, path=r, lag=first_inside(full_curve(x, 252), days)))
    end
    CSV.write(joinpath(NEW, "spy-first-crossings.csv"), DataFrame(crossings))

    # Two example paths: the lower median and the largest number of flagged blocks, with ties going to the first path.
    counts = [count(blocks.flagged[blocks.path .== r]) for r in 1:PATHS]
    typical = findfirst(==(sort(counts)[PATHS÷2]), counts)
    most = argmax(counts)
    examples = NamedTuple[]
    for (name, r) in (("median", typical), ("most", most)), t in 1:days
        push!(examples, (; example=name, path=r, flagged_blocks=counts[r], day=t, growth_rate=replay[r][t]))
    end
    CSV.write(joinpath(NEW, "spy-block-examples.csv"), DataFrame(examples))
    println("Paths match the original study. Examples: ", (typical, counts[typical]), " ", (most, counts[most]))
end

buffer_contents()
