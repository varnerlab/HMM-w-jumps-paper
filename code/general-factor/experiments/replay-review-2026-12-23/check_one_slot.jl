# Check the drawing function against JumpHMM.simulate, and the fixed one-day law against exact calculations.
# Run from code/general-factor: julia --project=. -t auto experiments/replay-review-2026-12-23/check_one_slot.jl check WORK FITS
include("common.jl")
using SparseArrays

"""Compare whole paths with the package for one, two and ten buffer slots."""
function check_paths(g)

    # The same seed must give the same path, including the exact start of the one-slot model.
    for slots in (1, 2, 10)
        model = deepcopy(g)
        model.N_buffer = slots
        d = prepare_memory(g, nothing; slots)
        for seed in 1:20
            expected = JumpHMM.simulate(model, 400; number_of_paths=1, seed).growth_rates[:, 1]
            Random.seed!(seed)
            @assert draw_memory(d, 400) == expected
        end
    end
    println("Paths identical to JumpHMM.simulate for 1, 2 and 10 slots")
end

"""Stationary law of the newest state in the exact chain of ordered buffers with two slots."""
function two_slot_law(T, p)

    # A buffer (i, j) holds the older state i and the newer state j. The next buffer is (j, k).
    N = size(T, 1)
    from, to, weight = Int[], Int[], Float64[]
    for i in 1:N, j in 1:N
        next = (1 - p) .* T[j, :]

        # Each slot is replayed with probability p/2, as stored or mirrored.
        for k in (i, j)
            next[k] += p / 4
            next[N+1-k] += p / 4
        end
        for k in findall(>(0), next)
            push!(from, (i - 1) * N + j)
            push!(to, (j - 1) * N + k)
            push!(weight, next[k])
        end
    end

    # Iterate the row vector of probabilities until the law stops changing.
    P = sparse(to, from, weight, N^2, N^2) # transposed, so that P * v advances one day
    v = fill(1 / N^2, N^2)
    for _ in 1:5000
        next = P * v
        change = sum(abs, next .- v)
        v = next
        change < 1e-14 && break
    end
    return vec(sum(reshape(v, N, N); dims=2)) # the newer state varies fastest, so sum over the older state
end

"""One-day moments of a mixture of Student-t emissions with the given state weights."""
function mixture_moments(g, weights)

    # A Student-t draw with five degrees of freedom has variance 5/3 and fourth moment 25.
    location = g.emission_μ .- dot(weights, g.emission_μ)
    scale = g.emission_σ
    second = dot(weights, location .^ 2 .+ scale .^ 2 .* 5 / 3)
    fourth = dot(weights, location .^ 4 .+ 6 .* location .^ 2 .* scale .^ 2 .* 5 / 3 .+ 25 .* scale .^ 4)
    return (; volatility=100 * sqrt(second / 252), excess=fourth / second^2 - 3)
end

BLAS.set_num_threads(1)
fit = first(load(joinpath(FITS, "single-fits.jld2"), "fits")).replay
fit.ϵ = 0.0
@assert (fit.N_buffer, fit.p_replay) == (10, 0.8)
check_paths(fit)

# The balance equation has one solution for every buffer length. Compare it with the exact two-slot chain.
balance = JumpHMM.replay_distribution(fit)
exact = two_slot_law(fit.transition, fit.p_replay)
println("Largest gap between the balance equation and the exact two-slot chain: ", maximum(abs.(balance .- exact)))
@assert maximum(abs.(balance .- exact)) < 1e-10

# The one-slot chain is an ordinary Markov chain, so its stationary law can be solved directly.
kernel = (1 - fit.p_replay) .* fit.transition .+ fit.p_replay .* (Matrix(I, 100, 100) .+ Matrix(I, 100, 100)[end:-1:1, :]) ./ 2
values = eigvals(kernel)
println("Second-largest eigenvalue modulus of the one-slot chain: ", sort(abs.(values); rev=true)[2])
@assert count(v -> abs(v - 1) < 1e-10, values) == 1
@assert maximum(abs.(vec(balance' * kernel) .- balance)) < 1e-12

# Report the one-day law with replay off and on.
for (label, weights) in (("p = 0", fit.stationary), ("p = 0.8", balance))
    println(label, " ", mixture_moments(fit, weights))
end
println("Total variation between the two state laws: ", sum(abs.(balance .- fit.stationary)) / 2)
