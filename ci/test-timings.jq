# Render the timings of the cram tests that a pull request adds or changes.
# See ci/test-timings.sh for the inputs. Each comes from --slurpfile, so it is
# wrapped in an array:
#   $files     the files of the pull request, from the GitHub API
#   $jobs      the jobs of its workflow run, from the GitHub API
#   $current   { job: summary } of that run, as far as the jobs are done
#   $baselines [ { job: summary } ] of runs on main, newest first
#
# The summaries of the pull request are not trusted: print numbers with secs or
# count and everything else with code.

# Too few common tests give no reliable estimate of the runner's speed.
def min_common_tests: 10;
# Shorter tests are dominated by noise.
def min_time: 0.05;
# GitHub limits the size of a comment.
def max_rows: 50;

def median: sort | .[length / 2 | floor];
def secs:
  if type != "number" then "–"
  elif . >= 60 then "\(. / 60 | floor)m\(. % 60 | floor)s"
  else "\(. * 100 | round / 100)s"
  end;
def count: if type == "number" then tostring else "–" end;
def percent: (. - 1) * 100 | round | if . >= 0 then "+\(.)%" else "\(.)%" end;
def code:
  if type != "string" then "–"
  else gsub("[`|[:cntrl:]]"; " ")
    | gsub("^ +| +$"; "")
    | if . == "" then "–" else "`\(.)`" end
  end;
def shorten: if length > 60 then .[:60] + "…" else . end;
def row: "| " + join(" | ") + " |";
def rows(f):
  length as $n
  | (.[:max_rows][] | f | row),
    (if $n > max_rows then "", "…and \($n - max_rows) more." else empty end);

# The cram test that a file belongs to, if any.
def test_of_file:
  (capture("^(?<test>([^/]+/)*?[^/]+\\.t)(/.*)?$") | .test)
  // empty
  | sub("/run\\.t$"; "");
def is_script($test): . == $test or . == "\($test)/run.t";

def changed_tests:
  [ .[]
    | (.filename | test_of_file) as $test
    | { test: $test
      , status
      , old: (.previous_filename // .filename)
      , script: (.filename | is_script($test))
      }
  ]
  | group_by(.test)
  | map(.[0].test as $test
        | (map(select(.script)) | first) as $script
        | select($script.status != "removed")
        | { test: $test
          , new: ($script.status == "added")
          , old:
              (if $script.status == "renamed"
               then ($script.old | test_of_file) // $test
               else $test
               end)
          });

# The time to compare a test by. CPU time varies less between runs, but it is
# not available on Windows.
def comparable: .cpu // .seconds;

# How much slower the runner of this summary is than the one of $base, going
# by the tests that the pull request leaves alone.
def runner_factor($base; $changed):
  [ .tests
    | to_entries[]
    | select(.key as $t | $changed | index($t) | not)
    | $base.tests[.key] as $before
    | select($before != null)
    | (.value | comparable) as $now
    | ($before | comparable) as $before
    | select($before >= min_time and $now >= min_time)
    | $now / $before
  ]
  | if length >= min_common_tests then median else null end;

$jobs[0] as $jobs
| ($current[0]
   | with_entries(
       select((.value | type) == "object"
              and (.value.tests | type) == "object"
              and (.value.targets | type) == "array")
       | .value.tests |=
           with_entries(select((.value | type) == "object"
                               and (.value.cpu | type | IN("number", "null"))
                               and (.value.seconds | type) == "number"))
     )) as $current
| $baselines[0] as $baselines
| ($files[0] | changed_tests) as $tests
| ($tests | map(.test)) as $names
| ($jobs | map({ key: (.id | tostring), value: .name }) | from_entries)
  as $job_names
# The shards of this run, with the summaries on main to compare them with.
| [ $current
    | to_entries[]
    | .key as $job
    | .value as $run
    | { run: $run
      , name: ($job_names[$run.id | tostring] // $job)
      , base:
          [ $baselines[][$job]
            | select(. != null and .targets == $run.targets) ]
      }
  ]
  | sort_by(.name) as $shards
| [ $tests[] as $t
    | $shards[] as $shard
    | $shard.run.tests[$t.test]
    | select(. != null)
    | . as $now
    | (if $t.new then null
       else first($shard.base[] | select(.tests[$t.old].seconds != null)) // null
       end) as $base
    | $t
      + { job: $shard.name
        , now: $now
        , before: $base.tests[$t.old]
        , factor:
            (if $base == null then null
             else $shard.run | runner_factor($base; $names)
             end)
        }
  ]
  | sort_by(-.now.seconds) as $timed
| ($timed | map(.test)) as $ran
| ($jobs | map(select(.status != "completed"))) as $pending
| ($status == "completed") as $done
| def slowest:
    if (.now.slowest | type) != "object" then "–"
    else "\(.now.slowest.command | if type == "string" then shorten else . end
           | code) \(.now.slowest.seconds | secs)"
    end;
  def change:
    if .before == null then "no baseline"
    else
      (.before | comparable) as $before
      | (.now | comparable) as $now
      | if $before < min_time or $now < min_time then "too short"
        elif .factor == null then "\($now / $before | percent) (raw)"
        else $now / ($before * .factor) | percent
        end
    end;
  "## Test timings",
  "",
  ( if $done then "All jobs are done for \($sha)."
    else "Jobs are still running for \($sha); this comment updates as they "
      + "finish."
    end ),
  "",
  ( $timed
    | map(select(.new))
    | select(length > 0)
    | "### New tests",
      "",
      (["Test", "Shard", "Time", "CPU", "Slowest command"] | row),
      (["---", "---", "--:", "--:", "---"] | row),
      rows([ (.test | code), (.job | code), (.now.seconds | secs)
           , (.now.cpu | secs), slowest ]),
      "" ),
  ( $timed
    | map(select(.new | not))
    | select(length > 0)
    | "### Changed tests",
      "",
      (["Test", "Shard", "Time (main → PR)", "CPU (main → PR)", "Change"
       , "Slowest command"] | row),
      (["---", "---", "--:", "--:", "--:", "---"] | row),
      rows([ (.test | code), (.job | code)
           , "\(.before.seconds | secs) → \(.now.seconds | secs)"
           , "\(.before.cpu | secs) → \(.now.cpu | secs)"
           , change, slowest ]),
      "",
      "The change is in CPU time, or in elapsed time on Windows. It is "
      + "corrected for the speed of the runner, estimated from the unchanged "
      + "tests that ran on both sides, and marked *raw* when there were too few "
      + "of them.",
      "" ),
  ( $tests
    | map(select(.test as $t | $ran | index($t) | not))
    | select(length > 0)
    | (if $done then "### Tests that did not run" else "### Waiting for" end),
      "",
      (if $done
       then "They are disabled, were restored from the cache, or their job "
         + "failed before reaching them.", ""
       else empty end),
      (.[:max_rows][] | "- \(.test | code)"),
      (if length > max_rows then "- …and \(length - max_rows) more"
       else empty end),
      "" ),
  "<details><summary>Shards</summary>",
  "",
  (["Shard", "Build time (main → PR)", "Processes (main → PR)"] | row),
  (["---", "--:", "--:"] | row),
  ( $shards[]
    | [ (.name | code)
      , "\(.base[0].seconds | secs) → \(.run.seconds | secs)"
      , "\(.base[0].processes | count) → \(.run.processes | count)" ]
    | row ),
  ( $pending[]
    | [(.name | code), (.status | gsub("_"; " ")), ""]
    | row ),
  "",
  "Build times are only comparable when a similar number of processes ran: the "
  + "rest was restored from the Dune cache.",
  "",
  "</details>"
