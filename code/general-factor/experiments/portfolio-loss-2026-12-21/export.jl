cd(joinpath(@__DIR__, "..", "..")); include(joinpath(pwd(), "factor_generators.jl")); BLAS.set_num_threads(1)
p = panel(save_roster=false); complete = findall(c -> all(isfinite, c), eachcol(p.G)); h = sector_holdings(p.tickers, p.labels, complete)
closes = training_closes(); later, later_spy = panel_2026(p.tickers)
for w in ["fixed"; string.(2021:2025)]
    if w == "fixed"
        G, m, x, lab, sel, test = p.G, p.market, p.x, p.labels, h, p.H[:, h]
    else
        train, tst, _ = rolling_window(p, closes, complete, parse(Int, w))
        G, m, x, lab = p.G[train, complete], p.market[train], p.x[train, :], p.labels[complete]
        sel = [only(findall(==(i), complete)) for i in h]; test = tst[:, sel]
    end
    f = JumpHMM.build(MyGeneralFactorModel, (growth_rates=G, market_growth_rates=m, economic_factors=x, sector=lab))
    own = w == "fixed" ? collect(axes(G, 2)) : sel
    series = [[f.Z[:, j] for j in axes(f.Z, 2)]; [f.U[findfirst(isfinite, G[:, i]):end, i] for i in own]]
    held = w == "fixed" ? sel : collect(1:44)
    jldsave(joinpath(ARGS[1], "fit-$w.jld2"); series, A=f.A, mu=f.μ, Theta=f.Θ[:, own], Delta=f.Δ[:, own], held, train=G[:, sel], test, labels=p.labels[h])
    println(w, " ", size(G), " test ", size(test))
end
