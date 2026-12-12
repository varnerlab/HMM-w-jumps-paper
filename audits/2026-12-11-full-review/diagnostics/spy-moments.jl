include(joinpath(@__DIR__, "paths.jl"))
using CSV, DataFrames, Dates, JLD2, JumpHMM, Statistics, StatsBase, LinearAlgebra
function calc()
 dates,g=jldopen(data_file("prices.jld2"),"r") do f
  dates=f["dates"]; rows=2016 .<= year.(dates) .<=2024; col=only(findall(==("SPY"),f["tickers"]))
  dates[rows],excess_growth_rates(f["close"][rows,col])
 end
 choice=only(eachrow(filter(:selected=>identity,CSV.read(experiment_file("results","spy-pareto-confirmation.csv"),DataFrame))))
 m=build(MyJumpHiddenMarkovModel,(growth_rates=g,number_of_states=100,ν=5.,ϵ=choice.epsilon,λ=choice.duration))
 s=JumpHMM.assign_states(m.boundaries,g)
 println("SPY distinct observed transition pairs ",length(unique(zip(s[1:end-1],s[2:end])))," state n min/median/max ",extrema(m.emission_n),", ",median(m.emission_n)," fallback ",sum(m.emission_fallback))
 for e in [0.,choice.epsilon]
     v=zeros(100); v[1:5].=.52/5;v[end-4:end].=.48/5
     lam=m.λ;q=-expm1(-lam);a=e*q
     w=a==0 ? m.stationary : (((I-(1-a)*m.transition')\v) -v+(lam/q)*v)/((1-a)/a+lam/q)
     b=m.emission_μ .-dot(w,m.emission_μ); scale=m.emission_σ
     v2=dot(w,b.^2+5/3*scale.^2)
     four=dot(w,b.^4+10*(b.*scale).^2+25*scale.^4)
     println("stationary e=",e," kappa=",four/v2^2-3," sd relative=",sqrt(v2/var(g)))
 end
 h=only(eachrow(CSV.read(experiment_file("results","garch-fit.csv"),DataFrame)))
 println("GARCH alpha+beta ",h.alpha+h.beta," fourth criterion ",3*h.alpha^2+2*h.alpha*h.beta+h.beta^2)
end
calc()
