# Fit the replay model and three forms of GARCH separately to SPY and to the 44 stocks of the sector portfolio.
# The 44 stocks are four per sector, chosen by a hash of the ticker symbol (sector_holdings), so no result influenced the choice.
#
# Usage: julia sector_stocks.jl fit WORK
#        python sector_stocks_garch.py WORK
#        julia sector_stocks.jl simulate WORK SHARD SHARDS
#        julia sector_stocks.jl check WORK
# The simulate step writes one file per shard, and sector_stocks_table.py combines the files.
include("replay_common.jl")
include("single_asset_paths.jl")

const MODE, WORK = ARGS[1], ARGS[2]
const SEARCH_SEEDS = 5660:5759
const GARCH_PATHS = 1000
const PERIODS = ("Training", "2025", "2026")

# SPY followed by the 44 stocks, each with its growth rates in training, 2025 and 2026.
function sector_series(p)
    later, later_spy = panel_2026(p.tickers)
    complete = findall(c -> all(isfinite, c), eachcol(p.G))
    data = [(ticker="SPY", sector="Market", growth=(p.market, p.future_market, later_spy))]
    for i in sector_holdings(p.tickers, p.labels, complete)
        push!(data, (ticker=p.tickers[i], sector=p.labels[i], growth=(p.G[:, i], p.H[:, i], later[:, i])))
    end
    return data
end

# The reversal term of each asset, and its daily part alone, which is a first-order autoregression.
function reversal_models(g)
    full = JumpHMM.estimate_reversal([g])[1]
    daily = JumpHMM.build(JumpHMM.MyReversalModel, (μ=full.μ, a=full.a, κ=0.0, ρ=0.95))
    return (; full, daily)
end

function hidden_markov_model(g)
    return JumpHMM.build(MyJumpHiddenMarkovModel, (; growth_rates=g, number_of_states=100, ν=5.0, ϵ=0.0, λ=100.0))
end

function hmm_path(model, reversal, days, seed)
    Random.seed!(seed)
    return JumpHMM._generator_path(model, reversal, days).growth_rates
end

function garch_growth(row, reversal, days, seed)
    if isnothing(reversal)
        return row.mu .+ garch_path(row, row.student, days, seed)
    end
    dropped = JumpHMM._reversal_start_days(reversal)
    shocks = row.mu .+ garch_path(row, row.student, dropped + days, seed)
    return JumpHMM.add_reversal(reversal, shocks)[dropped+1:end]
end

# Average the scores of one set of paths. Excess kurtosis and equal-sized months use the mean, and the other scores use the median.
function summarize(draw, reference, paths, first_seed)
    scores = Vector{Any}(undef, paths)
    Threads.@threads for r in 1:paths
        g = draw(first_seed + r - 1)
        s, h = score(g, reference), holding_scores(g ./ 252)
        scores[r] = (; s.kurt, s.signed_acf, s.acf, s.ks, h.q05, h.equal_months, h.volatility)
    end
    column(name) = [s[name] for s in scores]
    return (; kurt=mean(column(:kurt)), kurt_median=median(column(:kurt)), signed_acf=median(column(:signed_acf)), acf=median(column(:acf)),
        ks=median(column(:ks)), q05=median(column(:q05)), q05_low=quantile(column(:q05), .1), q05_high=quantile(column(:q05), .9),
        equal_months=mean(column(:equal_months)), volatility=median(column(:volatility)))
end

function observed_scores(g)
    h = holding_scores(g ./ 252)
    return (; kurt=kurtosis(g), kurt_median=kurtosis(g), signed_acf=0.0, acf=0.0, ks=0.0, h.q05, q05_low=h.q05, q05_high=h.q05, h.equal_months, h.volatility)
end

function simulate_asset!(rows, number, asset, garch)
    training = asset.growth[1]
    reversal = reversal_models(training)
    shock_model = hidden_markov_model(JumpHMM.remove_reversal(reversal.full, training))
    ordinary = hidden_markov_model(training)
    replay = [JumpHMM.tune_replay(shock_model, JumpHMM.remove_reversal(reversal.full, training); seed) for seed in SEARCH_SEEDS]
    fits = garch[garch.series .== number, :]
    for (k, period) in enumerate(PERIODS)
        g = asset.growth[k]
        reference, days = score_reference(g), length(g)
        # Every asset and period has its own path seeds, so the 45 assets do not share random numbers.
        first_seed = 10^7 + 10^5 * number + 10^4 * k
        common = (; asset.ticker, asset.sector, period)
        push!(rows, (; common..., model="Observed", search=0, N_buffer=0, p_replay=0.0, observed_scores(g)...))
        push!(rows, (; common..., model="HMM-NJ", search=0, N_buffer=0, p_replay=0.0, summarize(s -> hmm_path(ordinary, nothing, days, s), reference, GARCH_PATHS, first_seed)...))
        for (j, (seed, m)) in enumerate(zip(SEARCH_SEEDS, replay))
            # Each search has its own 100 paths, so the average over 100 searches covers 10,000 independent paths.
            scores = summarize(s -> hmm_path(m, reversal.full, days, s), reference, SINGLE_ASSET_PATHS, first_seed + (j - 1) * SINGLE_ASSET_PATHS)
            push!(rows, (; common..., model="Replay", search=seed, m.N_buffer, m.p_replay, scores...))
        end
        for row in eachrow(fits)
            name = (row.student ? "Student-t GARCH" : "Gaussian GARCH") * ", " * row.mean
            term = row.mean == "constant mean" ? nothing : row.mean == "daily part" ? reversal.daily : reversal.full
            scores = summarize(s -> garch_growth(row, term, days, s), reference, GARCH_PATHS, first_seed)
            push!(rows, (; common..., model=name, search=0, N_buffer=0, p_replay=0.0, scores...))
        end
    end
end

# Modulus of the second-largest eigenvalue of the state chain. The stationary distribution is unique when it is below one.
function second_modulus(T, p)
    N = size(T, 1)
    mirror = [j == N + 1 - k for k in 1:N, j in 1:N]
    values = sort(abs.(eigvals((1 - p) .* T .+ (p / 2) .* (I(N) .+ mirror))); rev=true)
    @assert isapprox(values[1], 1; atol=1e-8)
    return values[2]
end

# Eigenvalues of the chain fitted to one series, with and without replay, and the states with too few days.
function chain_checks(g)
    model = hidden_markov_model(g)
    states = JumpHMM.assign_states(model.boundaries, g)
    departures = [count(==(k), states[1:end-1]) for k in 1:model.number_of_states]
    return (; without=second_modulus(model.transition, 0.0), with=second_modulus(model.transition, 0.8), no_departure=count(==(0), departures),
        no_departure_share_pct=100 * sum(model.stationary[departures .== 0]), fallback_emissions=count(model.emission_fallback))
end

BLAS.set_num_threads(1)
data = sector_series(panel(save_roster=false))
if MODE == "fit"
    # Save the growth rates and the shocks that each form of GARCH is fitted to.
    models = [reversal_models(d.growth[1]) for d in data]
    jldsave(joinpath(WORK, "sector-series.jld2"); constant=[d.growth[1] for d in data],
        daily=[JumpHMM.remove_reversal(m.daily, d.growth[1]) for (m, d) in zip(models, data)],
        full=[JumpHMM.remove_reversal(m.full, d.growth[1]) for (m, d) in zip(models, data)])
    CSV.write(joinpath(OUT, "sector-stocks-reversal.csv"), DataFrame([(; d.ticker, d.sector, m.full.a, kappa=m.full.κ, rho=m.full.ρ) for (m, d) in zip(models, data)]))
elseif MODE == "check"
    # Check the chains fitted to the growth rates (HMM-NJ) and to the shocks left after the reversal term is removed (replay model).
    series = load(joinpath(WORK, "sector-series.jld2"))
    checks = DataFrame([(; d.ticker, d.sector, fitted_to=name, chain_checks(series[key][number])...)
                        for (number, d) in enumerate(data) for (name, key) in (("growth rates", "constant"), ("shocks", "full"))])
    CSV.write(joinpath(OUT, "sector-stocks-chains.csv"), checks)
    println(nrow(checks), " chains; largest second modulus ", maximum(checks.without), " without replay and ", maximum(checks.with), " with replay")
else
    shard, shards = parse.(Int, ARGS[3:4])
    garch = CSV.read(joinpath(WORK, "sector-garch.csv"), DataFrame)
    for number in shard:shards:length(data)
        file = joinpath(WORK, "sector-$(lpad(number, 2, '0')).csv")
        if isfile(file)
            continue
        end
        rows = NamedTuple[]
        simulate_asset!(rows, number, data[number], garch)
        CSV.write(file, DataFrame(rows))
        println(data[number].ticker)
        flush(stdout)
    end
end
