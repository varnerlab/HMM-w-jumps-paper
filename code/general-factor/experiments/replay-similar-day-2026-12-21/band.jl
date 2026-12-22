cd(joinpath(@__DIR__, "..", "..")); empty!(ARGS); include(joinpath(pwd(),"replay_common.jl"))
p = panel(save_roster=false); g = p.market; fits = load(joinpath(ENV["STUDY"],"single-fits.jld2"),"fits"); f = fits[1]
# Within each 21-day block: variation of |g| relative to its mean. Equal-sized moves give a low value.
cv(x) = [std(abs.(x[t:t+20]))/mean(abs.(x[t:t+20])) for t in 1:21:length(x)-20]
sizes(s, N=100) = [length(unique(min.(s[t:t+20], N+1 .- s[t:t+20]))) for t in 1:21:length(s)-20]
show3(v) = round.(quantile(v,[.1,.5,.9]);digits=2)
st = JumpHMM.assign_states(f.ordinary.boundaries, g)
println("SPY                 size variation in a month (10/50/90 pct) ", show3(cv(g)), "  share of months below 0.45: ", round(mean(cv(g) .< .45);digits=3), "  distinct move sizes in 21 days ", show3(sizes(st)))
base = f.replay
for (name, N, q) in (("no buffer",10,0.0),("replay n=10 p=.8",10,.8),("n=21 p=.8",21,.8),("n=42 p=.85",42,.85),("n=63 p=.9",63,.9),("n=126 p=.95",126,.95))
    m = deepcopy(base); m.N_buffer=N; m.p_replay=q; r = JumpHMM.simulate(m, 2263; number_of_paths=60, seed=1); x=r.growth_rates; c = reduce(vcat, cv.(eachcol(x))); z = reduce(vcat, sizes.(eachcol(r.states)))
    A = mean(lag_correlations(abs.(y)) for y in eachcol(x)); o = lag_correlations(abs.(g))
    println(rpad(name,20), "size variation ", show3(c), "  share below 0.45: ", round(mean(c .< .45);digits=3), "  distinct sizes ", show3(z), "  clustering error of mean curve (25 lags) ", round(mean(abs.(A .- o));digits=3), " kurtosis ", round(mean(kurtosis.(eachcol(x)));digits=1))
end
