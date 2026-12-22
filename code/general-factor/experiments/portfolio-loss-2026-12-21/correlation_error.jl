cd(joinpath(@__DIR__, "..", "..")); empty!(ARGS); include(joinpath(pwd(),"replay_common.jl")); BLAS.set_num_threads(1)
p = panel(save_roster=false); starts = [findfirst(isfinite,c)::Int for c in eachcol(p.G)]; Cref = overlap_correlations(p.G, starts); S = ENV["STUDY"]
err(C) = mean(abs(C[i,j]-Cref[i,j]) for j in 2:491 for i in 1:j-1); avg(C) = mean(C[i,j] for j in 2:491 for i in 1:j-1)
# population variance of a generator's ordinary days, without the reversal term
function popvar(m); w = m.p_replay > 0 ? JumpHMM.replay_distribution(m) : m.stationary; μ=m.emission_μ; σ=m.emission_σ; a=sum(w.*μ); sum(w .* ((μ .- a).^2 .+ σ.^2 .* 5/3)); end
println("fields ", fieldnames(MyJumpHiddenMarkovModel)); println("observed mean corr ", round(avg(Cref);digits=3))
for name in ("original","replay","both")
    f = load(joinpath(S,"general-fixed-$name.jld2"),"model"); f = name == "original" ? f : with_episodes(f, 0.0, 100.0)
    Cs = Vector{Any}(undef, 60); V = zeros(60,16); R = zeros(60)
    Threads.@threads for r in 1:60; x = JumpHMM.sample_dependence(f, 2263; seed=5660+r); Cs[r] = overlap_correlations(x.G, starts); Z = (x.factors .- f.μ') / UpperTriangular(Matrix(f.A')); V[r,:] = vec(var(Z;dims=1)); R[r] = median(var(x.U[:,i])/var(filter(isfinite,f.U[:,i])) for i in 1:491); end
    m = mean(Cs); e = err.(Cs)
    println("\n", name, ": median error ", round(median(e);digits=3), " (10-90 pct ", round.(quantile(e,[.1,.9]);digits=3), ")  error of the average matrix ", round(err(m);digits=3), "  mean corr ", round(avg(m);digits=3), " spread of mean corr ", round.(quantile(avg.(Cs),[.1,.5,.9]);digits=3))
    println("  market coordinate variance: mean ", round(mean(V[:,1]);digits=2), " 10-90 ", round.(quantile(V[:,1],[.1,.5,.9]);digits=2), " | other coordinates mean of means ", round(mean(mean(V[:,2:end];dims=1));digits=2), " median residual variance ratio ", round(mean(R);digits=2))
    println("  correlation of market variance with mean corr across markets ", round(cor(V[:,1], avg.(Cs));digits=2))
    println("  long-run coordinate variances ", round.([popvar(g) for g in f.factor_models];digits=2)); println("  N,p ", [(g.N_buffer,g.p_replay) for g in f.factor_models])
end
# How much does the observed market itself move? Mean pairwise correlation and market variance by calendar block of about two years.
for b in 1:4; r = (b-1)*565+1:min(b*565,2263); c = findall(==(1),starts); C = cor(p.G[r,c]); println("observed block ",b," mean corr ",round((sum(C)-length(c))/(length(c)*(length(c)-1));digits=3)," market var ratio ",round(var(p.market[r])/var(p.market);digits=2)); end
