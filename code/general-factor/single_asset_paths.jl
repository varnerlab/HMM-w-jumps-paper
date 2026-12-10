const SINGLE_ASSET_PATHS = 100

# In the episode group, retain draws in seed order until the required number
# have a positive duration inside the observed window.
function single_asset_paths(consume, model, days; first_seed, require_episode)
    require_episode && (days < 2 || model.ϵ <= 0 || model.λ <= 0) &&
        throw(ArgumentError("the episode group requires a positive trigger rate, duration and two or more days"))
    !require_episode && model.ϵ != 0 &&
        throw(ArgumentError("the no-jump group requires a disabled trigger"))
    kept = attempted = 0
    while kept < SINGLE_ASSET_PATHS
        seed = first_seed + attempted
        attempted += 1
        path = JumpHMM.simulate(model, days; number_of_paths=1, seed)
        forced_days = count(path.episodes)
        if require_episode && forced_days == 0
            continue
        end
        @assert require_episode || iszero(forced_days)
        kept += 1
        consume(path, (; replicate=kept, candidate=attempted, seed, forced_days))
    end
    return attempted
end
