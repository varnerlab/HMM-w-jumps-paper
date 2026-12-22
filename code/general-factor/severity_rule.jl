# Simulate SPY with the severity rule, in which one draw per episode sets how volatile the episode is.
using Random
using JumpHMM.Distributions: Categorical, Normal, Poisson, TDist, cdf, logccdf

const VOLATILITY_DAYS = 21

# Trigger probability that gives the requested long-run share of episode days.
function severity_trigger(share, duration)
    return share / ((1 - share) * duration + share * (1 - exp(-duration)))
end

# Estimate the thresholds, sign probabilities and move sizes from the training growth rates.
function fit_severity_rule(g)
    closes = VOLATILITY_DAYS:(length(g)-1)
    recent = [mean(abs, view(g, t-VOLATILITY_DAYS+1:t)) for t in closes]
    volatile_cutoff = quantile(recent, 0.80)
    volatile = recent .>= volatile_cutoff
    previous = g[closes]
    following = g[closes .+ 1]

    # Probability of a loss after a volatile close, given a loss (1) or no loss (2) on the preceding day.
    loss_probability = zeros(2)
    loss_probability[1] = mean(following[volatile .& (previous .< 0)] .< 0)
    loss_probability[2] = mean(following[volatile .& (previous .>= 0)] .< 0)

    # Column 1 holds losses and column 2 holds gains. Row 1 follows quieter closes and row 2 volatile closes.
    threshold = zeros(2)
    ordinary_sizes = Matrix{Vector{Float64}}(undef, 2, 2)
    mean_excess = zeros(2, 2)
    for side in 1:2
        direction = side == 1 ? -1.0 : 1.0
        magnitudes = direction .* g
        threshold[side] = quantile(magnitudes[magnitudes .> 0], 0.95)
        moves = direction .* following
        for group in 1:2
            days = group == 1 ? .!volatile : volatile
            below = moves[days .& (0 .< moves .< threshold[side])]
            above = moves[days .& (moves .> threshold[side])]
            # A short history can leave a group empty. Use quiet and volatile days together in that case.
            if isempty(below)
                below = moves[0 .< moves .< threshold[side]]
            end
            if isempty(above)
                above = moves[moves .> threshold[side]]
            end
            @assert !isempty(below) && !isempty(above)
            push!(below, threshold[side])
            ordinary_sizes[group, side] = sort(below)
            mean_excess[group, side] = mean(above) - threshold[side]
        end
    end
    return (; volatile_cutoff, loss_probability, threshold, ordinary_sizes, mean_excess)
end

# Interpolate between the sorted observations at the requested probability.
function interpolated_size(sizes, probability)
    position = 1 + probability * (length(sizes) - 1)
    i = floor(Int, position)
    upper = min(i + 1, length(sizes))
    return sizes[i] + (position - i) * (sizes[upper] - sizes[i])
end

# Draw one path. The settings give epsilon, duration, extreme_probability and the three severity weights.
function severity_path(model, rule, settings, days, seed)
    clock = Xoshiro(seed)
    moves = Xoshiro(seed + 10_000_000)
    size_draws = Xoshiro(seed + 20_000_000)
    extreme_draws = Xoshiro(seed + 40_000_000)
    student = TDist(model.ν)
    transitions = [Categorical(model.transition[s, :]) for s in 1:model.number_of_states]
    extreme_score = quantile(Normal(), 1 - settings.extreme_probability)

    g = zeros(days)
    episodes = falses(days)
    state = rand(moves, Categorical(model.stationary))
    g[1] = model.emission_μ[state] + model.emission_σ[state] * rand(moves, student)
    remaining = 0
    severity = 0.0
    for t in 2:days
        onset = false
        if remaining == 0 && rand(clock) < settings.epsilon
            remaining = rand(clock, Poisson(settings.duration))
            onset = remaining > 0
        end
        if onset
            # The first day uses the same tail draw as the forced-tail rule.
            k = rand(moves, 1:model.N_tail)
            if rand(moves) < model.p_neg
                state = k
            else
                state = model.number_of_states + 1 - k
            end
            g[t] = model.emission_μ[state] + model.emission_σ[state] * rand(moves, student)
            severity = randn(size_draws)
        elseif remaining > 0
            size_score = sqrt(settings.size_weight) * severity + sqrt(1 - settings.size_weight) * randn(size_draws)
            previous = g[t-1] < 0 ? 1 : 2
            side = rand(moves) < rule.loss_probability[previous] ? 1 : 2
            excess_draw = randexp(moves)
            recent = mean(abs, view(g, max(1, t-VOLATILITY_DAYS):t-1))
            group = recent < rule.volatile_cutoff ? 1 : 2
            score = sqrt(settings.extreme_weight) * severity + sqrt(1 - settings.extreme_weight) * randn(extreme_draws)
            if score <= extreme_score
                magnitude = interpolated_size(rule.ordinary_sizes[group, side], cdf(Normal(), size_score))
            else
                # Convert the exponential draw to a normal score, add the severity and convert back.
                probability = clamp(-expm1(-excess_draw), eps(), 1 - eps())
                excess_score = sqrt(settings.excess_weight) * severity +
                    sqrt(1 - settings.excess_weight) * quantile(Normal(), probability)
                magnitude = rule.threshold[side] - rule.mean_excess[group, side] * logccdf(Normal(), excess_score)
            end
            g[t] = side == 1 ? -magnitude : magnitude
            state = searchsortedlast(model.boundaries, g[t])
        else
            state = rand(moves, transitions[state])
            g[t] = model.emission_μ[state] + model.emission_σ[state] * rand(moves, student)
        end
        if remaining > 0
            episodes[t] = true
            remaining -= 1
        end
    end
    return (; growth_rates=g, episodes)
end
