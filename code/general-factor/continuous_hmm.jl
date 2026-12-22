# A hidden Markov model with a few states and Student-t emissions, fitted by expectation-maximization.
# It stands in for the continuous model of arXiv:2606.23492, which uses three states by default.
using JumpHMM.Distributions: TDist, logpdf, Categorical

const DEGREES_OF_FREEDOM = [3.0, 4.0, 5.0, 6.0, 8.0, 12.0, 20.0, 50.0]

# One pass forward and backward. Returns state probabilities, expected transition counts and the log likelihood.
function state_probabilities(x, T, start, μ, σ, ν)
    days, K = length(x), length(μ)
    student = TDist(ν)
    logs = [logpdf(student, (x[t] - μ[k]) / σ[k]) - log(σ[k]) for t in 1:days, k in 1:K]
    top = maximum(logs; dims=2)
    density = exp.(logs .- top)
    a, b, scale = zeros(days, K), ones(days, K), zeros(days)
    for t in 1:days
        for k in 1:K
            before = t == 1 ? start[k] : sum(a[t-1, j] * T[j, k] for j in 1:K)
            a[t, k] = before * density[t, k]
        end
        scale[t] = sum(view(a, t, :))
        a[t, :] ./= scale[t]
    end
    counts = zeros(K, K)
    for t in days-1:-1:1
        for j in 1:K
            total = 0.0
            for k in 1:K
                step = T[j, k] * density[t+1, k] * b[t+1, k] / scale[t+1]
                counts[j, k] += a[t, j] * step
                total += step
            end
            b[t, j] = total
        end
    end
    return a .* b, counts, sum(log, scale) + sum(top)
end

function fit_once(x, states, K, ν; iterations=400)
    μ = [mean(x[states .== k]) for k in 1:K]
    σ = [std(x[states .== k]) for k in 1:K] .+ 0.05 * std(x)
    T = fill(0.05 / (K - 1), K, K)
    for k in 1:K
        T[k, k] = 0.95
    end
    start = fill(1 / K, K)
    likelihood = -Inf
    for _ in 1:iterations
        γ, counts, value = state_probabilities(x, T, start, μ, σ, ν)
        if value - likelihood < 1e-4
            likelihood = value
            break
        end
        likelihood = value
        T = counts ./ sum(counts; dims=2)
        start = γ[1, :]
        for k in 1:K
            u = (ν + 1) ./ (ν .+ ((x .- μ[k]) ./ σ[k]) .^ 2)
            weight = view(γ, :, k) .* u
            μ[k] = sum(weight .* x) / sum(weight)
            σ[k] = max(sqrt(sum(weight .* (x .- μ[k]) .^ 2) / sum(view(γ, :, k))), 1e-3 * std(x))
        end
    end
    return (; T, μ=copy(μ), σ=copy(σ), ν, likelihood)
end

# Start from groups of small, middle and large moves and from groups of losses, middle days and gains.
# Keep the fit with the highest likelihood over both starts and all degrees of freedom.
function fit_continuous_hmm(x; K=3)
    best = nothing
    for values in (abs.(x .- median(x)), x)
        cuts = quantile(values, (1:K-1) ./ K)
        states = [1 + count(<(v), cuts) for v in values]
        for ν in DEGREES_OF_FREEDOM
            fit = fit_once(x, states, K, ν)
            if isnothing(best) || fit.likelihood > best.likelihood
                best = fit
            end
        end
    end
    A = [best.T' - I; ones(1, K)]
    stationary = max.(A \ [zeros(K); 1.0], 0.0)
    return (; best..., stationary=stationary ./ sum(stationary))
end

function continuous_path(f, days, seed)
    rng = Xoshiro(seed)
    student = TDist(f.ν)
    rows = [Categorical(f.T[k, :] ./ sum(f.T[k, :])) for k in axes(f.T, 1)]
    state = rand(rng, Categorical(f.stationary))
    g = zeros(days)
    for t in 1:days
        if t > 1
            state = rand(rng, rows[state])
        end
        g[t] = f.μ[state] + f.σ[state] * rand(rng, student)
    end
    return g
end
