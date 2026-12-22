# Build and simulate the general factor model with the package alone. ARGS: folder, window, markets.
cd(joinpath(@__DIR__, "..", "..")); include(joinpath(pwd(), "factor_generators.jl")); BLAS.set_num_threads(1)
const DIR = ARGS[1]; const W = ARGS[2]; const N = parse(Int, ARGS[3]); println(pathof(JumpHMM))
p = panel(save_roster=false); complete = findall(c -> all(isfinite, c), eachcol(p.G)); h = sector_holdings(p.tickers, p.labels, complete); labels = p.labels[h]
if W == "fixed"
    D = (growth_rates=p.G, market_growth_rates=p.market, economic_factors=p.x, sector=p.labels); sel = h; train = p.G[:, h]
    tests = [("Training", train), ("2025 (2016-24 fit)", p.H[:, h]), ("2026", panel_2026(p.tickers)[1][:, h])]
else
    tr, tst, _ = rolling_window(p, training_closes(), complete, parse(Int, W)); sel = [only(findall(==(i), complete)) for i in h]
    D = (growth_rates=p.G[tr, complete], market_growth_rates=p.market[tr], economic_factors=p.x[tr, :], sector=p.labels[complete]); train = D.growth_rates[:, sel]; tests = [(W, tst[:, sel])]
end
cutoff = quantile(basket_holding_period_changes(train), .05); ksum(g, k) = [sum(view(g, t:t+k-1)) for t in 1:length(g)-k+1]; vr(g, k) = var(ksum(g, k)) / (k * var(g))
function scores(G, ref)
    b = basket_scores(G, ref, cutoff); g = basket_log_growth(G); s = 100 .* ksum(g, 21)
    (; b.within_error, b.across_error, b.joint, b.signed1, b.magnitude1, b.signed, b.magnitude, kurt=b.excess_kurtosis, vol=100*std(g)*sqrt(252), mean21=mean(s), sd21=std(s), vr21=vr(g,21), vr63=vr(g,63), q01=quantile(s,.01), q05=quantile(s,.05), q50=quantile(s,.5), q95=quantile(s,.95), q05_63=quantile(100 .* ksum(g,63),.05))
end
# Keep the 44 holdings of a fitted model.
hold(f) = MyGeneralFactorModel(f.sectors, f.Θ[:, sel], f.Δ[:, sel], f.μ, f.A, f.Z, f.U[:, sel], f.factor_models, f.own_models[sel], f.Δt, f.factor_reversals, f.own_reversals[sel])
rows = NamedTuple[]; settings = NamedTuple[]
for (name, reversal) in (("replay", false), ("replay+reversal", true))
    t0 = time(); full = JumpHMM.build(MyGeneralFactorModel, merge(D, (; reversal, replay=true))); println(name, " build seconds ", round(time() - t0; digits=1))
    jldsave(joinpath(DIR, "package-$W-$(reversal ? "both" : "replay").jld2"); model=full)
    for (g, m) in enumerate(vcat(full.factor_models, full.own_models)); push!(settings, (; window=W, model=name, series=g, m.N_buffer, m.p_replay)); end
    reversal && push!(settings, (; window=W, model="kappa/rho factors, own", series=0, N_buffer=0, p_replay=full.factor_reversals[1].κ)) 
    reversal && println("factor κ ρ ", (full.factor_reversals[1].κ, full.factor_reversals[1].ρ), " residual κ ρ ", (full.own_reversals[sel[1]].κ, full.own_reversals[sel[1]].ρ))
    for jumps in (false, true)
        f = deepcopy(hold(full)); for m in vcat(f.factor_models, f.own_models); m.ϵ = jumps ? 1e-4 : 0.0; m.λ = 100.0; end
        for (ti, (period, G)) in enumerate(tests)
            ref = basket_reference(G, labels); name == "replay" && !jumps && push!(rows, (; window=period, model="Observed", r=0, scores(G, ref)...)); out = Vector{Any}(undef, N)
            Threads.@threads for r in 1:N; out[r] = (; window=period, model=name * (jumps ? " jumps" : ""), r, scores(JumpHMM.sample_dependence(f, size(G, 1); seed=1_000_000ti + r).G, ref)...); end
            append!(rows, out)
        end
    end
end
CSV.write(joinpath(DIR, "package-$W.csv"), DataFrame(rows)); CSV.write(joinpath(DIR, "package-settings-$W.csv"), DataFrame(settings))
