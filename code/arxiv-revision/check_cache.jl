include("Revision.jl")
using .Revision, JumpHMM, JLD2, TOML

u=load(joinpath(Revision.DATA,"universe.jld2"))
cached=load(joinpath(Revision.DATA,"marginals.jld2"))["marginals"]
for (j,ticker) in enumerate(u["tickers"])
    fresh=JumpHMM.fit(JumpHMM.JumpHiddenMarkovModel,u["prices"][:,j];N=100,ν=5.0,rf=0.0)
    old=cached[ticker]
    @assert fresh.transition≈old.transition ticker
    @assert fresh.stationary≈old.stationary ticker
    @assert fresh.partition.boundaries≈old.partition.boundaries ticker
    @assert all(fresh.emissions[k].μ≈old.emissions[k].μ && fresh.emissions[k].σ≈old.emissions[k].σ for k in 1:100) ticker
end
open(joinpath(Revision.OUT,"cache-agreement.toml"),"w") do io
    TOML.print(io,Dict("full_return_fits_checked"=>length(cached),"mismatches"=>0,
        "package_version"=>string(pkgversion(JumpHMM))))
end
println("All $(length(cached)) cached full-return fits agree with fresh 0.4.1 fits.")
