# Give JumpHMM a replay buffer. The buffer holds the states of the last n days.
# With probability p the next state is a random day from the buffer, turned up or down at random.
# Otherwise the next state comes from the transition matrix. The growth rate is always a fresh draw.
using LinearAlgebra, Random
using JumpHMM.Distributions: Poisson, TDist

function build_replay(model, n, p)
    cumulative = zeros(100, 100)
    for i in 1:100
        cumulative[:, i] = cumsum(model.transition[i, :]) ./ sum(model.transition[i, :])
    end
    # Turning replayed days up or down at random changes the long-run share of each state, and with it the average growth rate.
    # The shares solve share = p * (share + mirrored share) / 2 + (1 - p) * share * T, with shares that add to one.
    mirror = Matrix{Float64}(I, 100, 100)[:, end:-1:1]
    A = (p .* (I + mirror) ./ 2 .+ (1 - p) .* model.transition)' - I
    A[end, :] .= 1.0
    share = A \ [zeros(99); 1.0]
    # Subtract the change, so that replay keeps the average growth rate of the fitted model.
    shift = dot(share, model.emission_μ) - dot(model.stationary, model.emission_μ)
    return (; n, p, cumulative, share, shift)
end

# Draw one path. Days in a jump episode follow the forced-tail rule and enter the buffer like any others.
function replay_path(model, replay, epsilon, duration, days, seed; warmup=1000)
    rng = Xoshiro(seed)
    student = TDist(model.ν)
    n = replay.n
    stationary = cumsum(model.stationary)
    buffer = [min(searchsortedfirst(stationary, rand(rng)), 100) for _ in 1:n]
    position = n
    state = buffer[n]
    remaining = 0
    g = zeros(days)
    states = zeros(Int, days)
    for t in 1:warmup+days
        if remaining == 0 && rand(rng) < epsilon
            remaining = rand(rng, Poisson(duration))
        end
        if remaining > 0
            k = rand(rng, 1:model.N_tail)
            state = rand(rng) < model.p_neg ? k : 101 - k
            remaining -= 1
        elseif rand(rng) < replay.p
            replayed = buffer[rand(rng, 1:n)]
            state = rand(rng) < 0.5 ? replayed : 101 - replayed
        else
            state = min(searchsortedfirst(view(replay.cumulative, :, state), rand(rng)), 100)
        end
        # Overwrite the oldest day in the buffer.
        position = position == n ? 1 : position + 1
        buffer[position] = state
        if t > warmup
            states[t-warmup] = state
            g[t-warmup] = model.emission_μ[state] - replay.shift + model.emission_σ[state] * rand(rng, student)
        end
    end
    return (; growth_rates=g, states)
end
