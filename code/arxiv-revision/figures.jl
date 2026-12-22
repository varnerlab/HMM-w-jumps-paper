# Figures 5 to 8 of the arXiv paper (redrawn November 16, 2026), in the style of the
# paper's Fig. 1 and Fig. 4 (code/spy-experiment/Fig4-Replot-SPY.jl): Plots.jl with the
# GR backend, a light gray panel, a box frame, and the same palette (observed data red,
# generators without jumps steel blue, generators with jumps navy).
#
# Inputs: the result CSV files in results/ and the small figure-data files that
# figure_data.jl writes to results/figdata/.
# Outputs: arxiv-paper/figs/revision/Fig-Revision-{Tails,Correlation,Clustering,Sectors}.pdf
#
# Run: julia --project=code/arxiv-revision code/arxiv-revision/figures.jl

using CSV, DataFrames, Statistics, StatsPlots, JLD2

const ROOT = @__DIR__
const RESULTS = joinpath(ROOT, "results")
const FIGDATA = joinpath(RESULTS, "figdata")
const DATA = normpath(joinpath(ROOT, "..", "downstream-evaluation", "data"))
const FIGS = normpath(joinpath(ROOT, "..", "..", "arxiv-paper", "figs", "revision"))

# palette of the paper's Fig. 4 -
const COLOR_OBSERVED = colorant"#e63946"   # observed data
const COLOR_NO_JUMPS = colorant"#457b9d"   # generator without jumps
const COLOR_JUMPS = colorant"#1d3557"      # generator with jumps
const COLOR_OTHER = colorant"#8d99ae"      # comparator without sector factors
const COLOR_MARKET = colorant"#2a9d8f"     # market layer by itself (Fig. 6)

# base style of the paper's Fig. 4 -
const BASESTYLE = (bg = "grey97", background_color_outside = "white", framestyle = :box,
    fg_legend = :transparent, xguidefontsize = 15, yguidefontsize = 15, titlefontsize = 15,
    tickfontsize = 12, legendfontsize = 11)

# short sector names for axis labels -
const SECTOR_SHORT = Dict("Communication Services" => "Communication",
    "Consumer Discretionary" => "Discretionary", "Consumer Staples" => "Staples",
    "Energy" => "Energy", "Financials" => "Financials", "Health Care" => "Health care",
    "Industrials" => "Industrials", "Information Technology" => "Technology",
    "Materials" => "Materials", "Real Estate" => "Real estate", "Utilities" => "Utilities",
    "between sectors" => "Between sectors")

"""
    save_figure(p, name)

Save the plot `p` as `name`.pdf in the paper's figure folder, and as `name`.png in
results/figdata/previews for quick checks.
"""
function save_figure(p, name::String)
    mkpath(FIGS)
    mkpath(joinpath(FIGDATA, "previews"))
    savefig(p, joinpath(FIGS, name * ".pdf"))
    savefig(p, joinpath(FIGDATA, "previews", name * ".png"))
    return nothing
end

"""
    figure_tails()

Fig. 5. (a) The distribution of the excess kurtosis of simulated SPY training-length paths,
jumps off and jump-active paths, with the observed value. (b) The probability of a loss
larger than x training standard deviations: the exact stationary law of the generator,
jumps off and on, the observed SPY losses, and a reference line with slope -5.
"""
function figure_tails()

    # (a) path kurtosis, SPY training-length paths -
    paths = CSV.read(joinpath(RESULTS, "single-paths.csv"), DataFrame)
    moments = CSV.read(joinpath(RESULTS, "observed-moments.csv"), DataFrame)
    spy = paths[(paths.ticker .== "SPY") .& (paths.window .== "training"), :]
    kurt_off = spy[spy.jumps .== false, :kurt]
    kurt_active = spy[(spy.jumps .== true) .& (spy.active .== true), :kurt]
    kurt_observed = moments[(moments.window .== "training") .& (moments.ticker .== "SPY"), :kurt][1]

    pa = plot(; legend = :topright, xlims = (0, 40), BASESTYLE...,
        xlabel = "Excess kurtosis of a path", ylabel = "Density",
        title = "(a) Path Kurtosis, SPY")
    stephist!(pa, kurt_off; bins = 0:1:40, normalize = :pdf, lw = 2.5, c = COLOR_NO_JUMPS,
        label = "Jumps off ($(length(kurt_off)) paths)")
    stephist!(pa, kurt_active; bins = 0:1:40, normalize = :pdf, lw = 2.5, c = COLOR_JUMPS,
        label = "With an episode ($(length(kurt_active)))")
    vline!(pa, [kurt_observed]; lw = 3.0, ls = :dash, c = COLOR_OBSERVED,
        label = "SPY observed, $(round(kurt_observed; digits = 2))")

    # (b) left tail, exact law and observed losses -
    exact = CSV.read(joinpath(RESULTS, "single-exact-tail.csv"), DataFrame)
    off = exact[(exact.ticker .== "SPY") .& (exact.jumps .== false), :]
    on = exact[(exact.ticker .== "SPY") .& (exact.jumps .== true), :]
    u = load(joinpath(DATA, "universe.jld2"))
    index = findfirst(==("SPY"), u["tickers"])
    g = u["growth_rates"][:, index]
    z = (g .- mean(g)) ./ std(g)
    losses = sort(-z[z .< -1.0]; rev = true)  # losses beyond one training SD, largest first
    rank_probability = zeros(length(losses))
    for k in 1:length(losses)
        rank_probability[k] = k / length(z)  # fraction of days with a loss at least this large
    end
    x_ref = [20.0, 100.0]
    y_ref = [3.0e-8, 3.0e-8 * (x_ref[2] / x_ref[1])^(-5)]

    pb = plot(; legend = :bottomleft, xscale = :log10, yscale = :log10,
        xlims = (1, 100), ylims = (1.0e-12, 0.3), BASESTYLE...,
        xticks = ([1, 2, 5, 10, 20, 50, 100], ["1", "2", "5", "10", "20", "50", "100"]),
        yticks = 10.0 .^ (-12:2:0),
        xlabel = "Loss threshold x (training SD)",
        ylabel = "Probability of a larger loss",
        title = "(b) Left Tail, SPY")
    plot!(pb, off.z, off.left; lw = 2.5, c = COLOR_NO_JUMPS, label = "Jumps off")
    plot!(pb, on.z, on.left; lw = 2.5, c = COLOR_JUMPS, ls = :dash, label = "Jumps on")
    scatter!(pb, losses, rank_probability; ms = 3.5, c = COLOR_OBSERVED, msw = 0,
        label = "Observed")
    plot!(pb, x_ref, y_ref; lw = 1.5, ls = :dot, c = :black, label = "Slope -5")

    p = plot(pa, pb; layout = (1, 2), size = (900, 380), bottom_margin = 5Plots.mm,
        left_margin = 3Plots.mm, right_margin = 5Plots.mm)
    save_figure(p, "Fig-Revision-Tails")
    return p
end

"""
    sector_boundaries(sectors) -> (edges, centers, names)

For stocks listed in sector order, the positions between sectors (`edges`), the middle
position of each sector (`centers`), and the sector names in order.
"""
function sector_boundaries(sectors::AbstractVector)
    edges = Float64[]
    centers = Float64[]
    names = String[]
    first_index = 1
    for k in 1:length(sectors)
        last_of_sector = false
        if k == length(sectors)
            last_of_sector = true
        elseif sectors[k + 1] != sectors[k]
            last_of_sector = true
        end
        if last_of_sector == true
            push!(centers, (first_index + k) / 2)
            push!(names, SECTOR_SHORT[sectors[k]])
            if k < length(sectors)
                push!(edges, k + 0.5)
            end
            first_index = k + 1
        end
    end
    return edges, centers, names
end

"""
    correlation_panel(C, edges, centers, names, title; colorbar)

One heatmap of the correlation matrix `C` (stocks in sector order), with white lines
between sectors and the sector names at the middle of each block.
"""
function correlation_panel(C, edges, centers, names, title; colorbar = false, ylabels = true)
    n = size(C, 1)
    ytick_labels = names
    if ylabels == false
        ytick_labels = fill("", length(names))
    end
    p = heatmap(1:n, 1:n, C; c = :viridis, clims = (0, 1), yflip = true, aspect_ratio = 1,
        xlims = (0.5, n + 0.5), ylims = (0.5, n + 0.5), framestyle = :box,
        colorbar = colorbar, colorbar_title = "Correlation",
        xticks = false, yticks = (centers, ytick_labels),
        tickfontsize = 11, titlefontsize = 15, colorbar_titlefontsize = 13,
        title = title, legend = false, background_color_outside = "white")
    for e in edges
        vline!(p, [e]; c = :white, lw = 0.6, label = "")
        hline!(p, [e]; c = :white, lw = 0.6, label = "")
    end
    return p
end

"""
    figure_correlation()

Fig. 6. Correlation matrices of the daily growth rates of the 378 stocks, in sector order:
(a) observed, 2014 to 2024; (b) one synthetic universe of the same length from the factor
model without jumps (training replication 1).
"""
function figure_correlation()
    order = CSV.read(joinpath(FIGDATA, "corr-order.csv"), DataFrame)
    C_obs = Matrix(CSV.read(joinpath(FIGDATA, "corr-observed.csv"), DataFrame))
    C_syn = Matrix(CSV.read(joinpath(FIGDATA, "corr-m0s0o0.csv"), DataFrame))
    edges, centers, names = sector_boundaries(order.sector)
    pa = correlation_panel(C_obs, edges, centers, names, "(a) Observed, 2014-2024")
    pb = correlation_panel(C_syn, edges, centers, names, "(b) One Synthetic Universe";
        colorbar = true, ylabels = false)
    l = grid(1, 2; widths = [0.43, 0.57])
    p = plot(pa, pb; layout = l, size = (900, 400), bottom_margin = 2Plots.mm,
        left_margin = 2Plots.mm, right_margin = 6Plots.mm)
    save_figure(p, "Fig-Revision-Correlation")
    return p
end

"""
    figure_clustering()

Fig. 6. The tradeoff of jump episodes for the composed stocks, shown as in the CHEME 5660
L13a SPY example: the stock paths that contain an episode (market, sector, or own layer)
against the factor model without jumps and the data, over every 2014-2024 production
replication. (a) Path excess kurtosis (bins of width one), with the medians of each group
and the observed median across stocks. (b) The ACF of |g|: the observed mean across
stocks, the mean over the stock paths without jumps, the mean and 5th to 95th percentiles
over the stock paths with an episode, and the 95% band for white noise. The teal line and
the thin red line show the market layer by itself, as in the L13a SPY example: the mean over
the market paths with an episode, and observed SPY.
"""
function figure_clustering()
    acf = CSV.read(joinpath(FIGDATA, "episodes-acf-training.csv"), DataFrame)
    histogram_ = CSV.read(joinpath(FIGDATA, "episodes-kurtosis-training.csv"), DataFrame)
    summary = CSV.read(joinpath(FIGDATA, "episodes-summary.csv"), DataFrame)
    training = summary[summary.window .== "training", :]
    median_off = training[training.group .== "no jumps", :median_kurt][1]
    median_active = training[training.group .== "all layers, with an episode", :median_kurt][1]
    median_observed = training[training.group .== "observed", :median_kurt][1]
    n_off = training[training.group .== "no jumps", :n_paths][1]
    n_active = training[training.group .== "all layers, with an episode", :n_paths][1]

    # (a) path kurtosis: fraction of paths per unit of kurtosis, drawn as steps -
    edges = [histogram_.left; histogram_.right[end]]
    share_off = histogram_.off ./ n_off
    share_active = histogram_.active ./ n_active
    pa = plot(; legend = :topright, BASESTYLE..., xlims = (0, 40), ylims = (0, 0.25),
        xlabel = "Excess kurtosis of a stock path", ylabel = "Density",
        title = "(a) Path Kurtosis")
    plot!(pa, edges, [share_off; share_off[end]]; seriestype = :steppost, lw = 2.5,
        c = COLOR_NO_JUMPS, label = "No jumps, median $(round(median_off; digits = 2))")
    plot!(pa, edges, [share_active; share_active[end]]; seriestype = :steppost, lw = 2.5,
        c = COLOR_JUMPS, label = "With an episode, median $(round(median_active; digits = 2))")
    vline!(pa, [median_observed]; lw = 3.0, ls = :dash, c = COLOR_OBSERVED,
        label = "Observed stocks, median $(round(median_observed; digits = 2))")

    # (b) ACF of |g| -
    band = 1.96 / sqrt(2766)  # 95% band for the autocorrelation of white noise, 2,766 days
    pb = plot(; legend = :topright, BASESTYLE..., xlims = (0, 253), ylims = (-0.05, 0.55),
        xlabel = "Lag (trading days)", ylabel = "ACF of |g|",
        title = "(b) Volatility Clustering")
    plot!(pb, acf.lag, acf.active_p05; fillrange = acf.active_p95, fillalpha = 0.22, lw = 0,
        c = COLOR_JUMPS, label = "")
    plot!(pb, acf.lag, acf.off_mean; lw = 2.0, ls = :dot, c = COLOR_NO_JUMPS, label = "Stocks, no jumps")
    plot!(pb, acf.lag, acf.active_mean; lw = 2.5, c = COLOR_JUMPS, label = "Stocks, with an episode")
    plot!(pb, acf.lag, acf.observed; lw = 3.0, ls = :dash, c = COLOR_OBSERVED, label = "Observed stocks")

    # (b) the market layer by itself, against observed SPY -
    plot!(pb, acf.lag, acf.market_active_mean; lw = 2.5, c = COLOR_MARKET,
        label = "Market layer, with an episode")
    plot!(pb, acf.lag, acf.spy_observed; lw = 1.2, c = COLOR_OBSERVED, label = "Observed SPY")
    hline!(pb, [band, -band]; lw = 1, ls = :dot, c = :black, label = "White-noise band")

    p = plot(pa, pb; layout = (1, 2), size = (900, 380), bottom_margin = 5Plots.mm,
        left_margin = 3Plots.mm, right_margin = 4Plots.mm)
    save_figure(p, "Fig-Revision-Clustering")
    return p
end

"""
    figure_sectors()

Fig. 8. For each sector, ordered by its observed within-sector correlation, and for pairs
in different sectors: (a) the mean pairwise correlation of daily growth rates and (b) the
fraction of days on which both stocks of a pair fall below their training first
percentile. Observed 2014-2024 values, the factor model without jumps, and generators
fitted to single-index residuals (no sector factors); 32 training-length replications.
"""
function figure_sectors()
    s = CSV.read(joinpath(FIGDATA, "sector-training.csv"), DataFrame)
    within = s[s.sector .!= "between sectors", :]
    between = s[s.sector .== "between sectors", :]
    within = sort(within, :observed_corr; rev = true)
    rows = vcat(within, between)
    names = String[]
    for name in rows.sector
        push!(names, SECTOR_SHORT[name])
    end
    y = collect(1.0:nrow(within))
    push!(y, nrow(within) + 1.5)  # a gap before the between-sector row
    yt = (y, names)

    pa = plot(; legend = false, BASESTYLE..., yflip = true, yticks = yt,
        ylims = (0.3, y[end] + 0.7), xlims = (0.1, 0.72),
        xlabel = "Mean pairwise correlation", title = "(a) Correlation")
    hline!(pa, [nrow(within) + 0.75]; lw = 1, c = :gray60, label = "")
    scatter!(pa, rows.residual_hmm_corr, y; m = :utriangle, ms = 7, c = COLOR_OTHER, msw = 0,
        label = "No sector factors")
    scatter!(pa, rows.m0s0o0_corr, y; m = :square, ms = 6, c = COLOR_NO_JUMPS, msw = 0,
        label = "Factor model, no jumps")
    scatter!(pa, rows.observed_corr, y; m = :circle, ms = 7, mc = :white, msc = COLOR_OBSERVED,
        msw = 2.5, label = "Observed, 2014-2024")

    pb = plot(; legend = false, BASESTYLE..., yflip = true, yticks = (y, fill("", length(y))),
        ylims = (0.3, y[end] + 0.7), xlims = (0.0, 0.75),
        xlabel = "Joint losses (% of days)", xticks = 0:0.2:0.6,
        title = "(b) Joint Losses")
    hline!(pb, [nrow(within) + 0.75]; lw = 1, c = :gray60, label = "")
    scatter!(pb, 100 .* rows.residual_hmm_joint, y; m = :utriangle, ms = 7, c = COLOR_OTHER, msw = 0)
    scatter!(pb, 100 .* rows.m0s0o0_joint, y; m = :square, ms = 6, c = COLOR_NO_JUMPS, msw = 0)
    scatter!(pb, 100 .* rows.observed_joint, y; m = :circle, ms = 7, mc = :white,
        msc = COLOR_OBSERVED, msw = 2.5)

    l = grid(1, 2; widths = [0.56, 0.44])
    p = plot(pa, pb; layout = l, size = (900, 400), bottom_margin = 4Plots.mm,
        left_margin = 2Plots.mm, right_margin = 5Plots.mm)
    save_figure(p, "Fig-Revision-Sectors")
    return p
end

figure_tails()
figure_correlation()
figure_clustering()
figure_sectors()
