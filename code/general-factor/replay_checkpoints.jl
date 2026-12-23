# Both studies use the portfolio search seeds. The simulation seeds stay fixed.
const REPLAY_BASES = 5660:5759
const REPLAY_WINDOWS = ("Training", "2025", "2026")

"""Choose the searches to run and keep the saved fits outside the checkpoint directory."""
function search_range(mode, work, folder)

    # Reserve the Julia workers for independent searches and draws.
    BLAS.set_num_threads(1)
    @assert Threads.nthreads() <= 24 && mode in ("check", "run")
    mkpath(work)
    @assert realpath(work) != realpath(folder)
    return mode == "check" ? (5660:5660) : REPLAY_BASES
end

"""Verify both fitted settings at the given coordinate against the saved search."""
function check_setting(tuned, saved, key)

    # Recall width identifies which search supplied the buffer and probability.
    actual = (tuned.N_buffer, tuned.p_replay, tuned.N_recall)
    expected = (saved.N_buffer, saved.p_replay, saved.N_recall)
    @assert actual == expected (key, actual, expected)
end

"""Compare the complete key set and every numeric score with a first-seed reference."""
function check_scores(name, actual, expected, keys)

    # Sorting permits different worker schedules but no duplicate or missing draws.
    @assert Set(names(actual)) == Set(names(expected)) name
    sort!(actual, keys)
    sort!(expected, keys)
    @assert allunique(actual, keys) && actual[:, keys] == expected[:, keys] name
    largest = 0.0

    # Check unrounded values before publishing a checkpoint.
    for column in setdiff(propertynames(expected), keys)
        delta = maximum(abs.(actual[!, column] .- expected[!, column]))
        @assert delta <= 1e-10 (name, column, delta)
        largest = max(largest, delta)
    end
    println(name, " verified ", nrow(actual), " rows, maximum difference ", largest)
end

"""Read one first-seed reference without inferring numeric years as integers."""
function reference_table(name)

    # The half-year and pair files have no window column.
    return CSV.read(joinpath(OUT, name), DataFrame; types=Dict(:window => String), validate=false)
end

"""Publish the settings and scores together with one rename on the same filesystem."""
function publish_seed(stage, destination, started)

    # The directory becomes visible only after the last stream has closed.
    mv(stage, destination)
    elapsed = round(time() - started; digits=2)
    println(now(), " completed ", basename(destination), " in ", elapsed, " s")
    flush(stdout)
end
