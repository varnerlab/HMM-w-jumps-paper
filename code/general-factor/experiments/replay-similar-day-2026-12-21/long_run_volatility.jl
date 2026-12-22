cd(joinpath(@__DIR__, "..", "..")); empty!(ARGS); include(joinpath(pwd(),"replay_common.jl")); import JLD2
p = panel(save_roster=false); W3 = joinpath(ENV["SCR"],"study3"); W2 = joinpath(ENV["SCR"],"study2")
# Variance of a daily draw when the states have the long-run shares s: Student-t(5) noise has variance 5/3.
wvar(s, m) = sum(s .* (m.emission_μ.^2 .+ m.emission_σ.^2 .* 5/3)) - sum(s .* m.emission_μ)^2
perfect(m, o) = (c = deepcopy(m); c.N_buffer = o.N_buffer; c.p_replay = o.p_replay; c.N_recall = 0; c)
function JLD2.rconvert(::Type{MyJumpHiddenMarkovModel}, x::NamedTuple)
    m = MyJumpHiddenMarkovModel(); for k in keys(x); setfield!(m, k, x[k]); end; m.N_recall = 0; return m
end
old(file) = load(file, "model"; typemap=Dict("JumpHMM.MyJumpHiddenMarkovModel" => JLD2.Upgrade(MyJumpHiddenMarkovModel)))
rows = NamedTuple[]; hist = NamedTuple[]
for w in ["fixed","2021","2022","2023","2024","2025"]
    s = study_window(p, w); X = s.data.growth_rates[:, s.selected]; b = basket_log_growth(X); h = holding_scores(b)
    push!(hist, (; w, volatility=round(h.volatility;digits=1), q05=round(h.q05;digits=2)))
    f = load(joinpath(W3,"general-$w-both.jld2"),"model"); g = old(joinpath(W2,"general-$w-both.jld2"))
    ms = [f.factor_models; f.own_models[s.selected]]; os = [g.factor_models; g.own_models[s.selected]]; k = length(f.factor_models)
    base = [wvar(m.stationary, m) for m in ms]; imp = [wvar(JumpHMM.replay_distribution(m), m) for m in ms] ./ base; per = [wvar(JumpHMM.replay_distribution(perfect(m,o)), m) for (m,o) in zip(ms,os)] ./ base
    r(x) = round(x;digits=3)
    push!(rows, (; w, SPY_perfect=r(sqrt(per[1])), SPY_imperfect=r(sqrt(imp[1])), factors_perfect=r(sqrt(mean(per[1:k]))), factors_imperfect=r(sqrt(mean(imp[1:k]))), stocks_perfect=r(sqrt(mean(per[k+1:end]))), stocks_imperfect=r(sqrt(mean(imp[k+1:end]))), SPY_p=(os[1].p_replay, ms[1].p_replay), SPY_n=(os[1].N_buffer, ms[1].N_buffer), mean_p=(r(mean(o.p_replay for o in os)), r(mean(m.p_replay for m in ms)))))
end
println("Portfolio in the fit window"); show(DataFrame(hist); allrows=true); println("\n\nLong-run volatility with the buffer divided by the volatility without it"); show(DataFrame(rows); allcols=true, allrows=true); println()
