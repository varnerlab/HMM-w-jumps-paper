# Calculate the long-run distribution of a single SPY day without and with replay, from the fitted states and emissions.
# Run from code/general-factor: julia --project=. experiments/replay-review-2026-12-23/one_day_law.jl run WORK FITS
include("common.jl")
include("../../replay_single.jl")
using JumpHMM.Distributions: TDist, cdf, ccdf

"""Long-run state shares, share of days outside the bin, volatility, large moves and excess kurtosis for one replay probability."""
function one_day_law(g, p, scale)

    # The package calculates the long-run shares from the balance equation of the replay chain.
    model = deepcopy(g)
    model.ϵ = 0.0
    model.p_replay = p
    shares = p > 0 ? JumpHMM.replay_distribution(model) : model.stationary
    μ = model.emission_μ
    σ = scale .* model.emission_σ
    law = TDist(model.ν)

    # Add the probability that each emission falls below the lower edge or above the upper edge of its own bin.
    outside = 0.0
    for k in eachindex(shares)
        below = cdf(law, (model.boundaries[k] - μ[k]) / σ[k])
        above = ccdf(law, (model.boundaries[k+1] - μ[k]) / σ[k])
        outside += shares[k] * (below + above)
    end

    # The mean shift keeps the long-run mean at the value of the chain without replay.
    shift = sum((shares .- model.stationary) .* μ)
    cutoff = LARGE_MOVE / model.Δt
    large = 0.0
    for k in eachindex(shares)
        low = cdf(law, (-cutoff - μ[k] + shift) / σ[k])
        high = ccdf(law, (cutoff - μ[k] + shift) / σ[k])
        large += shares[k] * (low + high)
    end

    # A Student-t with five degrees of freedom has variance 5/3 and standardized fourth moment 9.
    @assert model.ν == 5
    centered = μ .- sum(shares .* μ)
    variance = σ .^ 2 .* 5 / 3
    m2 = sum(shares .* (centered .^ 2 .+ variance))
    m4 = sum(shares .* (centered .^ 4 .+ 6 .* centered .^ 2 .* variance .+ 9 .* variance .^ 2))
    return (; p, scale, outside=100outside, volatility=100sqrt(m2 * model.Δt), large=100large, kurtosis=m4 / m2^2 - 3,
        variation=100sum(abs.(shares .- model.stationary)) / 2)
end

"""Tabulate both SPY fits, without and with replay, at the fitted emission scale and at the variance-matched scale."""
function main()
    f = first(load(joinpath(FITS, "single-fits.jld2"), "fits"))
    rows = NamedTuple[]
    for (series, g) in (("growth rates", f.replay), ("shocks", f.replay_reversal)), scale in (1.0, sqrt(3 / 5)), p in (0.0, 0.8)
        push!(rows, (; series, one_day_law(g, p, scale)...))
    end
    d = DataFrame(rows)
    show(d; allcols=true)
    CSV.write(joinpath(NEW, "one-day-law.csv"), d)
end

main()
