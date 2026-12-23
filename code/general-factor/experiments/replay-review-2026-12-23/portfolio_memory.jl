# Compare the fitted buffer lengths with one slot and with shuffled dates, for the 44-stock portfolio.
# Reversal and jump episodes are off. The one-day law of every variant with the same replay probabilities is the same.
# Run from code/general-factor, once per fit (2021 to 2025, or fixed):
# julia --project=. -t 4 experiments/replay-review-2026-12-23/portfolio_memory.jl run WORK FITS FIT
# The "independent" mode draws every day separately from the one-day law, which removes all memory:
# julia --project=. -t 4 experiments/replay-review-2026-12-23/portfolio_memory.jl independent WORK FITS FIT
include("common.jl")

const FIT = ARGS[4]
const LENGTHS = (1, 5, 10, 21, 42, 63, 126) # common buffer lengths, one slot first
const LENGTH_BASES = 5660:10:5750 # every tenth search, fixed before any result was seen

"""Prepare every series of a fit, with the fitted buffer lengths or one common length."""
function prepare_all(input; slots=nothing)
    draws = NamedTuple[]
    for g in input.generators
        push!(draws, prepare_memory(g, nothing; slots=isnothing(slots) ? g.N_buffer : slots))
    end
    return draws
end

"""Score one variant in every period and store one summary row for each order of the dates."""
function record_variant!(rows, input, draws, w, base, variant)
    for period in w.periods
        s = score_markets(input.held, draws, period; shuffle_dates=true)

        # The shuffled rows keep each day's portfolio change and lose the order of the days.
        for (order, scores) in (("simulated", s.ordered), ("shuffled", s.shuffled))
            push!(rows, (; fit=FIT, window=period[1], base, variant, order, summarize_markets(scores, s.observed)...))
        end
    end
end

"""Compare the first search with the saved markets of the original study."""
function check_original(rows)

    # The original file holds one fifth percentile for each of the 1,000 markets.
    original = CSV.read(joinpath(OUT, "generator-study-portfolio-$FIT.csv"), DataFrame;
        types=Dict(:window => String, :fit => String))
    for row in rows
        row.base == first(REPLAY_SEARCHES) && row.variant == "fitted" && row.order == "simulated" || continue
        keep = (original.model .== "Replay") .& .!original.reversal .& (original.window .== row.window)
        @assert count(keep) == PORTFOLIO_MARKETS
        @assert abs(median(original.q05[keep]) - row.q05) < 1e-10
        println("Verified ", FIT, " ", row.window, " against the original study: ", row.q05)
    end
end

const REPLAY_SEARCHES = 5660:5759

"""Prepare generators whose days are independent draws from the one-day law of the fitted model."""
function prepare_independent(input)
    draws = NamedTuple[]
    for g in input.generators

        # The law follows from the transitions and the replay probability. The mean shift stays the same.
        d = prepare_memory(g, nothing)
        law = g.stationary
        if g.p_replay > 0
            law = JumpHMM.replay_distribution(g)
        end
        d.g.p_replay = 0.0 # the copy inside d, so that no day is replayed
        start = Categorical(law)
        push!(draws, merge(d, (; active=false, slots=1, warmup=0, start, rows=fill(start, g.number_of_states))))
    end
    return draws
end

"""Score independent days under the law without replay and under the law of each search."""
function independent_days()
    BLAS.set_num_threads(1)
    w = study_window(panel(save_roster=false), FIT)
    input = search_inputs(FITS, FIT, "replay", w.selected)
    settings = saved_settings()
    rows = NamedTuple[]
    apply_choice!(input.generators, fill((10, 0.0), 60))
    record_variant!(rows, input, prepare_independent(input), w, 0, "independent, no replay")
    for base in REPLAY_SEARCHES
        apply_choice!(input.generators, settings[(FIT, "replay", base)])
        record_variant!(rows, input, prepare_independent(input), w, base, "independent, replay")
    end
    CSV.write(joinpath(WORK, "portfolio-independent-$FIT.csv"), DataFrame(rows))
end

"""Run every variant of one fit."""
function portfolio_memory()
    BLAS.set_num_threads(1)
    w = study_window(panel(save_roster=false), FIT)
    input = search_inputs(FITS, FIT, "replay", w.selected)
    settings = saved_settings()
    rows = NamedTuple[]

    # Without replay, the search has no effect, so one row covers every search.
    apply_choice!(input.generators, fill((10, 0.0), 60))
    record_variant!(rows, input, prepare_all(input), w, 0, "no replay")

    # Change only the number of slots within each search.
    for base in REPLAY_SEARCHES
        apply_choice!(input.generators, settings[(FIT, "replay", base)])
        record_variant!(rows, input, prepare_all(input), w, base, "fitted")
        record_variant!(rows, input, prepare_all(input; slots=1), w, base, "one slot")
        base == first(REPLAY_SEARCHES) && check_original(rows)

        # Give every series the same buffer length for a subset of the searches.
        if base in LENGTH_BASES
            for slots in LENGTHS[2:end]
                record_variant!(rows, input, prepare_all(input; slots), w, base, "common $slots")
            end
        end
    end
    CSV.write(joinpath(WORK, "portfolio-memory-$FIT.csv"), DataFrame(rows))
end

if ARGS[1] == "independent"
    independent_days()
else
    portfolio_memory()
end
