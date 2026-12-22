# Separate the 21-day loss into how volatile each 21-day window is and how far it moves for its volatility.
cd(joinpath(@__DIR__, "..", "..")); include(joinpath(pwd(), "factor_generators.jl")); BLAS.set_num_threads(1)
const DIR = ARGS[1]; f = load(joinpath(DIR, "fit-fixed.jld2")); y = f["series"][1]; T = length(y); sd = std(y); st = severity_settings()
gt = CSV.read(joinpath(DIR, "garch.csv"), DataFrame); pick(s) = only(eachrow(filter(r -> string(r.window) == "fixed" && r.series == 1 && r.treated == 0 && r.student == s, gt)))
m = JumpHMM.build(MyJumpHiddenMarkovModel, (growth_rates=y, number_of_states=100, ν=5.0, ϵ=1e-4, λ=100.0)); rl = fit_severity_rule(y)
drift = mean(y); z0 = y .- drift
function parts(x)
    x = x .- mean(x); n = length(x) - 20
    rv = [sqrt(mean(abs2, view(x, t:t+20))) for t in 1:n]; s = [sum(view(x, t:t+20)) for t in 1:n] ./ sqrt(21); z = s ./ rv; hot = rv .>= quantile(rv, .8)
    [std(x); quantile(rv, [.1, .5, .8, .9, .95, .99]); quantile(s, .05); quantile(s, .05)/std(x); quantile(z, .05); quantile(z[hot], .05); std(z); std(z[hot]); mean(hot .& (s .< quantile(s, .05))) / .05]
end
names = ["sd","rv10","rv50","rv80","rv90","rv95","rv99","q05","q05/sd","z05","z05hot","sdz","sdz hot","share of tail in hot"]
sims = Dict("Original" => i -> (Random.seed!(i); vec(JumpHMM.simulate(m, T; number_of_paths=1).growth_rates)), "Severity" => i -> severity_path(m, rl, st, T, 1000i).growth_rates,
    "t-GARCH" => i -> garch_path(pick(1), true, T, i), "GARCH" => i -> garch_path(pick(0), false, T, i), "Shuffled" => i -> z0[randperm(Xoshiro(i), T)],
    "Real vol, random signs" => i -> abs.(z0) .* rand(Xoshiro(i), [-1.0, 1.0], T))
o = parts(z0) ; table = DataFrame(measure=names, Observed=round.(o; digits=2))
for k in ["Original", "Severity", "t-GARCH", "GARCH", "Shuffled", "Real vol, random signs"]
    v = Vector{Vector{Float64}}(undef, 300); Threads.@threads for i in 1:300; v[i] = parts(sims[k](i)); end
    a = reduce(hcat, v); table[!, k] = round.([median(a[j, :]) for j in 1:14]; digits=2); println(k, ": share of paths with q05 milder than observed ", round(mean(a[8, :] .> o[8]); digits=3))
end
show(table; allrows=true, allcols=true); println()
