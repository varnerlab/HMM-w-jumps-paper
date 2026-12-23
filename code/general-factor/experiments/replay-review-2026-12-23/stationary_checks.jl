# Check that the state chain with replay has one stationary distribution for every fitted series.
# The support of (1 - p)T + pK is the same for every p between zero and one, so one value of p settles the question for all of them.
# Run from code/general-factor: julia --project=. experiments/replay-review-2026-12-23/stationary_checks.jl run WORK FITS
include("common.jl")
include("../../replay_single.jl")

"""Modulus of the second-largest eigenvalue of the state chain, which is below one when the stationary distribution is unique."""
function second_modulus(T, p)

    # A replayed day takes the stored state or its mirror state with equal probability.
    N = size(T, 1)
    K = zeros(N, N)
    for k in 1:N
        K[k, k] += 0.5
        K[k, N+1-k] += 0.5
    end
    values = sort(abs.(eigvals((1 - p) .* T .+ p .* K)); rev=true)
    @assert isapprox(values[1], 1; atol=1e-8)
    return values[2]
end

"""Check the generators of every saved fit, with and without the buffer."""
function stationary_checks()
    BLAS.set_num_threads(1)
    rows = NamedTuple[]
    for fit in ["2021", "2022", "2023", "2024", "2025", "fixed"], kind in ("replay", "both")
        f = load(joinpath(FITS, "general-$fit-$kind.jld2"), "model")
        generators = [f.factor_models; filter(!isnothing, f.own_models)]
        for (k, g) in enumerate(generators)
            push!(rows, (; fit, kind, series=k, without=second_modulus(g.transition, 0.0), with=second_modulus(g.transition, 0.8)))
        end
    end

    # The four single assets have their own fits.
    for (k, f) in enumerate(load(joinpath(FITS, "single-fits.jld2"), "fits"))
        for (kind, g) in (("replay", f.replay), ("both", f.replay_reversal))
            push!(rows, (; fit="single", kind, series=k, without=second_modulus(g.transition, 0.0), with=second_modulus(g.transition, 0.8)))
        end
    end
    d = DataFrame(rows)
    println(nrow(d), " chains; largest second modulus without replay ", maximum(d.without), ", with replay ", maximum(d.with))
    CSV.write(joinpath(NEW, "stationary-checks.csv"), combine(groupby(d, [:fit, :kind]), nrow => :chains, :without => maximum => :without, :with => maximum => :with))
end

stationary_checks()
