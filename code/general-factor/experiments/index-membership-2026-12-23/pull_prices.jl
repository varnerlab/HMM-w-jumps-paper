# Download the daily total-return closes of every stock on the dated index lists. This script only reads market data.
# Run from code/general-factor with the environment of the practicum, which holds the Alpaca package:
# julia --project=../../../CHEME-4660-5660-Practicum-Fall-2026 --startup-file=no --threads=4 experiments/index-membership-2026-12-23/pull_prices.jl WORK
# The variable ALPACA_CREDENTIALS names the credentials file. The closes stay in WORK, because the data license does not allow publication.
using Alpaca, CSV, DataFrames, Dates

const WORK = ARGS[1]
const LISTS = joinpath(@__DIR__, "results", "index-lists.csv")
const FIRST_DAY = Date(2016, 1, 1)
const LAST_DAY = Date(2026, 11, 24) # last day of the manuscript's prices
const BATCH_SIZE = 20

# The package has no field for the date on which a symbol is looked up, so this type adds the date to the request.
struct DatedBars <: Alpaca.AbstractAlpacaStockDataEndpointModel
    bars::MyStockBarsEndpointModel
    asof::Date
end
Alpaca.url(base::String, m::DatedBars) = Alpaca.url(base, m.bars) * "&asof=$(m.asof)"
Alpaca._is_paginated(::DatedBars) = true
read_bars(_, body) = Alpaca._default_handler(MyStockBarsEndpointModel, body)

"""Return the daily bars of a batch of symbols as they were assigned on one date."""
function pull(client, symbols, asof)
    bars = MyStockBarsEndpointModel(symbols=symbols, timeframe="1Day", start=FIRST_DAY, finish=LAST_DAY,
        adjustment="all", feed="sip", limit=10000)
    for attempt in 1:4
        try
            return api(client, DatedBars(bars, asof); handler=read_bars)
        catch err
            println("attempt $attempt failed for $(first(symbols)): ", first(sprint(showerror, err), 200))
            sleep(5.0 * attempt)
        end
    end
    error("The batch that starts with $(first(symbols)) failed four times.")
end

client = load_client(ENV["ALPACA_CREDENTIALS"])
lists = CSV.read(LISTS, DataFrame; types=Dict(:ticker => String))

# Look up each symbol once, on the date of the latest list that contains the symbol.
latest = combine(groupby(lists, :ticker), :list => maximum => :asof)
push!(latest, ("SPY", Date(2025, 12, 31)))
batches = Tuple{Date,Vector{String}}[]
for d in groupby(latest, :asof), part in Iterators.partition(sort(d.ticker), BATCH_SIZE)
    push!(batches, (d.asof[1], collect(part)))
end
println(nrow(latest), " symbols in ", length(batches), " batches")
tables = Vector{DataFrame}(undef, length(batches))
Threads.@threads :dynamic for b in eachindex(batches)
    asof, symbols = batches[b]
    table = pull(client, symbols, asof)
    tables[b] = DataFrame(ticker=String.(table.symbol), asof=asof, date=Date.(table.timestamp), close=Float64.(table.close), volume=Float64.(table.volume))
    missed = setdiff(symbols, tables[b].ticker)
    isempty(missed) || println("no bars for ", missed, " on ", asof)
end
CSV.write(joinpath(WORK, "closes.csv"), reduce(vcat, tables))
