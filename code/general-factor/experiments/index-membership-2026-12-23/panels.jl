# Build the price panel of each test year from the dated index lists and choose the portfolios.
include("../replay-review-2026-12-23/common.jl")
include("../../portfolio_refresh.jl")

const HERE = @__DIR__
const TEST_YEARS = 2021:2026
const PORTFOLIO_COUNT = 21 # the manuscript's order of the tickers and 20 others

# The adjusted price series of these symbols are not joined across a merger, spin-off, share-class distribution or long
# halt, so each history starts on the day given. The first seven are the restarts of the manuscript's price file.
const RESTARTS = Dict("RTX" => Date(2020,4,3), "APTV" => Date(2017,12,5), "EQT" => Date(2018,11,13), "SW" => Date(2016,5,16),
    "EXE" => Date(2021,2,10), "DOW" => Date(2019,4,2), "SMCI" => Date(2020,1,14), "WRK" => Date(2016,5,16), "UA" => Date(2016,4,8))

"""Read the downloaded closes as a matrix with one row for each trading day and one column for each symbol."""
function read_closes()
    table = CSV.read(joinpath(WORK, "closes.csv"), DataFrame; types=Dict(:ticker => String), missingstring=nothing)
    dates = sort(table.date[table.ticker .== "SPY"])
    tickers = sort(unique(table.ticker))
    row = Dict(d => i for (i, d) in enumerate(dates))
    column = Dict(t => j for (j, t) in enumerate(tickers))
    closes = fill(NaN, length(dates), length(tickers))
    for d in eachrow(table)
        # A day without trades repeats the last close, so the day counts as missing here.
        if d.volume > 0
            closes[row[d.date], column[d.ticker]] = d.close
        end
    end
    for (t, day) in RESTARTS
        closes[dates .< day, column[t]] .= NaN
    end
    return (; dates, tickers, closes)
end

"""Fill gaps of at most LONGEST_FILL days with the preceding close, and leave longer gaps and the days after the last trade empty."""
function fill_short_gaps(closes)
    filled = copy(closes)
    for c in eachcol(filled)
        for t in 2:length(c)
            if !isfinite(c[t]) && isfinite(c[t-1])
                next = findnext(isfinite, c, t)
                if !isnothing(next) && next - t <= LONGEST_FILL
                    c[t:next-1] .= c[t-1]
                end
            end
        end
    end
    return filled
end

"""Name of the index list that gives the stocks of one test year."""
function list_name(list, test_year)
    lists = ["2020-12-31", "2021-12-31", "2022-12-30", "2023-12-29", "2024-12-31", "2025-12-31"]
    return list == "november" ? "2021-11-15" : lists[test_year-2020]
end

"""Rows of the closes in the five fitting years and in the test year."""
function year_rows(dates, test_year)
    training = findall(d -> test_year - 5 <= year(d) < test_year, dates)
    test = findall(d -> year(d) == test_year, dates)
    return training, test
end

"""Eligible stocks, their sectors and closes, and the 21 portfolios of one test year."""
function choose_stocks(prices, list, test_year)
    lists = CSV.read(joinpath(HERE, "results", "index-lists.csv"), DataFrame; types=Dict(:ticker => String, :list => String), missingstring=nothing)
    members = sort(lists[lists.list .== list_name(list, test_year), :], :ticker)
    column = Dict(t => j for (j, t) in enumerate(prices.tickers))
    closes = fill_short_gaps(prices.closes[:, [column[t] for t in members.ticker]])
    training, test = year_rows(prices.dates, test_year)
    eligible = [i for i in 1:nrow(members) if all(isfinite, closes[training, i]) && isfinite(closes[first(test), i])]
    tickers, labels = members.ticker[eligible], String.(members.sector[eligible])
    portfolios = Vector{Int}[]
    for k in 0:PORTFOLIO_COUNT-1
        prefix = k == 0 ? "JumpHMM-5660/" : "JumpHMM-5660/$k/"
        push!(portfolios, sector_holdings(tickers, labels, collect(eachindex(tickers)); prefix))
    end
    return (; members=nrow(members), tickers, labels, closes=closes[:, eligible], training, test, portfolios)
end
