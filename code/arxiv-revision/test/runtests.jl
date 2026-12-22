include("../Revision.jl")
using .Revision, Test, JumpHMM, Statistics, Distributions, Random

@testset "Jump law, tails and scientific accounting" begin
    @test pkgversion(JumpHMM)==v"0.4.1"
    rng=Xoshiro(117)
    prices=100 .* exp.(vcat(0,cumsum(0.01 .* randn(rng,4000))))
    m=JumpHMM.fit(JumpHMM.JumpHiddenMarkovModel,prices;N=10)
    on=Revision.jump_model(m,true)
    # A jump changes mixing weights, not the positive component scales or nu.
    @test on.emissions===m.emissions
    for mod in [m,on]
        w=Revision.stationary_weights(mod)
        @test minimum(w)>-1e-10
        @test sum(w)≈1
        x=1e4*std(JumpHMM.excess_growth_rates(prices))
        ratio=Revision.mixture_sf(mod,2x)/Revision.mixture_sf(mod,x)
        @test -log2(ratio)≈mod.ν atol=1e-3
    end
    j=JumpHMM.JumpParameters(.04,8.;p_neg=.52,N_tail=2)
    frequent=JumpHMM.JumpHiddenMarkovModel(m.partition,m.transition,m.emissions,m.stationary,j,m.ν,m.rf,m.dt)
    w=Revision.stationary_weights(frequent)
    p=JumpHMM.simulate(frequent,300_000;n_paths=1,seed=220).paths[1]
    observed=[mean(p.states.==i) for i in 1:10]
    @test maximum(abs.(observed.-w))<.012
    @test mean(p.jumps)≈j.ϵ*j.λ/(1-j.ϵ*(-expm1(-j.λ))+j.ϵ*j.λ) atol=.01
    # A finite heavy-tailed mixture need not have the same kurtosis at different weights.
    wtail=fill(0.,10); wtail[1]=.52;wtail[end]=.48
    @test isfinite(Revision.mixture_moments(m,wtail).kurt)
    @test Revision.mixture_sf(m,1e5,wtail)>0
end

if isfile(joinpath(Revision.OUT,"fit.jld2"))
    using JLD2
    @testset "Residual fit and package composition" begin
        fit,inp=Revision.fit_revision();m=fit.models["m0s0o0"]
        G=JumpHMM.excess_growth_rates(inp.prices)
        E=G[:,2:end].-reshape(m.α,1,:).-G[:,1]*m.β'
        sf=JumpHMM.sector_factors(E,inp.sectors)
        for i in eachindex(m.tickers)
            @test m.δ[i]^2*var(sf.F[:,m.sector_index[i]])+m.ψ[i]^2*m.σ²_u[i]≈var(E[:,i]) rtol=1e-9
        end
        d=JumpHMM.sample_draws(m,300;seed=845)
        a=JumpHMM.compose(m,d)
        @test a.G[:,1]≈m.α[1].+m.β[1].*d.g_m.+m.δ[1].*d.F[:,m.sector_index[1]].+m.ψ[1].*(d.E[:,1].-m.ε_center[1])
        @test !any(a.name_jumps)
        @test all(isfinite,a.G)
        md=fit.models["m0s0o0_drift"]
        @test all(md.ψ.<m.ψ)
        @test_throws ArgumentError JumpHMM.own_scale(1.,1.,2.;ticker="test")
    end
end

open(joinpath(Revision.OUT,"test-status.toml"),"w") do io
    Revision.TOML.print(io,Dict("passed"=>true,"fit_checks_executed"=>isfile(joinpath(Revision.OUT,"fit.jld2")),
        "test_source_sha256"=>bytes2hex(Revision.SHA.sha256(read(@__FILE__))),
        "fit_sha256"=>isfile(joinpath(Revision.OUT,"fit.jld2")) ? bytes2hex(Revision.SHA.sha256(read(joinpath(Revision.OUT,"fit.jld2")))) : "not fitted"))
end
