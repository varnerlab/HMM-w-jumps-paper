using JLD2, DataFrames, CSV, Dates
jldopen(ARGS[1],"r") do f
    prices = DataFrame(f["close"], Symbol.(f["tickers"]))
    insertcols!(prices,1,:date=>f["dates"])
    CSV.write(ARGS[2],prices)
end
