cd(joinpath(@__DIR__, "..", "..")); empty!(ARGS); include(joinpath(pwd(),"replay_common.jl"))
p = panel(save_roster=false); g = p.market; f = load(joinpath(ENV["STUDY"],"single-fits.jld2"),"fits")[1]; m = f.ordinary; K = 100
# Replay a state within w places of the stored one, then mirror it with probability 1/2. States stay on the grid by reflection at the ends.
bounce(k) = k < 1 ? 1 - k : k > K ? 2K + 1 - k : k
function shares(w, q)
    J = zeros(K,K); for i in 1:K, d in -w:w; J[i, bounce(i+d)] += 1/(2w+1); end
    M = [Float64(j == K+1-i) for i in 1:K, j in 1:K]; P = q .* J * (I + M) ./ 2 .+ (1-q) .* m.transition
    x = [P' - I; ones(1,K)] \ [zeros(K); 1.0]; return x ./ sum(x)
end
const rowsT = [Categorical(m.transition[k,:]) for k in 1:K]
function path(n, q, w, days, seed)
    rng = Xoshiro(seed); warm = ceil(Int, 5n/(1-q)); b = [rand(rng, Categorical(m.stationary)) for _ in 1:n]; s = b[end]; o = 1; T5 = TDist(5.0); x = zeros(days); st = zeros(Int, days)
    sh = shares(w, q); shift = sum((sh .- m.stationary) .* m.emission_μ)
    for t in 1-warm:days
        if rand(rng) < q; s = bounce(b[rand(rng,1:n)] + rand(rng,-w:w)); rand(rng) < .5 && (s = K+1-s); else s = rand(rng, rowsT[s]); end
        b[o] = s; o = o == n ? 1 : o+1; t >= 1 && (x[t] = m.emission_μ[s] + m.emission_σ[s]*rand(rng,T5) - shift; st[t] = s)
    end
    return x, st
end
cv(x) = [std(abs.(x[t:t+20]))/mean(abs.(x[t:t+20])) for t in 1:21:length(x)-20]; sizes(s) = [length(unique(min.(s[t:t+20], K+1 .- s[t:t+20]))) for t in 1:21:length(s)-20]
q3(v) = round.(quantile(v,[.1,.5,.9]);digits=2); o = lag_correlations(abs.(g)); ref = score_reference(g); obs126 = StatsBase.autocor(abs.(g),1:126); h = holding_scores(g ./ 252)
println("SPY  sizes ", q3(sizes(JumpHMM.assign_states(m.boundaries,g))), " variation ", q3(cv(g)), " calm/typ/rough ", round.((h.calm,h.typical,h.rough);digits=2), " kurt ", round(kurtosis(g);digits=1), " q05 ", round(h.q05;digits=2))
grid = [(n,q,w) for w in (0,3,5,8,12) for n in (5,10,21,42) for q in (.7,.8,.85,.9,.95)]; tune = zeros(length(grid))
Threads.@threads for i in eachindex(grid); (n,q,w) = grid[i]; tune[i] = mean(abs.(mean(StatsBase.autocor(abs.(path(n,q,w,2263,5660+r)[1]),1:126) for r in 1:40) .- obs126)); end
for w in (0,3,5,8,12)
    id = [i for i in eachindex(grid) if grid[i][3]==w]; best = id[argmin(tune[id])]; (n,q,_) = grid[best]; runs = [path(n,q,w,2263,88000+r) for r in 1:100]; x = first.(runs); s = [holding_scores(y ./ 252) for y in x]; c = reduce(vcat, cv.(x))
    println("w=$w best n=$n p=$q tuning error ", round(tune[best];digits=3), " | clustering error ", round(median(score(y,ref).acf for y in x);digits=3), " sizes ", q3(reduce(vcat, sizes.(last.(runs)))), " variation ", q3(c), " flat ", round(mean(c .< .45);digits=3), " calm/typ/rough ", round.((median(z.calm for z in s),median(z.typical for z in s),median(z.rough for z in s));digits=2), " kurt ", round(mean(kurtosis.(x));digits=1), " KS ", round(median(score(y,ref).ks for y in x);digits=3), " vol ", round(median(z.volatility for z in s);digits=1), " q05 ", round(median(z.q05 for z in s);digits=2))
end
