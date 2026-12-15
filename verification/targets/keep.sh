#!/usr/bin/env bash
# Keeps documents of one Targets run on the targets branch and pushes it:
#   bash verification/targets/keep.sh <run> <ref or ""> <numbers.json ...>
# Run it from a checkout of this repository whose origin can be pushed to.
# It prints the folder of the run in its checkout of the branch.
#
# Each target's measure keeps its own document as it ends, so several jobs
# of one run, and the jobs of a branch run, push to the branch at the same
# time. A push that is refused is never forced: the loop takes the new tip
# and runs keep_runs.rb on it again, which lists every document the tip
# holds, so no job loses another's line. The commit names the Actions run,
# which wait_numbers.rb looks for.
set -euo pipefail

run=$1
ref=$2
shift 2
here=$(cd "$(dirname "$0")" && pwd)
kept=${KEPT_FOLDER:-${RUNNER_TEMP:-/tmp}/kept}
targets=$(for file in "$@"; do basename "$file" .json; done | sort | paste -sd, -)
message="Keep $targets of ${ref:+$ref }$run"
if [[ -n ${GITHUB_RUN_ID:-} ]]; then message+=" (Actions run $GITHUB_RUN_ID)"; fi
options=()
if [[ -n $ref ]]; then options=(--ref "$ref"); fi

for attempt in 1 2 3 4 5 6 7 8 9 10; do
  rm -rf "$kept"
  git worktree prune
  if git fetch -q origin targets; then
    git worktree add -q --detach "$kept" FETCH_HEAD
  else
    git worktree add -q --detach "$kept"
    git -C "$kept" checkout -q --orphan targets
    git -C "$kept" rm -rfq .
  fi
  place=$(ruby "$here/keep_runs.rb" "$kept" "$run" ${options[@]+"${options[@]}"} "$@")
  place=${place:-$kept/runs/$run}
  git -C "$kept" add -A
  # Kept already, by an earlier attempt whose push went through.
  if git -C "$kept" diff --cached --quiet; then
    echo "$place"
    exit 0
  fi
  git -C "$kept" commit -qm "$message"
  if git -C "$kept" push -q origin HEAD:targets; then
    echo "$place"
    exit 0
  fi
  # Apart in time, so the jobs that were refused together do not meet again.
  sleep $((attempt * 5 + RANDOM % 10))
done
echo "the targets branch refused ten pushes of $targets" >&2
exit 1
