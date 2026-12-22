cd(joinpath(@__DIR__, "..", "..")); include(joinpath(pwd(), "factor_generators.jl")); include(joinpath(pwd(), "replay_rule.jl")); BLAS.set_num_threads(1)
const DIR = ARGS[1]; const W = ARGS[2]; const N = parse(Int, ARGS[3]); const BURN = 300
f = load(joinpath(DIR, "fit-$W.jld2")); series = f["series"]; F = 16; held = f["held"]; use = [1:F; F .+ held]
rev = filter(r -> string(r.window) == W, CSV.read(joinpath(DIR, "reversal.csv"), DataFrame)); gt = filter(r -> string(r.window) == W, CSV.read(joinpath(DIR, "garch.csv"), DataFrame))
settings = severity_settings()
choice = filter(r -> string(r.window) == W, CSV.read(joinpath(DIR, "replay-choice.csv"), DataFrame))
function innovations(y0, r)
    y = y0 .- mean(y0); x = zeros(length(y) - 1); d = y[1]
    for t in 2:length(y); x[t-1] = y[t] - r.a * y[t-1] + r.kappa * d; d = r.rho * d + y[t]; end
    return x
end
function recolor(x, r)
    y = zeros(length(x)); d = 0.0; last = 0.0
    for t in eachindex(x); y[t] = r.a * last - r.kappa * d + x[t]; last = y[t]; d = r.rho * d + last; end
    return y
end
hmm(x) = JumpHMM.build(MyJumpHiddenMarkovModel, (growth_rates=x, number_of_states=100, ν=5.0, ϵ=1e-4, λ=100.0))
draw(kind, e, n, seed) = kind == :replay ? replay_path(e.model, e.own, 0.0, 1.0, n, seed).growth_rates :
    kind == :common ? replay_path(e.model, e.common, 0.0, 1.0, n, seed).growth_rates :
    kind == :jumps ? replay_path(e.model, e.own, 1e-4, 100.0, n, seed).growth_rates : kind == :original ? (Random.seed!(seed); vec(JumpHMM.simulate(e.model, n; number_of_paths=1).growth_rates)) :
    kind == :severity ? severity_path(e.model, e.rule, settings, n, seed).growth_rates : garch_path(kind == :t ? e.t : e.n, kind == :t, n, seed)
function prepare(k, treated)
    y = series[k] .- mean(series[k]); x = treated ? innovations(series[k], rev[k, :]) : y; m = hmm(x)
    g(s) = only(eachrow(filter(r -> r.series == k && r.treated == treated && r.student == s, gt)))
    c = only(eachrow(filter(r -> r.series == k, choice)))
    e = (; own=build_replay(m, c.n, c.p), common=build_replay(m, c.n_common, c.p_common), model=m, rule=fit_severity_rule(x), t=g(1), n=g(0), r=rev[k, :])
    long = Dict(kind => (z = draw(kind, e, 400_000, 77_000 + k); (mean(z), std(z))) for kind in (:replay, :common, :jumps))
    return (; e..., long, sd=std(x), offset=mean(series[k]))
end
raw = Vector{Any}(undef, length(use)); trt = similar(raw)
Threads.@threads for i in eachindex(use); raw[i] = prepare(use[i], false); trt[i] = prepare(use[i], true); end
part(r, t) = (a=t in (:lagone, :both) ? r.a : 0.0, kappa=t in (:slow, :both) ? r.kappa : 0.0, rho=r.rho)
ablation = Dict{Symbol,Vector{Any}}(t => Vector{Any}(undef, length(use)) for t in (:plain, :lagone, :slow, :both))
Threads.@threads for i in eachindex(use)
    for t in keys(ablation); r = part(rev[use[i], :], t); m = hmm(innovations(series[use[i]], r)); c = only(eachrow(filter(q -> q.series == use[i], choice))); ablation[t][i] = (; model=m, own=build_replay(m, c.n, c.p), r); end
end
# Without standardization the coordinate keeps the fitted mean, as in the published model.
rawmodels = [hmm(series[k]) for k in use]; rawrules = [fit_severity_rule(series[k]) for k in use]
function path(kind, treatment, i, days, seed)
    if haskey(ablation, treatment); e = ablation[treatment][i]; return recolor(replay_path(e.model, e.own, 0.0, 1.0, days + BURN, seed).growth_rates, e.r)[BURN+1:end] .+ mean(series[use[i]]); end
    if treatment == :raw && kind in (:original, :severity)
        return draw(kind, (; model=rawmodels[i], rule=rawrules[i]), days, seed)
    end
    e = treatment == :reversal ? trt[i] : raw[i]; n = days + BURN; x = draw(kind, e, n, seed)
    if kind in (:replay, :common, :jumps); (m, s) = e.long[kind]; x = (x .- m) .* (e.sd / s); end
    y = treatment == :reversal ? recolor(x, e.r) : x
    return y[BURN+1:end] .+ e.offset
end
L = vcat(f["Theta"][2:end, held], f["Delta"][:, held]); α = f["Theta"][1, held]; A = f["A"]; μ = f["mu"]; cutoff = quantile(basket_holding_period_changes(f["train"]), .05)
ksum(g, k) = [sum(view(g, t:t+k-1)) for t in 1:length(g)-k+1]; vr(g, k) = var(ksum(g, k)) / (k * var(g))
function scores(G, ref)
    b = basket_scores(G, ref, cutoff); g = basket_log_growth(G); s = 100 .* ksum(g, 21)
    (; b.within_error, b.across_error, b.joint, b.signed1, b.magnitude1, b.signed, b.magnitude, kurt=b.excess_kurtosis, vol=100*std(g)*sqrt(252), mean21=mean(s), sd21=std(s), vr21=vr(g,21), vr63=vr(g,63),
       q01=quantile(s,.01), q05=quantile(s,.05), q50=quantile(s,.5), q95=quantile(s,.95), q05_63=quantile(100 .* ksum(g,63),.05))
end
tests = [(W, f["test"])]
if W == "fixed"
    p = panel(save_roster=false); h = sector_holdings(p.tickers, p.labels, findall(c -> all(isfinite, c), eachcol(p.G))); tests = [("Training", f["train"]), ("2025 (2016-24 fit)", f["test"]), ("2026", panel_2026(p.tickers)[1][:, h])]
end
variants = [(:replay,:plain),(:replay,:lagone),(:replay,:slow),(:replay,:both)]
rows = NamedTuple[]
for (ti, (name, G)) in enumerate(tests)
    ref = basket_reference(G, f["labels"]); push!(rows, (; window=name, model="Observed", treatment="", r=0, scores(G, ref)...)); out = Vector{Any}(undef, N)
    Threads.@threads for r in 1:N
        res = NamedTuple[]
        for (kind, treatment) in variants
            X = hcat([path(kind, treatment, i, size(G, 1), (ti*100_000 + r) * 1_000_000_000 + use[i]) for i in eachindex(use)]...)
            S = (X[:, 1:F] * A' .+ μ') * L .+ α' .+ X[:, F+1:end]
            push!(res, (; window=name, model=string(kind), treatment=string(treatment), r, scores(S, ref)...))
        end
        out[r] = res
    end
    append!(rows, reduce(vcat, out))
end
CSV.write(joinpath(DIR, "contest4-$W.csv"), DataFrame(rows))
