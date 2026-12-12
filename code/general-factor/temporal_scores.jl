# Pearson correlation between the overlapping segments at each trading-day lag.
function lag_correlations(series)
    return [cor(view(series, 1:length(series)-k), view(series, k+1:length(series))) for k in 1:25]
end

function record_autocorrelations!(rows, window, model, seed, ticker, growth)
    signed = lag_correlations(growth)
    magnitude = lag_correlations(abs.(growth))
    excess = kurtosis(growth)
    for lag in eachindex(signed)
        push!(rows, (; window, model, seed, ticker, lag, signed=signed[lag],
            magnitude=magnitude[lag], excess_kurtosis=excess))
    end
end

function record_four_assets!(rows, window, model, seed, growth)
    for (column, ticker) in enumerate(("SPY", "NVDA", "JNJ", "JPM"))
        record_autocorrelations!(rows, window, model, seed, ticker, view(growth, :, column))
    end
end
