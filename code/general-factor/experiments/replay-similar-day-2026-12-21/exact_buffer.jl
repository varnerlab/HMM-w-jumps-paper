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
function path(n, q, w, exact, days, seed)
    rng = Xoshiro(seed); warm = ceil(Int, 5n/(1-q)); b = [rand(rng, Categorical(m.stationary)) for _ in 1:n]; s = b[end]; o = 1; T5 = TDist(5.0); x = zeros(days); st = zeros(Int, days)
    sh = shares(w, q); shift = sum((sh .- m.stationary) .* m.emission_μ)
    for t in 1-warm:days
        if rand(rng) < q
            past = b[rand(rng,1:n)]; rand(rng) < .5 && (past = K+1-past); s = bounce(past + rand(rng,-w:w)); b[o] = exact ? past : s
        else
            s = rand(rng, rowsT[s]); b[o] = s
        end
        o = o == n ? 1 : o+1; t >= 1 && (x[t] = m.emission_μ[s] + m.emission_σ[s]*rand(rng,T5) - shift; st[t] = s)
    end
    return x, st
end
cv(x) = [std(abs.(x[t:t+20]))/mean(abs.(x[t:t+20])) for t in 1:21:length(x)-20]; sizes(s) = [length(unique(min.(s[t:t+20], K+1 .- s[t:t+20]))) for t in 1:21:length(s)-20]
q3(v) = round.(quantile(v,[.1,.5,.9]);digits=2); o = lag_correlations(abs.(g)); ref = score_reference(g); obs126 = StatsBase.autocor(abs.(g),1:126); h = holding_scores(g ./ 252)
println("SPY  sizes ", q3(sizes(JumpHMM.assign_states(m.boundaries,g))), " variation ", q3(cv(g)), " calm/typ/rough ", round.((h.calm,h.typical,h.rough);digits=2), " kurt ", round(kurtosis(g);digits=1), " q05 ", round(h.q05;digits=2))

# With an exact buffer the long-run shares have no short formula here, so use a long path for the average shift.
grid = [(n,q,w,e) for (w,e) in ((0,true),(5,true),(8,true),(12,true),(8,false)) for n in (5,10,21,42) for q in (.6,.7,.8,.85,.9,.95)]; tune = zeros(length(grid))
Threads.@threads for i in eachindex(grid); (n,q,w,e) = grid[i]; tune[i] = mean(abs.(mean(StatsBase.autocor(abs.(path(n,q,w,e,2263,5660+r)[1]),1:126) for r in 1:40) .- obs126)); end
for (w,e) in ((0,true),(5,true),(8,true),(12,true),(8,false))
    id = [i for i in eachindex(grid) if grid[i][3]==w && grid[i][4]==e]; best = id[argmin(tune[id])]; (n,q,_,_) = grid[best]
    runs = Vector{Any}(undef,200); Threads.@threads for r in 1:200; runs[r] = path(n,q,w,e,2263,88000+r); end
    x = first.(runs); z = [holding_scores(y ./ 252) for y in x]; m(k) = round(median(getfield.(z,k));digits=2); L = path(n,q,w,e,1_000_000,1)[1]
    println("w=$w exact buffer=$e n=$n p=$q tuning error ", round(tune[best];digits=3), " | clustering ", round(median(score(y,ref).acf for y in x);digits=3), " sizes ", q3(reduce(vcat, sizes.(last.(runs)))), " equal months ", round(mean(getfield.(z,:equal_months));digits=3), " size_low ", m(:size_low), " calm/typ/rough ", (m(:calm),m(:typical),m(:rough)), " kurt ", round(mean(kurtosis.(x));digits=1), " KS ", round(median(score(y,ref).ks for y in x);digits=3), " vol ", m(:volatility), " long-run vol ", round(100*std(L)/sqrt(252);digits=1), " q05 ", m(:q05))
end
