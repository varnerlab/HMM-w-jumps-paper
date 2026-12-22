# Data for the redesigned multi-asset figures (November 16, 2026).
#
# Reuses the fitted models in results/fit.jld2 and the replication seeds of the
# production run (batch 1, replications 1..R), so the draws match the first R
# production replications of each window. Writes small CSV files under
# results/figdata/ that figures.jl plots:
#
#   acf-<window>.csv        mean ACF of |g| across stocks, per lag: observed, and
#                           the mean and 5th/95th percentiles over replications
#   sector-<window>.csv     per sector: mean within-sector correlation and
#                           within-sector joint-loss frequency, observed and simulated
#   qq-<window>.csv         quantiles of the pooled standardized stock growth rates
#   corr-observed.csv, corr-m0s0o0.csv, corr-residual_hmm.csv
#                           training correlation matrices in sector order (one
#                           synthetic universe, replication 1)
#   check-joint.csv         pooled joint-loss frequencies per replication, to check
#                           against the production CSV files
#
# Run: julia --project=code/arxiv-revision code/arxiv-revision/figure_data.jl

include("Revision.jl")
using .Revision, JumpHMM, JLD2, CSV, DataFrames, Statistics, StatsBase, Random

const R = Revision
const FIGDATA = joinpath(R.OUT, "figdata")
const CASES = ["observed", "m0s0o0", "m1s1o1", "residual_hmm", "gaussian_sim"]
const PROBABILITIES = [0.001, 0.0025, 0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5,
                       0.75, 0.9, 0.95, 0.975, 0.99, 0.995, 0.9975, 0.999]

"""
    acf_abs(x, lags) -> Vector{Float64}

Autocorrelation of the absolute growth rate `abs.(x)` at each lag in `lags`, with the
full-path centered sum of squares in the denominator.

### Example
```julia
acf_abs(randn(500), 1:10)
```
"""
function acf_abs(x::AbstractVector, lags)::Vector{Float64}
    y = abs.(x)
    z = y .- mean(y)
    denominator = sum(abs2, z)
    n = length(x)
    values = zeros(length(lags))
    for (k, lag) in enumerate(lags)
        values[k] = sum(view(z, 1:(n - lag)) .* view(z, (1 + lag):n)) / denominator
    end
    return values
end

"""
    mean_acf(G, lags) -> Vector{Float64}

Mean over the columns (stocks) of `G` of each column's absolute-growth ACF.

### Example
```julia
mean_acf(randn(500, 3), 1:10)
```
"""
function mean_acf(G::AbstractMatrix, lags)::Vector{Float64}
    total = zeros(length(lags))
    for j in 1:size(G, 2)
        total .+= acf_abs(view(G, :, j), lags)
    end
    return total ./ size(G, 2)
end

"""
    sector_statistics(G, thresholds, sectors, sector_names) -> NamedTuple

For each sector name, the mean correlation over distinct pairs of its stocks and the
fraction of days on which both stocks of a pair fell below their thresholds, averaged
over the pairs. Also returns the same two quantities over pairs in different sectors.

### Example
```julia
sector_statistics(randn(500, 4), fill(-2.0, 4), ["A", "A", "B", "B"], ["A", "B"])
```
"""
function sector_statistics(G::AbstractMatrix, thresholds::AbstractVector,
        sectors::AbstractVector, sector_names::AbstractVector)
    C = cor(G)
    loss = G .< reshape(thresholds, 1, :)
    n, M = size(G)
    within_corr = zeros(length(sector_names))
    within_joint = zeros(length(sector_names))
    sum_corr_between = 0.0
    sum_joint_between = 0.0
    count_between = 0
    for (k, name) in enumerate(sector_names)
        ix = findall(==(name), sectors)
        corr_total = 0.0
        joint_total = 0.0
        pairs = 0
        for a in 1:length(ix), b in (a + 1):length(ix)
            i = ix[a]
            j = ix[b]
            corr_total += C[i, j]
            joint_total += mean(view(loss, :, i) .& view(loss, :, j))
            pairs += 1
        end
        within_corr[k] = corr_total / pairs
        within_joint[k] = joint_total / pairs
    end
    for i in 1:M, j in (i + 1):M
        if sectors[i] != sectors[j]
            sum_corr_between += C[i, j]
            sum_joint_between += mean(view(loss, :, i) .& view(loss, :, j))
            count_between += 1
        end
    end
    return (within_corr = within_corr, within_joint = within_joint,
        between_corr = sum_corr_between / count_between,
        between_joint = sum_joint_between / count_between)
end

"""
    pooled_quantiles(G, mu, sd) -> Vector{Float64}

Quantiles at `PROBABILITIES` of all entries of `G`, after standardizing each column by
its training mean `mu[j]` and training standard deviation `sd[j]`.

### Example
```julia
pooled_quantiles(randn(500, 3), zeros(3), ones(3))
```
"""
function pooled_quantiles(G::AbstractMatrix, mu::AbstractVector, sd::AbstractVector)::Vector{Float64}
    Z = (G .- reshape(mu, 1, :)) ./ reshape(sd, 1, :)
    return quantile(vec(Z), PROBABILITIES)
end

"""
    layer_draws(mask, off, on) -> NamedTuple

The component draws of one factorial cell, as in Revision.run_multi: the market,
sector, and own-residual draws come from the jump-enabled stream `on` when the matching
entry of `mask` is true and from the no-jump stream `off` otherwise. The beta-drift
noise `Z` always comes from `off`.
"""
function layer_draws(mask, off, on)
    market = off
    if mask[1] == true
        market = on
    end
    sector = off
    if mask[2] == true
        sector = on
    end
    own = off
    if mask[3] == true
        own = on
    end
    return (g_m = market.g_m, m_states = market.m_states, jumps = market.jumps,
        F = sector.F, sector_jumps = sector.sector_jumps,
        E = own.E, own_jumps = own.own_jumps, Z = off.Z)
end

"""
    simulate_case(label, models, base, off, on, residualdraw, train, ix, id, n) -> Matrix

The composed growth rates (days by stocks `ix`) of one replication for one method:
the factor model without jumps (`m0s0o0`), with jumps in all layers (`m1s1o1`),
independent generators fitted to single-index residuals (`residual_hmm`), or Gaussian
residuals (`gaussian_sim`). Matches the production composition in Revision.run_multi.
"""
function simulate_case(label, models, base, off, on, residualdraw, train, ix, id, n)
    M = length(ix)
    if label == "m0s0o0"
        d = layer_draws((false, false, false), off, on)
        return JumpHMM.compose(models[label], d).G[:, ix]
    elseif label == "m1s1o1"
        d = layer_draws((true, true, true), off, on)
        return JumpHMM.compose(models[label], d).G[:, ix]
    elseif label == "residual_hmm"
        G = zeros(n, M)
        for (j, i) in enumerate(ix)
            G[:, j] = base.α[i] .+ base.β[i] .* off.g_m .+ residualdraw[:, j]
        end
        return G
    else
        rng = Xoshiro(9 * 10^12 + id)
        G = zeros(n, M)
        for (j, i) in enumerate(ix)
            eps = train[:, i + 1] .- base.α[i] .- base.β[i] .* train[:, 1]
            G[:, j] = base.α[i] .+ base.β[i] .* off.g_m .+ std(eps) .* randn(rng, n)
        end
        return G
    end
end

"""
    pooled_within(values, sectors, sector_names) -> Float64

Pair-weighted mean of per-sector values, which equals the pooled within-sector
statistic of Revision.joint_metrics. Used to check this script against the production run.
"""
function pooled_within(values, sectors, sector_names)
    total = 0.0
    pairs = 0
    for (k, name) in enumerate(sector_names)
        m = count(==(name), sectors)
        total += values[k] * m * (m - 1) / 2
        pairs += m * (m - 1) / 2
    end
    return total / pairs
end

function main()
    mkpath(FIGDATA)
    fit, inp = R.fit_revision()
    models = fit.models
    residual = load(joinpath(R.DATA, "marginals-residuals.jld2"))["marginals"]
    train = JumpHMM.excess_growth_rates(inp.prices)
    test = JumpHMM.excess_growth_rates(inp.testprices)
    replications = Dict("training" => 32, "holdout" => 128)
    lag_count = Dict("training" => 252, "holdout" => 120)
    checks = DataFrame(window = String[], rep = Int[], case = String[],
        joint_within = Float64[], joint_between = Float64[])
    t0 = time()
    for (window, observed, offset) in [("training", train, 0), ("holdout", test, 1_000_000)]
        n = size(observed, 1)
        ix = collect(eachindex(inp.tickers))
        if window == "holdout"
            ix = findall(inp.holdout)
        end
        M = length(ix)
        tickers = inp.tickers[ix]
        sectors = inp.sectors[ix]
        sector_names = sort(unique(sectors))
        order = sortperm(collect(zip(sectors, tickers)))
        mu = [mean(train[:, i + 1]) for i in ix]
        sd = [std(train[:, i + 1]) for i in ix]
        thresholds = [quantile(train[:, i + 1], 0.01) for i in ix]
        lags = 1:lag_count[window]
        G_obs = observed[:, ix .+ 1]
        obs_acf = mean_acf(G_obs, lags)
        obs_sector = sector_statistics(G_obs, thresholds, sectors, sector_names)
        obs_q = pooled_quantiles(G_obs, mu, sd)
        acfs = Dict(c => zeros(length(lags), replications[window]) for c in CASES[2:end])
        within_corr = Dict(c => zeros(length(sector_names)) for c in CASES[2:end])
        within_joint = Dict(c => zeros(length(sector_names)) for c in CASES[2:end])
        between_corr = Dict(c => 0.0 for c in CASES[2:end])
        between_joint = Dict(c => 0.0 for c in CASES[2:end])
        quantiles_ = Dict(c => zeros(length(PROBABILITIES)) for c in CASES[2:end])
        for rep in 1:replications[window]
            id = offset + 1 * 100_000 + rep
            off = JumpHMM.sample_draws(models["m0s0o0"], n; seed = id)
            on = JumpHMM.sample_draws(models["m1s1o1"], n; seed = id + 5_000_000)
            residualdraw = zeros(n, M)
            for (j, i) in enumerate(ix)
                model = R.jump_model(residual[inp.tickers[i]], false)
                residualdraw[:, j] = JumpHMM.simulate(model, n; n_paths = 1,
                    seed = 7 * 10^12 + 10^4 * id + i).paths[1].observations
            end
            for c in CASES[2:end]
                G = simulate_case(c, models, fit.base, off, on, residualdraw, train, ix, id, n)
                acfs[c][:, rep] = mean_acf(G, lags)
                s = sector_statistics(G, thresholds, sectors, sector_names)
                within_corr[c] .+= s.within_corr ./ replications[window]
                within_joint[c] .+= s.within_joint ./ replications[window]
                between_corr[c] += s.between_corr / replications[window]
                between_joint[c] += s.between_joint / replications[window]
                quantiles_[c] .+= pooled_quantiles(G, mu, sd) ./ replications[window]
                push!(checks, (window, rep, c, pooled_within(s.within_joint, sectors, sector_names),
                    s.between_joint))
                if window == "training" && rep == 1
                    if c == "m0s0o0" || c == "residual_hmm"
                        CSV.write(joinpath(FIGDATA, "corr-$(c).csv"),
                            DataFrame(cor(G)[order, order], tickers[order]))
                    end
                end
            end
            if rep % 8 == 0
                @info "Figure data" window rep seconds = round(time() - t0; digits = 1)
            end
        end
        acf_table = DataFrame(lag = collect(lags), observed = obs_acf)
        for c in CASES[2:end]
            acf_table[!, c * "_mean"] = vec(mean(acfs[c]; dims = 2))
            acf_table[!, c * "_p05"] = [quantile(acfs[c][k, :], 0.05) for k in 1:length(lags)]
            acf_table[!, c * "_p95"] = [quantile(acfs[c][k, :], 0.95) for k in 1:length(lags)]
        end
        CSV.write(joinpath(FIGDATA, "acf-$(window).csv"), acf_table)
        sector_table = DataFrame(sector = [sector_names; "between sectors"],
            n_stocks = [[count(==(s), sectors) for s in sector_names]; M],
            observed_corr = [obs_sector.within_corr; obs_sector.between_corr],
            observed_joint = [obs_sector.within_joint; obs_sector.between_joint])
        for c in CASES[2:end]
            sector_table[!, c * "_corr"] = [within_corr[c]; between_corr[c]]
            sector_table[!, c * "_joint"] = [within_joint[c]; between_joint[c]]
        end
        CSV.write(joinpath(FIGDATA, "sector-$(window).csv"), sector_table)
        qq_table = DataFrame(probability = PROBABILITIES, observed = obs_q)
        for c in CASES[2:end]
            qq_table[!, c] = quantiles_[c]
        end
        CSV.write(joinpath(FIGDATA, "qq-$(window).csv"), qq_table)
        if window == "training"
            CSV.write(joinpath(FIGDATA, "corr-observed.csv"),
                DataFrame(cor(G_obs)[order, order], tickers[order]))
            CSV.write(joinpath(FIGDATA, "corr-order.csv"),
                DataFrame(ticker = tickers[order], sector = sectors[order]))
        end
    end
    CSV.write(joinpath(FIGDATA, "check-joint.csv"), checks)
    @info "Figure data complete" seconds = round(time() - t0; digits = 1)
end

main()
