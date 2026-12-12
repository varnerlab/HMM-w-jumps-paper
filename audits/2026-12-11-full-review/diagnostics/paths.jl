# Run from the paper's code/general-factor directory or set JUMPHMM_EXPERIMENT.
const experiment_dir = abspath(get(ENV, "JUMPHMM_EXPERIMENT", pwd()))
const price_data_dir = abspath(get(ENV, "JUMPHMM_PRICE_DATA",
    joinpath(experiment_dir, "../../..", "CHEME-4660-5660-Practicum-Fall-2026", "data")))
const audit_output_dir = abspath(get(ENV, "JUMPHMM_AUDIT_OUTPUT", @__DIR__))

experiment_file(parts...) = joinpath(experiment_dir, parts...)
data_file(parts...) = joinpath(price_data_dir, parts...)
function output_file(name)
    mkpath(audit_output_dir)
    return joinpath(audit_output_dir, name)
end
