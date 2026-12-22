# Score a daily rebalanced basket of four stocks per sector on the fixed and rolling fits.
include("rolling.jl")

function sector_holdings(tickers, labels, complete; prefix="JumpHMM-5660/")
    holdings = Int[]
    for sector in sort(unique(labels))
        candidates = [i for i in complete if labels[i] == sector]
        # This fixed ordering depends only on the ticker, with no market data or simulated scores.
        sort!(candidates; by=i -> bytes2hex(sha256(prefix * tickers[i])))
        append!(holdings, candidates[1:4])
    end
    @assert length(holdings) == length(unique(holdings)) == 44
    return holdings
end

function basket_reference(G, labels)
    daily = basket_log_growth(G)
    within = [CartesianIndex(i,j) for j in eachindex(labels) for i in 1:j-1 if labels[i]==labels[j]]
    across = [CartesianIndex(i,j) for j in eachindex(labels) for i in 1:j-1 if labels[i]!=labels[j]]
    @assert length(within) == 66 && length(across) == 880
    return (; C=cor(G), within, across, signed=lag_correlations(daily),
        magnitude=lag_correlations(abs.(daily)))
end

function joint_losses(G)
    days, stocks = size(G)
    hits = zeros(Int, days)
    for col in eachcol(G)
        hits .+= col .< quantile(col, 0.05)
    end
    return 100 * sum(hits .* (hits .- 1)) / (days * stocks * (stocks-1))
end

function basket_scores(G, ref, cutoff)
    daily = basket_log_growth(G)
    changes = holding_period_log_changes(daily)
    signed = lag_correlations(daily)
    magnitude = lag_correlations(abs.(daily))
    errors = abs.(cor(G) .- ref.C)
    return (; holding_days=HOLDING_DAYS, within_error=mean(errors[ref.within]), across_error=mean(errors[ref.across]),
        joint=joint_losses(G),
        signed1=signed[1], magnitude1=magnitude[1],
        signed=mean(abs.(signed .- ref.signed)), magnitude=mean(abs.(magnitude .- ref.magnitude)),
        excess_kurtosis=kurtosis(daily), q05=quantile(changes,.05), below=100*mean(changes .< cutoff))
end

function record_basket!(rows, sleeves, window, model, seed, G, ref, cutoff, labels)
    push!(rows,(; window,model,seed,cutoff,basket_scores(G,ref,cutoff)...))
    for sector in unique(labels)
        changes = basket_holding_period_changes(view(G,:,findall(==(sector),labels)))
        push!(sleeves,(; window,model,seed,sector,holding_days=HOLDING_DAYS,q05=quantile(changes,.05)))
    end
end

function sector_portfolio(p, fit_window)
    complete = findall(c -> all(isfinite, c), eachcol(p.G))
    holdings = sector_holdings(p.tickers, p.labels, complete)
    labels = p.labels[holdings]
    fixed = fit_window == "fixed"
    if fixed
        G, market, x, sectors = p.G, p.market, p.x, p.labels
        selected = holdings
        later, _ = panel_2026(p.tickers)
        windows = [("Training",G[:,holdings],5660), ("2025",p.H[:,holdings],6660),
                   ("2026",later[:,holdings],7660)]
        CSV.write(joinpath(OUT,"sector-portfolio-holdings.csv"),
            DataFrame(sector=labels, ticker=p.tickers[holdings]))
    else
        test_year = parse(Int, fit_window)
        @assert 2021 <= test_year <= 2025
        train, test, _ = rolling_window(p, training_closes(), complete, test_year)
        G, market, x, sectors = p.G[train,complete], p.market[train], p.x[train,:], p.labels[complete]
        selected = [only(findall(==(i),complete)) for i in holdings]
        windows = [(fit_window,test[:,selected],30000+1000*(test_year-2021))]
    end
    @info "Fitting sector portfolio" fit_window
    common = (growth_rates=G,market_growth_rates=market)
    index = JumpHMM.build(MyGeneralFactorModel,merge(common,(cholesky_step=false,)))
    general = JumpHMM.build(MyGeneralFactorModel,merge(common,(economic_factors=x,sector=sectors)))
    starts = [findfirst(isfinite,col) for col in eachcol(G)]
    training = G[:,selected]
    cutoff = quantile(basket_holding_period_changes(training),.05)
    marginals, copulas = fit_copula_benchmarks(training)
    rows, sleeves, observed_days = NamedTuple[], NamedTuple[], NamedTuple[]
    for (window,observed,first_seed) in windows
        @info "Scoring 44 stocks" fit_window window
        days = size(observed,1)
        ref = basket_reference(observed,labels)
        record_basket!(rows,sleeves,window,"Observed",0,observed,ref,cutoff,labels)
        for (day,g) in enumerate(basket_log_growth(observed))
            push!(observed_days,(;window,day,log_growth=g))
        end
        replications = fixed ? REPLICATIONS : ROLLING_REPLICATIONS
        market_rows = [NamedTuple[] for _ in 1:replications]
        market_sleeves = [NamedTuple[] for _ in 1:replications]
        Threads.@threads for r in 1:replications
            seed = first_seed+r
            paths = draw_marginals(marginals,days,seed)
            for (model,fit) in copulas
                draw = reorder_paths(paths,fit,seed)
                record_basket!(market_rows[r],market_sleeves[r],window,model,seed,draw,ref,cutoff,labels)
            end
            for (model,fit) in [("Market",index),("Single index",index),("General",general)]
                sims, _ = draw_factor_market(fit,model,days,seed,starts)
                record_basket!(market_rows[r],market_sleeves[r],window,model,seed,view(sims,:,selected),ref,cutoff,labels)
            end
        end
        append!(rows, reduce(vcat, market_rows))
        append!(sleeves, reduce(vcat, market_sleeves))
    end
    CSV.write(joinpath(OUT,"sector-portfolio-$(fit_window).csv"),DataFrame(rows))
    if fixed
        CSV.write(joinpath(OUT,"sector-portfolio-sleeves.csv"),DataFrame(sleeves))
        CSV.write(joinpath(OUT,"sector-portfolio-daily.csv"),DataFrame(observed_days))
    end
end

# Change only the stock identities within each sector. Reuse the same full markets for all rosters.
function roster_sensitivity(p)
    complete = findall(c -> all(isfinite,c), eachcol(p.G))
    portfolios = [sector_holdings(p.tickers,p.labels,complete; prefix=k==0 ? "JumpHMM-5660/" : "JumpHMM-5660/$(k)/")
                  for k in 0:20]
    membership = [(; roster=k-1, sector=p.labels[i], ticker=p.tickers[i]) for (k,h) in enumerate(portfolios) for i in h]
    CSV.write(joinpath(OUT,"sector-portfolio-rosters.csv"),DataFrame(membership))
    common = (growth_rates=p.G, market_growth_rates=p.market)
    market = JumpHMM.build(MyGeneralFactorModel,merge(common,(cholesky_step=false,)))
    general = JumpHMM.build(MyGeneralFactorModel,merge(common,(economic_factors=p.x,sector=p.labels)))
    starts = [findfirst(isfinite,col) for col in eachcol(p.G)]
    later, _ = panel_2026(p.tickers)
    rows = NamedTuple[]
    for (window,G,first_seed) in [("2025",p.H,6660),("2026",later,7660)]
        for (k,h) in enumerate(portfolios)
            push!(rows,(;window,model="Observed",seed=0,roster=k-1,holding_days=HOLDING_DAYS,q05=quantile(basket_holding_period_changes(view(G,:,h)),.05)))
        end
        for (model,fit) in [("Market",market),("Single index",market),("General",general)]
            for r in 1:REPLICATIONS
                seed = first_seed+r
                sim, _ = draw_factor_market(fit,model,size(G,1),seed,starts)
                for (k,h) in enumerate(portfolios)
                    q05 = quantile(basket_holding_period_changes(view(sim,:,h)),.05)
                    push!(rows,(;window,model,seed,roster=k-1,holding_days=HOLDING_DAYS,q05))
                end
            end
        end
    end
    CSV.write(joinpath(OUT,"sector-portfolio-roster-scores.csv"),DataFrame(rows))
end

if abspath(PROGRAM_FILE) == @__FILE__
    BLAS.set_num_threads(1)
    p = panel(save_roster=false)
    windows = isempty(ARGS) ? ["fixed"; string.(2021:2025); "rosters"] : ARGS
    for fit_window in windows
        if fit_window == "rosters"
            roster_sensitivity(p)
        else
            sector_portfolio(p,fit_window)
        end
    end
end
