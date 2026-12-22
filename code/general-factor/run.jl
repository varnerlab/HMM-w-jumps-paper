using CSV, DataFrames, Dates, JLD2, JumpHMM, LinearAlgebra, Statistics, StatsBase, SHA, TOML

include("single_asset_paths.jl")

const ROOT = @__DIR__
const DATA = get(ENV, "JUMPHMM_PRICE_DATA",
    normpath(joinpath(ROOT, "../../..", "CHEME-4660-5660-Practicum-Fall-2026", "data")))
const OUT = joinpath(ROOT, "results")
const REPLICATIONS = 40
const PRICES = joinpath(DATA, "prices.jld2")
const UNIVERSE = joinpath(DATA, "universe.csv")
const FRED = joinpath(ROOT, "fred-levels-2014-2024.csv")

# Use the SPY parameters selected jointly for clustering and excess kurtosis on the training history.
function episode_comparator()
    scores = CSV.read(joinpath(OUT,"spy-pareto-confirmation.csv"), DataFrame)
    choice = only(eachrow(scores[scores.selected,:]))
    return (epsilon=choice.epsilon, duration=choice.duration)
end

# Two tickers in the price file carry one close forward for more than a year: DOW between the 2017 merger of
# Dow Chemical and the 2019 listing of the present company, and SMCI while it was off the exchange in 2018-2020.
# Drop the closes through the last repeated one, so that each history restarts at its first new close.
const LONGEST_FILL = 5

function restart_after_gap(closes)
    restarted = copy(closes)
    for column in eachcol(restarted)
        repeats = 0
        for day in 2:length(column)
            if column[day] == column[day-1]
                repeats += 1
            else
                if repeats > LONGEST_FILL
                    column[1:day-1] .= NaN
                end
                repeats = 0
            end
        end
    end
    return restarted
end

function panel(; save_roster=true)
    dates, tickers, closes = jldopen(PRICES, "r") do f
        f["dates"], f["tickers"], f["close"]
    end
    @assert issorted(dates) && allunique(dates) && allunique(tickers)
    @assert size(closes) == (length(dates), length(tickers))
    roster = CSV.read(UNIVERSE, DataFrame; comment="#")
    @assert allunique(roster.ticker) && Set(roster.ticker) == Set(tickers)
    stocks = sort(roster[roster.kind .== "stock", [:ticker, :sector, :first_date]], :ticker)
    index = Dict(t => i for (i,t) in enumerate(tickers))
    columns = [index[t] for t in stocks.ticker]
    training = findall(d -> Date(2016,1,1) <= d <= Date(2024,12,31), dates)
    holdout = findall(d -> year(d) == 2025, dates)
    rates(P) = JumpHMM.excess_growth_rates(P; rf=0.0)
    stock_closes = restart_after_gap(closes[training, columns])
    G = rates(stock_closes)
    H = rates(closes[holdout, columns])
    @assert all(isfinite, H)
    for (i,j) in enumerate(columns)
        @assert dates[training[findfirst(isfinite, closes[training,j])]] == stocks.first_date[i]
        first_price = findfirst(isfinite, stock_closes[:,i])
        stocks.first_date[i] = dates[training[first_price]]
        @assert all(isfinite, stock_closes[first_price:end,i])
    end
    stocks.training_returns = [count(isfinite, col) for col in eachcol(G)]
    if save_roster
        CSV.write(joinpath(OUT,"universe.csv"),stocks)
    end
    fred = CSV.read(FRED,DataFrame)
    @assert allunique(fred.date)
    lookup = Dict(d => i for (i,d) in enumerate(fred.date))
    levels = fred[[lookup[d] for d in dates[training]], :]
    @assert levels.date == dates[training]
    x = hcat(diff(levels.DGS10),diff(levels.T10YIE),252 .* diff(log.(levels.DCOILBRENTEU)),
             252 .* diff(log.(levels.DTWEXBGS)))
    spy = index["SPY"]
    return (G=G,H=H,market=rates(closes[training,spy]),future_market=rates(closes[holdout,spy]),
        x=x, labels=String.(stocks.sector), tickers=String.(stocks.ticker))
end

# Groups of stocks with the same first return share an overlap window with all
# earlier entrants. Compute the Pearson correlations together on that window.
function overlap_correlations(G, starts)
    if all(==(1), starts)
        return cor(G)
    end
    C = zeros(size(G,2), size(G,2))
    for start in unique(starts)
        group = findall(==(start), starts)
        present = findall(<=(start), starts)
        rows = start:size(G,1)
        block = cor(G[rows, group], G[rows, present])
        C[group, present] = block
        C[present, group] = block'
    end
    return C
end

function sector_blocks(C, members)
    S = length(members)
    blocks = zeros(S, S)
    for j in 1:S, i in 1:j
        block = C[members[i], members[j]]
        if i == j
            value = (sum(block) - tr(block)) / (length(block) - size(block, 1))
        else
            value = mean(block)
        end
        blocks[i,j] = blocks[j,i] = value
    end
    return blocks
end

function metrics(G, C, benchmark, within, across, starts)
    days, stocks = size(G)
    active = zeros(Int,days)
    breaches = zeros(Int,days)
    summed = zeros(days)
    stock_kurt = zeros(stocks)
    stock_acf = zeros(stocks)
    for (i,start) in enumerate(starts)
        rows = start:days
        g = view(G,rows,i)
        stock_kurt[i] = kurtosis(g)
        magnitude = abs.(g)
        stock_acf[i] = cor(magnitude[1:end-1], magnitude[2:end])
        active[rows] .+= 1
        breaches[rows] .+= g .< quantile(g,0.05)
        summed[rows] .+= g
    end
    # Each eligible unordered pair contributes one observation per shared day.
    joint = sum(breaches .* (breaches .- 1)) / sum(active .* (active .- 1))
    return (within = mean(C[within]), across = mean(C[across]),
        pair_error = mean(abs(C[i,j] - benchmark[i,j]) for j in 2:stocks for i in 1:j-1),
        volatility = std(summed ./ active) / sqrt(252) * 100, joint = 100 * joint,
        stock_kurt = median(stock_kurt), stock_acf = median(stock_acf))
end

function spy!(scores, curves, g, window, model, seed)
    push!(scores, (; window, model, seed, volatility = 100 * std(g) / sqrt(252),
        kurtosis = kurtosis(g), q01 = quantile(g, 0.01) * 100 / 252))
    for lag in 1:25
        push!(curves, (; window, model, seed, lag, acf = cor(abs.(g[1:end-lag]), abs.(g[lag+1:end]))))
    end
end

# Match the within-year growth rates used for the partial-2026 SPY comparison.
function panel_2026(tickers)
    observed = jldopen(PRICES, "r") do f
        dates = f["dates"]
        days = findall(d -> Date(2026,1,2) <= d <= Date(2026,11,24), dates)
        @assert length(days) == 226 && dates[first(days)] == Date(2026,1,2) && dates[last(days)] == Date(2026,11,24)
        columns = Dict(t => i for (i,t) in enumerate(f["tickers"]))
        f["close"][days, [columns[t] for t in ["SPY"; tickers]]]
    end
    @assert all(isfinite, observed) && all(>(0), observed)
    rates = excess_growth_rates(observed; rf=0.0)
    return rates[:,2:end], rates[:,1]
end

function main()
    mkpath(OUT)
    BLAS.set_num_threads(1)
    p = panel()
    labels = p.labels
    sectors = sort(unique(labels))
    members = [findall(==(s), labels) for s in sectors]
    within = [CartesianIndex(i,j) for j in eachindex(labels) for i in 1:j-1 if labels[i] == labels[j]]
    across = [CartesianIndex(i,j) for j in eachindex(labels) for i in 1:j-1 if labels[i] != labels[j]]
    jump = episode_comparator()
    later, later_spy = panel_2026(p.tickers)
    windows = [("Training", p.G, p.market), ("2025", p.H, p.future_market), ("2026", later, later_spy)]
    common = (growth_rates = p.G, market_growth_rates = p.market)
    stocks, blocks, spy, acfs = (NamedTuple[] for _ in 1:4)
    training_correlations = Dict{String,Matrix{Float64}}()
    for (w, G, gm) in windows
        starts = [findfirst(isfinite,col)::Int for col in eachcol(G)]
        C = overlap_correlations(G,starts)
        if w == "Training"
            training_correlations["Observed"] = C
        end
        push!(stocks, (; window=w, model="Observed", seed=0, metrics(G,C,C,within,across,starts)...))
        matrix = sector_blocks(C,members)
        for j in eachindex(sectors), i in 1:j
            push!(blocks,(;window=w,model="Observed",first=sectors[i],second=sectors[j],correlation=matrix[i,j]))
        end
        spy!(spy, acfs, gm, w, "Observed", 0)
        for (label, epsilon) in [("Ordinary", 0.0), ("Episodes", jump.epsilon)]
            m = JumpHMM.build(MyJumpHiddenMarkovModel, (growth_rates=p.market, number_of_states=100,
                ν=5.0, ϵ=epsilon, λ=jump.duration))
            single_asset_paths(m,length(gm); first_seed=15661, require_episode=epsilon>0) do path, record
                spy!(spy, acfs, vec(path.growth_rates), w, label, record.seed)
            end
        end
    end
    # Fraction of historical variance explained before extracting sectors.
    Xmarket = hcat(ones(length(p.market)), p.market)
    Xeconomic = hcat(Xmarket, p.x)
    fits = CSV.read(joinpath(OUT,"universe.csv"), DataFrame)
    fits.market_r2 = zeros(nrow(fits))
    fits.economic_r2 = zeros(nrow(fits))
    for (i,col) in enumerate(eachcol(p.G))
        rows = findfirst(isfinite,col):length(col)
        y = col[rows]
        total = sum(abs2,y .- mean(y))
        for (X, result) in [(Xmarket, fits.market_r2), (Xeconomic, fits.economic_r2)]
            design = X[rows,:]
            result[i] = 1 - sum(abs2,y - design * (design \ y)) / total
        end
    end
    CSV.write(joinpath(OUT,"explained-variance.csv"),fits)

    for (name, extra) in [("Market", (; cholesky_step=false)), ("Sector raw", (; sector=labels, cholesky_step=false)),
        ("Sectors", (; sector=labels)), ("Economic", (; economic_factors=p.x)),
        ("Unmixed", (; sector=labels, economic_factors=p.x, cholesky_step=false)),
        ("General", (; sector=labels, economic_factors=p.x))]
        @info "Fitting and drawing" name
        m = JumpHMM.build(MyGeneralFactorModel, merge(common, extra))
        for (wi,(w, G, gm)) in enumerate(windows)
            starts = [findfirst(isfinite,col)::Int for col in eachcol(G)]
            Cref = overlap_correlations(G,starts)
            block_sum = zeros(length(sectors),length(sectors))
            # The sector-ordered heatmap retains each stock pair before averaging over simulated markets.
            save_pairs = w == "Training" && name in ("Unmixed", "General")
            if save_pairs
                training_correlations[name] = zeros(size(Cref))
            end
            for r in 1:REPLICATIONS
                seed = 5660 + 1000 * (wi-1) + r
                path = JumpHMM.sample_dependence(m,size(G,1);seed=seed)
                C = overlap_correlations(path.G,starts)
                push!(stocks,(;window=w,model=name,seed,metrics(path.G,C,Cref,within,across,starts)...))
                block_sum .+= sector_blocks(C,members)
                if save_pairs
                    training_correlations[name] .+= C
                end
            end
            if save_pairs
                training_correlations[name] ./= REPLICATIONS
            end
            for j in eachindex(sectors), i in 1:j
                push!(blocks,(;window=w,model=name,first=sectors[i],second=sectors[j],correlation=block_sum[i,j]/REPLICATIONS))
            end
        end
    end
    for (name, rows) in [("markets",stocks),("sector-blocks",blocks),("spy",spy),("spy-acf",acfs)]
        CSV.write(joinpath(OUT,name*".csv"),DataFrame(rows))
    end
    pairs = [(; first=p.tickers[i], second=p.tickers[j],
              observed=training_correlations["Observed"][i,j],
              direct=training_correlations["Unmixed"][i,j],
              general=training_correlations["General"][i,j])
             for j in eachindex(p.tickers) for i in 1:j-1]
    CSV.write(joinpath(OUT,"training-stock-correlations.csv.gz"), DataFrame(pairs); compress=true)
    digests = Dict(basename(f) => bytes2hex(sha256(read(f))) for f in [PRICES,UNIVERSE,FRED])
    package_dir = dirname(pathof(JumpHMM))
    package_hashes = Dict(f => bytes2hex(sha256(read(joinpath(package_dir,f)))) for f in sort(readdir(package_dir)) if endswith(f,".jl"))
    open(joinpath(OUT,"run.toml"),"w") do io
        TOML.print(io, Dict("julia"=>string(VERSION),"training_days"=>size(p.G,1),"holdout_days"=>size(p.H,1), "partial_2026_days"=>size(later,1),
            "stocks"=>length(labels),"sectors"=>length(sectors),"within_pairs"=>length(within),"across_pairs"=>length(across),
            "complete_training_histories"=>count(==(size(p.G,1)),fits.training_returns),
            "min_training_returns"=>minimum(fits.training_returns),"replications"=>REPLICATIONS,"single_asset_paths_per_group"=>SINGLE_ASSET_PATHS,"input_sha256"=>digests,"package_sha256"=>package_hashes); sorted=true)
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
