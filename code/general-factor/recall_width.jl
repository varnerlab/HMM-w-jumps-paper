# Choose the recall error for imperfect recall: compare how far a replayed day can land from the stored state.
# The fit uses the 2016-2024 SPY growth rates, without the reversal term or jump episodes.
# Run with: julia --project=. -t auto recall_width.jl
include("replay_common.jl")

const WIDTHS = [0, 3, 5, 8, 12] # largest step, in states, from the stored state (0 is perfect recall)
const FIRST_SEED = 88001 # the seeds of the SPY paths in replay_single.jl

function score_width(ordinary, g, width)

    # Choose the buffer length and replay probability again for each width, as in the other replay searches.
    model = deepcopy(ordinary)
    model.N_recall = width
    model = JumpHMM.tune_replay(model, g; seed=5660)
    reference = score_reference(g)
    rows = Vector{NamedTuple}(undef, SINGLE_ASSET_PATHS)
    for r in 1:SINGLE_ASSET_PATHS
        Random.seed!(FIRST_SEED + r - 1) # path 1 uses FIRST_SEED
        x = JumpHMM._generator_path(model, nothing, length(g)).growth_rates
        rows[r] = (; error=score(x, reference).acf, magnitude5=lag_curve(x)[5], equal_months=holding_scores(x ./ 252).equal_months)
    end
    return (; width, buffer=model.N_buffer, probability=model.p_replay, equal_months=100 * mean(r.equal_months for r in rows),
        clustering_error=median(r.error for r in rows), lag5=median(r.magnitude5 for r in rows))
end

g = panel(save_roster=false).market
ordinary = JumpHMM.build(MyJumpHiddenMarkovModel, (; growth_rates=g, number_of_states=100, ν=5.0, ϵ=0.0, λ=100.0))
table = DataFrame([score_width(ordinary, g, width) for width in WIDTHS])
CSV.write(joinpath(@__DIR__, "results", "recall-width.csv"), table)
println(table)
