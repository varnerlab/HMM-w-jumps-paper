# Compare expanding and trailing five-year fits on the following year's growth rates.
include("sector_portfolio.jl")

function origin_economics(vintage, dates)
    @assert vintage.date == dates
    return hcat(diff(vintage.DGS10), diff(vintage.T10YIE),
        252 .* diff(log.(vintage.DCOILBRENTEU)), 252 .* diff(log.(vintage.DTWEXBGS)))
end

function origin_scores(G, holdings, observed_changes, observed_signed, observed_magnitude)
    signed, magnitude, tails = Float64[], Float64[], Float64[]
    for g in eachcol(G)
        a = abs.(g)
        push!(signed, cor(g[1:end-1], g[2:end]))
        push!(magnitude, cor(a[1:end-1], a[2:end]))
        push!(tails, kurtosis(g))
    end
    daily = basket_log_growth(view(G,:,holdings))
    changes = sort(holding_period_log_changes(daily))
    rho = lag_correlations(daily)
    absrho = lag_correlations(abs.(daily))
    return (; stock_signed=median(signed), stock_magnitude=median(magnitude), stock_kurt=median(tails),
        basket_signed=rho[1], basket_magnitude=absrho[1], basket_kurt=kurtosis(daily),
        signed_error=mean(abs.(rho .- observed_signed)), magnitude_error=mean(abs.(absrho .- observed_magnitude)),
        joint_pct=joint_losses(G), q05_pct=quantile(changes,.05), holding_w1=mean(abs.(changes .- observed_changes)))
end

function compare_origins()
    BLAS.set_num_threads(1)
    p = panel(save_roster=false)
    dates = training_closes()
    levels = CSV.read(joinpath(ROOT,"fred-levels-annual-vintages.csv"), DataFrame)
    roster = CSV.read(joinpath(OUT,"sector-portfolio-holdings.csv"), DataFrame)
    @assert nrow(roster) == 44 && all(==(4), combine(groupby(roster,:sector), nrow).nrow)
    scores = NamedTuple[]
    for test_year in 2022:2025
        cutoff = test_year-1
        last_close = findlast(d -> year(d)==cutoff, dates)
        vintage = levels[levels.year .== cutoff,:]
        economic = origin_economics(vintage, dates[1:last_close])
        five_start = findfirst(d -> year(d)==test_year-5, dates)
        # Both fits must have at least one training observation per nominal HMM state on average.
        recent = view(p.G,five_start:last_close-1,:)
        eligible = findall(g -> count(isfinite,g) >= 100, eachcol(recent))
        holdings = [only(findall(==(t), p.tickers[eligible])) for t in roster.ticker]
        @assert p.labels[eligible[holdings]] == roster.sector
        _, observed, _ = rolling_window(p, dates, eligible, test_year)
        @assert all(isfinite, observed)
        daily = basket_log_growth(view(observed,:,holdings))
        changes = sort(holding_period_log_changes(daily))
        signed, magnitude = lag_correlations(daily), lag_correlations(abs.(daily))
        score(G) = origin_scores(G, holdings, changes, signed, magnitude)
        days, stocks = size(observed)
        push!(scores,(; test_year, window="Observed", first_year=missing, cutoff=missing, training_days=missing,
            days, stocks, seed=0, score(observed)...))
        for (window,start) in [("Expanding",1), ("Five-year",five_start)]
            train = start:last_close-1
            @info "Fitting annual comparison" test_year window stocks
            fit = JumpHMM.build(MyGeneralFactorModel, (growth_rates=p.G[train,eligible],
                market_growth_rates=p.market[train], economic_factors=economic[train,:], sector=p.labels[eligible]))
            rows = Vector{NamedTuple}(undef,200)
            Threads.@threads for i in eachindex(rows)
                seed = 30000 + 1000*(test_year-2021) + i
                G = JumpHMM.sample_dependence(fit, days; seed).G
                rows[i] = (; test_year, window, first_year=year(dates[start]), cutoff, training_days=length(train),
                    days, stocks, seed, score(G)...)
            end
            append!(scores, rows)
        end
    end
    CSV.write(joinpath(OUT,"annual-window-markets.csv"), DataFrame(scores))
end

if abspath(PROGRAM_FILE) == @__FILE__
    compare_origins()
end
