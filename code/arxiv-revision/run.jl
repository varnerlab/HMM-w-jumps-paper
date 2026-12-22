include("Revision.jl")
using TOML, SHA
mode=isempty(ARGS) ? "pilot" : only(ARGS)
mode in ["pilot","production"] || error("mode must be pilot or production")
provenance=joinpath(Revision.OUT,"run-provenance.toml")
if isfile(provenance)
    prior=TOML.parsefile(provenance)
    mode=="pilot" && prior["mode"]=="production" &&
        error("Production output exists. Use a separate revision directory for a new pilot.")
    files=Dict("manifest"=>joinpath(Revision.ROOT,"Manifest.toml"),
        "config"=>joinpath(Revision.ROOT,"config.toml"),"source"=>joinpath(Revision.ROOT,"Revision.jl"))
    for file in ["universe.jld2","marginals.jld2","marginals-residuals.jld2","SP500-Daily-OHLC-1-2-2025-to-12-31-2025.jld2"]
        files[file]=joinpath(Revision.DATA,file)
    end
    for (label,file) in files
        bytes2hex(sha256(read(file)))==prior["fingerprints"][label] ||
            error("Pinned $label changed. Preserve these results and start a new revision directory.")
    end
end
Revision.run_multi(mode)
