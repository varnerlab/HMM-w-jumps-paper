# Put the three-state continuous hidden Markov model inside the same factor model and on SPY alone.
# Run after generator_study.jl has written the fits: julia -t 4 continuous_study.jl simulate WORK WINDOW
include("generator_study.jl")
include("continuous_hmm.jl")

function continuous_portfolio(p, w, models)
    file = load(joinpath(WORK, "series-$(FIT_WINDOW).jld2"))
    f = keep_stocks(models.replay_reversal, w.selected)
    factors = length(f.factor_models)
    columns = FIT_WINDOW == "fixed" ? [1:factors; factors .+ w.selected] : collect(1:factors+44)
    reversals = [f.factor_reversals; f.own_reversals]
    fits = Dict(false => Vector{Any}(undef, length(columns)), true => Vector{Any}(undef, length(columns)))
    Threads.@threads for i in eachindex(columns)
        fits[false][i] = fit_continuous_hmm(file["series"][columns[i]])
        fits[true][i] = fit_continuous_hmm(file["shocks"][columns[i]])
    end
    cutoff = quantile(basket_holding_period_changes(w.data.growth_rates[:, w.selected]), .05)
    rows = NamedTuple[]
    for (period, G, first_seed) in w.periods
        ref = basket_reference(G, w.labels)
        days = size(G, 1)
        results = Vector{Any}(undef, PORTFOLIO_MARKETS)
        Threads.@threads for r in 1:PORTFOLIO_MARKETS
            seed = first_seed + r
            results[r] = map((false, true)) do reversal
                paths = zeros(days, length(columns))
                for i in eachindex(columns)
                    dropped = reversal ? JumpHMM._reversal_start_days(reversals[i]) : 0
                    x = continuous_path(fits[reversal][i], dropped + days, seed * 1_000_000_000 + 500 + i)
                    paths[:, i] = reversal ? JumpHMM.add_reversal(reversals[i], x)[dropped+1:end] : x
                end
                X, _ = combine_market(f, paths[:, 1:factors], paths[:, factors+1:end])
                (; fit=FIT_WINDOW, window=period, model="Three-state HMM", reversal, seed,
                    basket_scores(X, ref, cutoff)..., holding_scores(basket_log_growth(X))...)
            end
        end
        for x in results
            append!(rows, x)
        end
    end
    CSV.write(joinpath(OUT, "continuous-study-portfolio-$(FIT_WINDOW).csv"), DataFrame(rows))
end

if abspath(PROGRAM_FILE) == @__FILE__
    BLAS.set_num_threads(1)
    p = panel(save_roster=false)
    w = study_window(p, FIT_WINDOW)
    continuous_portfolio(p, w, fit_models(w.data))
end
