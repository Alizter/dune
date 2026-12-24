# Reduce the events of `dune trace cat` to the timings that
# ci/test-timings.jq reports. Run with `jq -n`; $id is the ID of the CI job.
#
# Events with a digest come from a Dune run inside a test, so they are not
# tests of this repository. Times are in seconds.

def test_name: sub("^_build/[^/]+/"; "") | sub("/run\\.t$"; "");

reduce (inputs | select(.args.digest == null)) as $e
  ( { id: ($id | tonumber? // null), targets: [], seconds: null, processes: null, tests: {} }
  ; if $e.cat == "config" and $e.name == "init" then
      .targets = [ $e.args.argv[] | strings | select(startswith("@")) ]
    elif $e.cat == "build" and $e.name == "build-finish" then
      .seconds = $e.dur
      | .processes = $e.args.process_times.count
    elif $e.cat == "process" and $e.name == "finish" then
      .tests[$e.args.name] +=
        { seconds: $e.dur
        , cpu:
            # Not available on Windows.
            ($e.args.rusage
             | if .user_cpu_time == null then null
               else (.user_cpu_time + .system_cpu_time) / 1e9
               end)
        }
    elif $e.cat == "cram" then
      .tests[$e.args.test | test_name].slowest =
        ($e.args.commands
         | max_by(.real)
         | if . == null then null
           else { command: .command[0], seconds: (.real / 1e9) }
           end)
    else . end
  )
