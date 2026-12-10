# Plot the paper's SPY training paths with the L13a plotting cells.
using CSV, DataFrames, Dates, JLD2, Statistics, StatsPlots
using StatsBase: kurtosis
import JumpHMM, StatsBase
include("single_asset_paths.jl")

function lecture_paths(model, g, group)
    paths = zeros(length(g), SINGLE_ASSET_PATHS)
    flags = falses(size(paths))
    records = NamedTuple[]
    single_asset_paths(model,length(g); first_seed=91001, require_episode=model.ϵ>0) do draw, record
        y = vec(draw.growth_rates)
        paths[:,record.replicate] = y
        flags[:,record.replicate] = vec(draw.episodes)
        acf = StatsBase.autocor(abs.(y),[1,5,25])
        push!(records,(;group, record..., lag1=acf[1],lag5=acf[2],lag25=acf[3],
                      excess_kurtosis=StatsBase.kurtosis(y),sd_ratio=std(y)/std(g)))
    end
    return paths, flags, DataFrame(records)
end

data_directory = get(ENV, "JUMPHMM_PRICE_DATA",
    normpath(joinpath(@__DIR__, "../../..", "CHEME-4660-5660-Practicum-Fall-2026", "data")))
out = joinpath(@__DIR__, "results")
dates, prices = jldopen(joinpath(data_directory, "prices.jld2"), "r") do file
    dates = file["dates"]
    train = findall(day -> 2016 <= year(day) <= 2024, dates)
    spy = only(findall(==("SPY"), file["tickers"]))
    dates[train], file["close"][train, spy]
end
g = JumpHMM.excess_growth_rates(prices; rf=0.0, Δt=1/252)
number_of_paths = SINGLE_ASSET_PATHS
number_of_days = length(g)
number_of_lags = 252
@assert (first(dates), last(dates), number_of_days) == (Date(2016,1,4), Date(2024,12,31), 2263)
scores = CSV.read(joinpath(out, "spy-pareto-confirmation.csv"), DataFrame)
setting = only(eachrow(scores[scores.selected, :]))
model = JumpHMM.build(JumpHMM.MyJumpHiddenMarkovModel, (growth_rates=g, number_of_states=100,
    ν=5.0, ϵ=0.0, λ=setting.duration, N_tail=5, p_neg=0.52))
paths_nojump, _, ordinary = lecture_paths(model, g, "Ordinary")
model.ϵ, model.λ = setting.epsilon, setting.duration
paths_jump, jump_flags, episodes = lecture_paths(model, g, "Paths with an episode")
has_episode = vec(any(jump_flags; dims=1))

# Confirm that the plotted draws reproduce the training groups in Table S3, path by path.
reference = CSV.read(joinpath(out, "spy-pareto-paths.csv"), DataFrame)
for (label, sample) in [("Ordinary", ordinary), ("Episode", episodes)]
    rows = reference[(reference.window .== "Training") .& (reference.model .== label), :]
    @assert sample.seed == rows.seed && sample.candidate == rows.candidate
    @assert sample.forced_days == rows.forced && sample.excess_kurtosis ≈ rows.kurt
end
model.ϵ = 10 * setting.epsilon
paths_study, episodes_study, frequent = lecture_paths(model, g, "Frequent episodes")
@assert all(has_episode) && all(any(episodes_study; dims=1))
records = vcat(ordinary,episodes,frequent)
CSV.write(joinpath(out,"lecture-spy-paths.csv"),records)
metrics = [:lag1,:lag5,:lag25,:excess_kurtosis,:sd_ratio]
summary_rows = combine(groupby(records,:group),metrics .=> mean .=> metrics)
acf_real = StatsBase.autocor(abs.(g),[1,5,25])
pushfirst!(summary_rows,("Observed",acf_real...,StatsBase.kurtosis(g),1.0))
CSV.write(joinpath(out,"lecture-spy.csv"),summary_rows)

# The course plotting cells use the arrays above and write SVGs for vector PDF export.
include(ARGS[1])
