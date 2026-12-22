# Grid over buffer length and replay probability for every series in one training window.
cd(joinpath(@__DIR__, "..", "..")); include(joinpath(pwd(), "factor_generators.jl")); include(joinpath(pwd(), "replay_rule.jl")); BLAS.set_num_threads(1)
const DIR = ARGS[1]; W = ARGS[2]; f = load(joinpath(DIR, "fit-$W.jld2")); T = length(f["series"][1]); use = [1:16; 16 .+ f["held"]]
hmm(x) = JumpHMM.build(MyJumpHiddenMarkovModel, (growth_rates=x, number_of_states=100, ν=5.0, ϵ=1e-4, λ=100.0))
X = [f["series"][k] .- mean(f["series"][k]) for k in use]; M = [hmm(x) for x in X]; obs = [StatsBase.autocor(abs.(x), 1:126) for x in X]
ns = [5, 10, 21, 42, 63, 126]; ps = [0, .2, .4, .5, .6, .7, .8, .85, .9, .95]; jobs = [(i, n, p) for i in eachindex(use) for n in ns for p in ps]; out = Vector{NamedTuple}(undef, length(jobs))
Threads.@threads for j in eachindex(jobs)
    (i, n, p) = jobs[j]; r = build_replay(M[i], n, p); c = mean(StatsBase.autocor(abs.(replay_path(M[i], r, 0.0, 1.0, T, 1000s + i).growth_rates), 1:126) for s in 1:40)
    out[j] = (; W, series=use[i], n, p, err=mean(abs.(c .- obs[i])))
end
CSV.write(joinpath(DIR, "replay1-$W.csv"), DataFrame(out))
if W == "fixed"
    y = X[1]; m = M[1]
    function parts(x); x = x .- mean(x); rv = [sqrt(mean(abs2, view(x, t:t+20))) for t in 1:length(x)-20]; s = [sum(view(x, t:t+20)) for t in 1:length(x)-20] ./ sqrt(21); c = StatsBase.autocor(abs.(x), 1:126)
        [std(x); quantile(rv, [.1, .5, .8, .95, .99]); quantile(s, .05); c[[1, 5, 25, 63]]; mean(abs.(c .- obs[1])); StatsBase.autocor(x, [1]); kurtosis(x)]; end
    t = DataFrame(measure=["sd", "rv10", "rv50", "rv80", "rv95", "rv99", "q05", "acf1", "acf5", "acf25", "acf63", "acfErr", "signed1", "kurt"], SPY=round.(parts(y); digits=2))
    for (n, p, jump) in [(21, 0, 0); [(n, p, 0) for n in (5, 10, 21, 42, 63) for p in (.7, .8, .9, .95)]; (21, .8, 1); (21, .9, 1); (42, .9, 1)]
        r = build_replay(m, n, p); v = Vector{Vector{Float64}}(undef, 300); Threads.@threads for i in 1:300; v[i] = parts(replay_path(m, r, jump * 1e-4, 100.0, T, i).growth_rates); end
        a = reduce(hcat, v); t[!, "n$n p$p" * (jump == 1 ? " jumps" : "")] = round.(vec(median(a; dims=2)); digits=2)
    end
    show(permutedims(t, 1); allrows=true, allcols=true); println()
    # Does replay leave the mix of daily states unchanged?
    for p in (0, .8, .9); q = replay_path(m, build_replay(m, 21, p), 0.0, 1.0, 2_000_000, 5); println("p=$p long-run sd ", round(std(q.growth_rates) / std(y); digits=3), "  largest change in any five-state share ", round(maximum(abs(mean(c .<= q.states .<= c + 4) - sum(m.stationary[c:c+4])) for c in 1:5:96); digits=4), "  tail share ", round(mean((q.states .<= 5) .| (q.states .>= 96)); digits=4)); end
end
