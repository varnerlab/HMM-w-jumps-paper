# Find what produced the largest excess kurtoses among the 1,000 training markets of Student-t GARCH with the reversal term.
# Run from code/general-factor after rosters_garch.py:
# julia --project=. experiments/replay-review-2026-12-23/garch_extremes.jl run WORK FITS
include("common.jl")

"""Repeat the ten markets with the largest excess kurtosis and describe the most extreme day of each."""
function garch_extremes()
    BLAS.set_num_threads(1)
    saved = CSV.read(joinpath(OUT, "generator-study-portfolio-fixed.csv"), DataFrame; types=Dict(:window => String))
    saved = saved[(saved.window .== "Training") .& (saved.model .== "t-GARCH") .& saved.reversal, :]
    sort!(saved, :excess_kurtosis; rev=true)

    # Hold the 44 stocks of the portfolio, with the 60 GARCH fits to their coordinates and residuals.
    p = panel(save_roster=false)
    w = study_window(p, "fixed")
    f = keep_stocks(load(joinpath(FITS, "general-fixed-both.jld2"), "model"), w.selected)
    table = CSV.read(joinpath(WORK, "reversal-parts-garch.csv"), DataFrame; types=Dict(:fit => String, :part => String))
    fits = collect(eachrow(sort(table[(table.fit .== "fixed") .& (table.part .== "both") .& table.student, :], :series)))
    reversals = [f.factor_reversals; f.own_reversals]
    names = [["SPY"; ["economic $i" for i in 1:4]; ["sector $i" for i in 1:11]]; p.tickers[w.selected]]
    days = size(p.G, 1)
    rows = NamedTuple[]
    for market in eachrow(saved[1:10, :])

        # Draw the 60 series from the seeds of the original study.
        paths = zeros(days, 60)
        for k in 1:60
            dropped = JumpHMM._reversal_start_days(reversals[k])
            shocks = garch_path(fits[k], true, dropped + days, market.seed * 1_000_000_000 + k)
            paths[:, k] = JumpHMM.add_reversal(reversals[k], shocks)[dropped+1:end]
        end
        G, _ = combine_market(f, paths[:, 1:16], paths[:, 17:end])
        daily = basket_log_growth(G)
        @assert isapprox(kurtosis(daily), market.excess_kurtosis; rtol=1e-6)

        # Share of the fourth central moment that comes from the single most extreme day.
        fourth = (daily .- mean(daily)) .^ 4
        day = argmax(fourth)
        size_of_moves = [abs(paths[day, k] - reversals[k].μ) / std(generator_series(f)[k]) for k in 1:60]
        k = argmax(size_of_moves)
        push!(rows, (; seed=market.seed, excess_kurtosis=market.excess_kurtosis, day, log_change=100 * daily[day], share=fourth[day] / sum(fourth),
            series=names[k], standard_deviations=size_of_moves[k], persistence=fits[k].alpha + fits[k].beta, nu=fits[k].nu))
    end
    d = DataFrame(rows)
    show(d; allrows=true, allcols=true)
    CSV.write(joinpath(NEW, "garch-extremes.csv"), d)
end

garch_extremes()
