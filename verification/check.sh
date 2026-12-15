#!/usr/bin/env bash
# Checks what a plain checkout can check under verification/: the layout,
# the counts that may only go down, every test, and every Lean model.
# It finds the tests and the models itself, so a new one adds no line
# here. It goes on after a failure and names every failed step at the
# end, so one run shows all that is wrong.
set -uo pipefail
cd "$(dirname "$0")"

failed=()
step() {
  "$@" || failed+=("$*")
}

# A new experiment goes into the directory of the behavior it describes;
# README.md lists the directories and the placement rule. This script is
# the one entry point here: a script the pipeline runs, such as the shop
# smoke plan, goes into pipeline/.
# A reader of readers/ knows no stage, no contract, and no report, so it
# loads gems and other readers alone, never a file of another folder.
layout() {
  local flat reaching status=0
  flat=$(find . -maxdepth 1 -type f \( -name '*.rb' -o -name '*.lean' -o \( -name '*.sh' ! -name check.sh \) \) | sort)
  if [[ -n $flat ]]; then
    printf 'Move these files into an area directory (see verification/README.md):\n%s\n' "$flat" >&2
    status=1
  fi
  reaching=$(grep -ln 'require_relative "\.\./' readers/*.rb 2> /dev/null | sort)
  if [[ -n $reaching ]]; then
    printf 'A reader loads a file outside readers/ (see verification/contracts/README.md#a-reader):\n%s\n' "$reaching" >&2
    status=1
  fi
  return $status
}

# The files of one name under verification/. The checkout of a target is
# another project's code, with tests and Lean files of its own, so the
# search leaves out each submodule that .gitmodules puts under here.
own() { # PATTERN
  local path prune=()
  while read -r path; do
    prune+=(-path "./${path#verification/}" -prune -o)
  done < <(git config --file ../.gitmodules --get-regexp '\.path$' 2> /dev/null | cut -d' ' -f2 | grep '^verification/')
  find . ${prune[@]+"${prune[@]}"} -name "$1" -print | sed 's|^\./||' | sort
}

# Runs the command once a path of the input, several at a time
# (SIGFACTORY_CHECK_JOBS, or one a processor). A run that passes prints
# nothing; one that fails prints all it wrote, and its path is a failed step.
together() {
  local logs path
  logs=$(mktemp -d)
  LOGS="$logs" xargs -P "${SIGFACTORY_CHECK_JOBS:-$(getconf _NPROCESSORS_ONLN)}" -I{} bash -c '
    mkdir -p "$LOGS/$(dirname "$1")"
    "${@:2}" "$1" > "$LOGS/$1" 2>&1 && rm "$LOGS/$1"' _ {} "$@"
  while IFS= read -r path; do
    printf '== %s\n' "$path" >&2
    cat "$logs/$path" >&2
    failed+=("$path")
  done < <(cd "$logs" && find . -type f | sed 's|^\./||' | sort)
  rm -r "$logs"
}

# The folder a Lean file reads the compiled files of its own folder from.
compiled() {
  printf '%s/%s' "$build" "$(dirname "$1")"
}

# Compiles a Lean file that another one imports, after the files it
# imports itself. An import that names a file of the same folder means
# that file; any other is Lean's own.
compile() {
  local needed folder
  folder=$(dirname "$1")
  [[ -e $(compiled "$1")/$(basename "$1" .lean).olean ]] && return 0
  for needed in $(sed -n 's/^import \([A-Za-z0-9_]*\) *$/\1/p' "$1"); do
    if [[ -e $folder/$needed.lean ]]; then
      compile "$folder/$needed.lean" || return 1
    fi
  done
  mkdir -p "$(compiled "$1")"
  LEAN_PATH="$(compiled "$1")" lean -o "$(compiled "$1")/$(basename "$1" .lean).olean" "$1"
}

model() {
  LEAN_PATH="$(compiled "$1")" lean "$1"
}

step layout
# A marker that no reviewed method holds is the weakest premise; their count
# may only go down, and so may the listed methods that have no claim.
step ruby metrics/premises.rb --check
step ruby dependencies/method_review.rb check

# The models of the contracts are built first, several at a time, into a
# folder the tests of the contracts read them from (LeanBuild): a model
# is built once a run however many tests certify with it. Building a
# model checks it, so the step below leaves these out.
lean_kept=$(mktemp -d)
trap 'rm -r "$lean_kept"' EXIT
export SIGFACTORY_LEAN_BUILD=$lean_kept
built=$(bundle exec ruby contracts/lean_build.rb --all) || failed+=("contracts/lean_build.rb --all")

# Every *_test.rb under verification/ is a test, and each runs in a process
# of its own, as when a person runs the one file. A certificate must fail
# when its subject is taken away, and such a test runs Lean on made-up
# output folders. A test that needs what a plain checkout does not have
# skips by itself: no list of exceptions is kept here.
tests=$(own '*_test.rb')
together bundle exec ruby <<< "$tests"

# Every other Lean file under verification/ is checked: the models of
# lean/ and of the other areas. The ones that others import are
# compiled first, and the import lines say which, so no order is kept here.
build=$(mktemp -d)
trap 'rm -r "$build" "$lean_kept"' EXIT
export build
export -f compiled model
models=$(own '*.lean')
alone=()
while IFS= read -r file; do
  grep -qsxF "$file" <<< "$built" && continue
  folder=$(dirname "$file")
  if grep -qsx "import $(basename "$file" .lean) *" "$folder"/*.lean; then
    step compile "$file"
  else
    alone+=("$file")
  fi
done <<< "$models"
together model < <(printf '%s\n' "${alone[@]}")

# The conformance model prints its cases, and Ruby answers each as the
# signatures do.
conformance() {
  LEAN_PATH="$(compiled lean/Conformance.lean)" lean --run lean/Conformance.lean | ruby signatures/conformance.rb
}
step conformance

if (( ${#failed[@]} )); then
  printf '\nFailed:\n' >&2
  printf '  %s\n' "${failed[@]}" >&2
  exit 1
fi
printf 'Passed: %s tests, %s Lean files\n' "$(wc -l <<< "$tests")" "$(wc -l <<< "$models")"
