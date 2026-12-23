# Score the observed daily log changes of the 44-stock portfolio with the same definitions as the simulated markets.
# Run from code/general-factor: julia --project=. experiments/replay-review-2026-12-23/observed_portfolio.jl run WORK FITS
include("common.jl")

"""Score the observed portfolio in every period of the generator comparison."""
function observed_portfolio()
    p = panel(save_roster=false)
    rows, daily = NamedTuple[], NamedTuple[]

    # The first growth rate of the training period ends on the second trading day of 2016.
    training = [d for d in load(PRICES, "dates") if Date(2016,1,1) <= d <= Date(2024,12,31)][2:end]
    for fit in ["fixed", "2021", "2022", "2023", "2024", "2025"], (window, G, _) in study_window(p, fit).periods

        # The rolling fit supplies the 2025 comparison, so skip the second copy of that year.
        if fit == "fixed" && window == "2025"
            continue
        end
        x = basket_log_growth(G)
        s = history_scores(x, zeros(25))
        years = window == "Training" ? year.(training) : fill(parse(Int, window), length(x))
        append!(daily, [(; window, day, year=years[day], log_change=x[day]) for day in eachindex(x)])
        push!(rows, (; window, s.days, large_days=s.large, s.eligible, repeated=s.repeats, large=100 * s.large / s.days,
            repeats=100 * s.repeats / s.eligible, blocks=length(1:21:s.days-20), calm=100 * s.calm, equal=100 * s.equal,
            s.volatility, s.signed1, s.magnitude1, s.vr21, s.q05, s.drawdown))
    end
    d = DataFrame(rows)
    CSV.write(joinpath(NEW, "portfolio-observed.csv"), d)
    CSV.write(joinpath(NEW, "portfolio-observed-daily.csv"), DataFrame(daily))
    show(d; allcols=true)
end

observed_portfolio()
