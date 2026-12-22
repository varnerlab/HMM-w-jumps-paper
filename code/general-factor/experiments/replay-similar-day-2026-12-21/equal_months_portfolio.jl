cd(joinpath(@__DIR__, "..", "..")); empty!(ARGS); include(joinpath(pwd(),"replay_common.jl")); import JLD2
p = panel(save_roster=false); W3 = joinpath(ENV["SCR"],"study3"); W2 = joinpath(ENV["SCR"],"study2")
# Variance of a daily draw when the states have the long-run shares s: Student-t(5) noise has variance 5/3.
wvar(s, m) = sum(s .* (m.emission_μ.^2 .+ m.emission_σ.^2 .* 5/3)) - sum(s .* m.emission_μ)^2
perfect(m, o) = (c = deepcopy(m); c.N_buffer = o.N_buffer; c.p_replay = o.p_replay; c.N_recall = 0; c)
function JLD2.rconvert(::Type{MyJumpHiddenMarkovModel}, x::NamedTuple)
    m = MyJumpHiddenMarkovModel(); for k in keys(x); setfield!(m, k, x[k]); end; m.N_recall = 0; return m
end
old(file) = load(file, "model"; typemap=Dict("JumpHMM.MyJumpHiddenMarkovModel" => JLD2.Upgrade(MyJumpHiddenMarkovModel)))

s = study_window(p, "fixed"); y = Dict{String,Any}()
for (name, f) in (("imperfect", load(joinpath(W3,"general-fixed-both.jld2"),"model")), ("perfect", old(joinpath(W2,"general-fixed-both.jld2"))))
    f = with_episodes(keep_stocks(f, s.selected), 0.0, 100.0); out = Vector{Any}(undef, 100)
    Threads.@threads for r in 1:100
        G = JumpHMM.sample_dependence(f, 2263; seed=5660+r).G; eq(x) = holding_scores(x ./ 252).equal_months
        out[r] = (eq(252 .* basket_log_growth(G)), mean(eq(c) for c in eachcol(G)))
    end
    println(name, " equal-size months: portfolio ", round(mean(first.(out));digits=3), ", average stock ", round(mean(last.(out));digits=3))
end
X = s.data.growth_rates[:, s.selected]; println("observed average stock ", round(mean(holding_scores(c ./ 252).equal_months for c in eachcol(X));digits=3))
