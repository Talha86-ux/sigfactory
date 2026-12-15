#!/usr/bin/env bash
# Runs the rounds of types from bodies on a copy from gem_app.sh twice, once
# with Steep and once with a scarp binary, and compares the decisions:
#   verification/targets/compare_rounds.sh <app> <new folder> <scarp binary>
# The folder gets steep.json and scarp.json (each run's
# .sigfactory/results.json), each run's log, diff.txt (results_diff.rb), and
# summary.json with the counts and the seconds of each run. The run rewrites
# the app's signatures, so it comes last on the copy. The rounds run on
# Steep until the two agree on every target; then the Targets run switches.
set -euo pipefail
app=${1:?app from gem_app.sh with types from bodies on}
out=${2:?new folder}
scarp=${3:?scarp binary}
here=$(cd "$(dirname "$0")" && pwd)
[[ -e $out ]] && { echo "$out exists; name a new folder" >&2; exit 2; }
[[ -x $scarp ]] || { echo "$scarp is not an executable file" >&2; exit 2; }
grep -q 'types_from_bodies = true' "$app/config/sigfactory.rb" || { echo "types from bodies are off in $app" >&2; exit 2; }
mkdir -p "$out/kept"
seconds=()
for checker in steep scarp; do
  # The decisions of an earlier run have the same key, and the command
  # would give them back with no round run.
  if [[ -f $app/.sigfactory/results.json ]]; then
    mv "$app/.sigfactory/results.json" "$out/kept/$checker.json"
  fi
  started=$(date +%s.%N)
  (
    cd "$app"
    export SIGFACTORY_CHECKER=$checker
    if [[ $checker == scarp ]]; then export SCARP_EXECUTABLE=$scarp; fi
    bundle exec sigfactory rbs
  ) > "$out/$checker.log" 2>&1
  seconds+=("$(awk "BEGIN { print $(date +%s.%N) - $started }")")
  tail -n 2 "$out/$checker.log"
  mv "$app/.sigfactory/results.json" "$out/$checker.json"
done
ruby "$here/results_diff.rb" "$out/steep.json" "$out/scarp.json" --summary "$out/summary.json" > "$out/diff.txt"
ruby -rjson -e 'path, steep, scarp = ARGV; summary = JSON.parse(File.read(path))
  summary["seconds"] = { "steep" => steep.to_f.round(1), "scarp" => scarp.to_f.round(1) }
  File.write(path, "#{JSON.pretty_generate(summary)}\n")' "$out/summary.json" "${seconds[@]}"
echo "rounds: steep ${seconds[0]} s, scarp ${seconds[1]} s, $(wc -l < "$out/diff.txt") decisions differ"
head -n 40 "$out/diff.txt"
