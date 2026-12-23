# Shared functions of the additional analyses for the review of 23 December 2026.
# Every script takes a mode, a work directory for checkpoints and the directory of the saved fits.
include("../../replay_seeds.jl")

const FOLDER = @__DIR__
const NEW = joinpath(FOLDER, "results")
const FITS = ARGS[3]
const LATER = ["2021", "2022", "2023", "2024", "2025", "2026"]
const LARGE_MOVE = 0.02 # absolute daily log change that counts as a large move
const FOLLOW_UP = 5 # trading days in which a second large move counts as a repeat

"""Prepare one generator with a chosen number of buffer slots, keeping every other fitted quantity."""
function prepare_memory(g, reversal; slots=g.N_buffer, filtered=true)

    # The buffer length changes only in a copy, so the saved fit is never edited.
    model = deepcopy(g)
    model.N_buffer = slots
    active = model.p_replay > 0
    warmup = active ? JumpHMM._warmup_count(slots, model.p_replay) : 0
    dropped = isnothing(reversal) ? 0 : JumpHMM._reversal_start_days(reversal)

    # The stationary law of a one-slot model is known, so the package starts from that law.
    start = Categorical(model.stationary)
    if active && slots == 1
        ordinary = deepcopy(model)
        ordinary.ϵ = 0.0
        start = Categorical(JumpHMM.replay_distribution(ordinary))
    end

    # Build one sampler for each row of the fitted transition matrix.
    rows = typeof(start)[]
    for s in 1:model.number_of_states
        push!(rows, Categorical(model.transition[s, :]))
    end
    return (; g=model, reversal, filtered, slots=active ? slots : 1, active, warmup, dropped,
        shift=JumpHMM._replay_shift(model), start, rows)
end

"""Draw one path without jump episodes in the order of random numbers used by JumpHMM.simulate."""
function draw_memory(d, days)

    # Jump episodes are off in every analysis that uses this function.
    g = d.g
    @assert g.ϵ == 0
    buffer = ones(Int, d.slots)
    oldest = 1
    s = rand(d.start)

    # With replay on, fill the buffer and discard the ordinary warm-up days.
    if d.active

        # Each slot starts with its own draw from the start law.
        for j in eachindex(buffer)
            buffer[j] = rand(d.start)
        end

        # With one slot, the stored state is the state of the preceding day.
        if d.slots == 1
            buffer[1] = s
        end

        # Replace the contents of the buffer several times before the first kept day.
        for _ in 1:d.warmup
            s = JumpHMM._ordinary_state(s, d.rows, buffer, g.p_replay, g.N_recall)
            oldest = JumpHMM._store_state!(buffer, oldest, s)
        end
        s = JumpHMM._ordinary_state(s, d.rows, buffer, g.p_replay, g.N_recall)
    end

    # Emit the first day, then every later day.
    x = Vector{Float64}(undef, days + d.dropped)
    oldest = JumpHMM._store_state!(buffer, oldest, s)
    x[1] = JumpHMM.sample_emission(g, s) - d.shift
    for t in 2:length(x)
        s = JumpHMM._ordinary_state(s, d.rows, buffer, g.p_replay, g.N_recall)
        oldest = JumpHMM._store_state!(buffer, oldest, s)
        x[t] = JumpHMM.sample_emission(g, s) - d.shift
    end

    # Return the shocks themselves when the reversal term is switched off after fitting.
    if isnothing(d.reversal)
        return x
    end
    if !d.filtered
        return x[d.dropped+1:end] .+ d.reversal.μ
    end
    return JumpHMM.add_reversal(d.reversal, x)[d.dropped+1:end]
end

"""Growth rates of the held stocks in one market drawn from a single seeded stream."""
function draw_holdings(f, draws, days, seed)

    # The stream restarts at the market seed for every variant.
    Random.seed!(seed)
    paths = Matrix{Float64}(undef, days, length(draws))
    for j in eachindex(draws)
        paths[:, j] = draw_memory(draws[j], days)
    end

    # The factor coordinates come first and the stock residuals follow.
    nf = length(f.factor_models)
    G, _ = combine_market(f, paths[:, 1:nf], paths[:, nf+1:end])
    return G
end

"""Largest fall of the cumulative log value from an earlier peak, in log percentage points."""
function largest_drawdown(daily)

    # Start from the value before the first day.
    value = peak = worst = 0.0
    for x in daily
        value += x
        peak = max(peak, value)
        worst = min(worst, value - peak)
    end
    return 100 * worst
end

"""Score one history of daily log changes. The argument `magnitude` is the observed autocorrelation of absolute changes."""
function history_scores(daily, magnitude)

    # Count large moves that have a complete follow-up period, and those followed by another large move.
    large = abs.(daily) .> LARGE_MOVE
    eligible = repeats = 0
    for t in 1:length(daily)-FOLLOW_UP
        if large[t]
            eligible += 1
            repeats += any(view(large, t+1:t+FOLLOW_UP))
        end
    end

    # Use complete, nonoverlapping blocks of 21 trading days for calm months and months of nearly equal moves.
    starts = 1:21:length(daily)-20
    calm = mean(100 * std(view(daily, t:t+20)) * sqrt(252) < 10 for t in starts)
    changes = holding_period_log_changes(daily)
    curve = lag_correlations(abs.(daily))
    return (; q05=quantile(changes, .05), volatility=100 * std(daily) * sqrt(252), kurt=kurtosis(daily),
        day01=100 * quantile(daily, .01), day05=100 * quantile(daily, .05), vr21=JumpHMM.variance_ratio(daily, 21),
        signed1=lag_correlations(daily)[1], magnitude1=curve[1], clustering=mean(abs.(curve .- magnitude)),
        days=length(daily), large=count(large), eligible, repeats, calm, equal=mean(size_variation(daily) .< .45),
        drawdown=largest_drawdown(daily))
end

"""Reduce the scores of many markets to one row of medians, means and pooled rates."""
function summarize_markets(scores, observed)

    # Pool the counts of large moves, because a calm market can contain none.
    column(name) = getproperty.(scores, name)
    q = column(:q05)
    eligible = sum(column(:eligible))
    return (; markets=length(scores), q05=median(q), lower=quantile(q, .1), upper=quantile(q, .9),
        below=mean(q .< observed.q05), volatility=median(column(:volatility)),
        pooled_volatility=sqrt(mean(abs2, column(:volatility))), kurt=mean(column(:kurt)),
        kurt_median=median(column(:kurt)), day01=median(column(:day01)), day05=median(column(:day05)), vr21=median(column(:vr21)),
        signed1=median(column(:signed1)), magnitude1=median(column(:magnitude1)), clustering=median(column(:clustering)),
        large=100 * sum(column(:large)) / sum(column(:days)), repeats=eligible == 0 ? NaN : 100 * sum(column(:repeats)) / eligible,
        calm=100 * mean(column(:calm)), equal=100 * mean(column(:equal)), drawdown=median(column(:drawdown)))
end

"""Score the same number of markets for one variant, optionally after permuting the dates of each market."""
function score_markets(f, draws, period; shuffle_dates=false, markets=PORTFOLIO_MARKETS)

    # The growth rates of the held stocks give the portfolio's daily log change.
    window, G, first_seed = period
    observed = basket_log_growth(G)
    magnitude = lag_correlations(abs.(observed))
    ordered = Vector{NamedTuple}(undef, markets)
    shuffled = Vector{NamedTuple}(undef, markets)
    Threads.@threads for r in 1:markets
        daily = basket_log_growth(draw_holdings(f, draws, size(G, 1), first_seed + r))
        ordered[r] = history_scores(daily, magnitude)

        # Moving whole dates keeps every daily cross-section, so permuting the portfolio's daily changes is equivalent.
        if shuffle_dates
            shuffled[r] = history_scores(shuffle(Xoshiro(first_seed + r), daily), magnitude)
        end
    end
    return (; ordered, shuffled, observed=history_scores(observed, magnitude))
end

"""Read the buffer length and replay probability of every search, keyed by fit, search and base seed."""
function saved_settings()

    # Positions follow the order of the factor coordinates and the held residuals.
    table = CSV.read(joinpath(OUT, "replay-seed-settings.csv"), DataFrame; types=Dict(:fit => String))
    settings = Dict{Tuple{String,String,Int},Vector{Tuple{Int,Float64}}}()
    for d in groupby(table, [:fit, :search, :base])
        d = sort(d, :position)
        @assert d.position == 1:60
        settings[(d.fit[1], d.search[1], d.base[1])] = collect(zip(d.n, Float64.(d.p)))
    end
    return settings
end

"""Copy one search's settings into the generators of a fit."""
function apply_choice!(generators, choice)
    for (g, (n, p)) in zip(generators, choice)
        g.N_buffer = n
        g.p_replay = p
        g.ϵ = 0.0 # no jump episodes
    end
end
