# Choose the portfolios and list every chosen stock that stops trading during its test year. No loss is computed here.
# julia --project=. experiments/index-membership-2026-12-23/choose.jl choose WORK FITS
include("panels.jl")

prices = read_closes()
chosen, stopped, counts = NamedTuple[], NamedTuple[], NamedTuple[]
for (list, years) in (("yearly", 2021:2026), ("november", 2022:2026)), test_year in years
    w = choose_stocks(prices, list, test_year)
    push!(counts, (; list, test_year, members=w.members, eligible=length(w.tickers), smallest_sector=minimum(count(==(s), w.labels) for s in unique(w.labels))))
    for (k, portfolio) in enumerate(w.portfolios), i in portfolio
        push!(chosen, (; list, test_year, portfolio=k-1, ticker=w.tickers[i], sector=w.labels[i]))
        last_day = findlast(isfinite, w.closes[w.test, i])
        if last_day < length(w.test)
            push!(stopped, (; list, test_year, portfolio=k-1, ticker=w.tickers[i], last_close=prices.dates[w.test[last_day]]))
        end
        # A missing close followed by later closes would be a gap and not an end of trading.
        @assert all(isfinite, w.closes[w.test[1:last_day], i])
    end
end
CSV.write(joinpath(HERE, "results", "portfolios.csv"), DataFrame(chosen))
CSV.write(joinpath(WORK, "stopped.csv"), DataFrame(stopped))
println(DataFrame(counts))
s = DataFrame(stopped)
show(sort(combine(groupby(s, [:ticker, :last_close]), :portfolio => (x -> 0 in x) => :main, nrow => :uses), :last_close); allrows=true)
