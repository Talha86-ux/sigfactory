#!/usr/bin/env bash
# Run in the verifier's bundle, with a read-only application and cache.
set -euo pipefail
app=$(cd "${1:?application root}" && pwd)
cache=$(cd "${2:?locked archive cache}" && pwd)
mkdir "${3:?new output directory}"
output=$(cd "$3" && pwd)
dependency_bundle=
if [[ -n ${4:-} ]]; then
  dependency_bundle=$(cd "$4" && pwd)
fi
# The conformances boot the shop. By default they load the shop's own gems; with
# SIGFACTORY_CONFORMANCE_GEMFILE they load the gems of that Gemfile instead, such as a
# prepared copy of the target, so they observe the target's locked versions.
conformance_gemfile=
if [[ -n ${SIGFACTORY_CONFORMANCE_GEMFILE:-} ]]; then
  conformance_gemfile=$(cd "$(dirname "$SIGFACTORY_CONFORMANCE_GEMFILE")" && pwd)/$(basename "$SIGFACTORY_CONFORMANCE_GEMFILE")
fi
# The conformances that load gems and not the shop, such as Nokogiri's, need only
# the target's bundle: SIGFACTORY_TARGET_GEMFILE names it where the shop cannot
# boot on the target's gems (CodeTriage has no sqlite3), and falls back to
# SIGFACTORY_CONFORMANCE_GEMFILE.
# A conformance on the application boots a copy of the target, and only
# SIGFACTORY_TARGET_GEMFILE names one (pipeline/application_of_run.rb).
target_gemfile=$conformance_gemfile
named_target_gemfile=
if [[ -n ${SIGFACTORY_TARGET_GEMFILE:-} ]]; then
  target_gemfile=$(cd "$(dirname "$SIGFACTORY_TARGET_GEMFILE")" && pwd)/$(basename "$SIGFACTORY_TARGET_GEMFILE")
  named_target_gemfile=$target_gemfile
fi
# SIGFACTORY_CANDIDATES names files or folders of signatures that
# sigfactory did not make, with a colon between two. Each method type in
# them is a candidate (signatures/candidates.rb): it reaches the last
# stage only when a conformance on the target's gems saw it hold.
candidate_paths=()
if [[ -n ${SIGFACTORY_CANDIDATES:-} ]]; then
  IFS=: read -r -a named_candidates <<< "$SIGFACTORY_CANDIDATES"
  for named in "${named_candidates[@]}"; do
    candidate_paths+=("$(cd "$(dirname "$named")" && pwd)/$(basename "$named")")
  done
fi
target_bundle() {
  conformance_bundle
  if [[ -n $target_gemfile ]]; then
    export BUNDLE_GEMFILE=$target_gemfile
  fi
}
conformance_bundle() {
  cd "$root/test/fixture/shop"
  if [[ -n $conformance_gemfile ]]; then
    export BUNDLE_GEMFILE=$conformance_gemfile
  fi
}
cd "$(dirname "$0")/../.."
root=$(pwd)
# The conformances that run a child Ruby on gems installed from the archives keep
# each installed folder for the next run (dependencies/installed_archives.rb).
# A caller names their root with SIGFACTORY_INSTALL_CACHE. Without it they
# go to .installed/ in the cache argument when that folder can be written:
# no archive changes there, only a folder beside them. Otherwise each run
# installs into a temporary folder, as before.
if [[ -z ${SIGFACTORY_INSTALL_CACHE:-} && -w $cache ]]; then
  export SIGFACTORY_INSTALL_CACHE=$cache/.installed
fi
# A caller that names SIGFACTORY_CONFORMANCE_CACHE keeps each conformance's result
# there and gets it back while its key is the same (conformance_cache.rb). With
# no variable every conformance runs.
if [[ -n ${SIGFACTORY_CONFORMANCE_CACHE:-} ]]; then
  mkdir -p "$SIGFACTORY_CONFORMANCE_CACHE"
  SIGFACTORY_CONFORMANCE_CACHE=$(cd "$SIGFACTORY_CONFORMANCE_CACHE" && pwd)
  export SIGFACTORY_CONFORMANCE_CACHE
fi
# Each conformance loads the app's gems, so each leaves what it stood on in
# $output/evidence (dependencies/run_evidence.rb). Not RUBYOPT for the whole
# script: the generators load none of the app's gems and need no evidence.
# A conformance that boots an application in the test environment would
# make Rails write tmp/local_secret.txt into it on the first boot, and so
# list other methods than the next run. A fixed SECRET_KEY_BASE keeps
# Rails from that write: a conformance never writes the app's files.
secret=$(printf "c%.0s" {1..128})
evidence=(SIGFACTORY_RUN_EVIDENCE="$output/evidence" SIGFACTORY_REACHED="$output/reached" SIGFACTORY_INVENTORY="$output/gems.json" SECRET_KEY_BASE="$secret")
# A conformance that boots the shop as every other of its kind does (the
# word boots-memory or boots-plain of contracts/list.rb) runs in a child of
# a process that booted the shop once for that kind
# (dependencies/conformance_server.rb): the boot was most of its time. The
# server is started as such a conformance is, in the same folder, bundle,
# and environment, with the same evidence, and each child takes the
# conformance's name, its own output, and its own evidence, from a parent
# that only booted. A step names its kind in `serving`; with none, or when
# the server did not boot, the conformance runs alone as before, so a boot
# that fails says why in the conformance's own output.
servers=$(mktemp -d)
serving=
start_server() {
  local bundle=$1 kind=$2 dir=$servers/$1-$2
  [[ ! -d $dir ]] || return 0
  mkdir "$dir"
  mkfifo "$dir/requests"
  # Started twice in the background, so it is no job of this shell: `wait`
  # and the count of running steps do not see it.
  (
    (
      if [[ $bundle == target ]]; then target_bundle; else conformance_bundle; fi
      exec env "${evidence[@]}" bundle exec ruby -r "$root/verification/dependencies/run_evidence.rb" \
        "$root/verification/dependencies/conformance_server.rb" "$dir" "$kind"
    ) > "$dir/boot.out" 2> "$dir/boot.err" < /dev/null &
    echo $! > "$dir/pid"
  )
}
# Ends each server once its children have ended, and prints what a server
# said of its own.
stop_servers() {
  local dir pid requests
  for dir in "$servers"/*/; do
    [[ -f $dir/pid ]] || continue
    pid=$(cat "$dir/pid")
    if kill -0 "$pid" 2> /dev/null; then
      exec {requests}<> "$dir/requests"
      echo stop >&"$requests"
      exec {requests}>&-
      while kill -0 "$pid" 2> /dev/null; do sleep 0.1; done
    fi
    [[ ! -s $dir/server.err ]] || cat "$dir/server.err" >&2
  done
  rm -rf "$servers"
}
alone() {
  env "${evidence[@]}" bundle exec ruby -r "$root/verification/dependencies/run_evidence.rb" "$@"
}
# Runs the conformance in a child of the server of its kind, or alone.
run_conformance() {
  local dir=$servers/$serving pid request reply status=
  if [[ -z $serving || ! -f $dir/pid ]]; then
    alone "$@"
    return
  fi
  pid=$(cat "$dir/pid")
  until [[ -f $dir/ready ]]; do
    if ! kill -0 "$pid" 2> /dev/null; then
      alone "$@"
      return
    fi
    sleep 0.05
  done
  request=$(mktemp -d)
  mkfifo "$request/reply"
  printf '%s\0' "${SIGFACTORY_OBSERVED:-}" "$(pwd -P)" "${BUNDLE_GEMFILE:-$(pwd -P)/Gemfile}" "$@" > "$request/request"
  # Opened for reading and writing, so neither open waits for the other
  # side, and a server that died is seen below.
  exec {reply}<> "$request/reply"
  local requests
  exec {requests}<> "$dir/requests"
  echo "$request" >&"$requests"
  exec {requests}>&-
  until read -r -t 1 -u "$reply" status; do
    if ! kill -0 "$pid" 2> /dev/null; then
      status=1
      echo "the conformance server of $serving ended before $1 did" >&2
      break
    fi
  done
  exec {reply}<&-
  [[ ! -f $request/stdout ]] || cat "$request/stdout"
  [[ ! -f $request/stderr ]] || cat "$request/stderr" >&2
  rm -rf "$request"
  return "$status"
}
conformance() {
  if [[ -z ${SIGFACTORY_CONFORMANCE_CACHE:-} ]]; then
    run_conformance "$@"
    return
  fi
  # With a folder for kept results, a conformance whose key is the same as a kept
  # run's prints that run's output and copies its evidence instead of running
  # (dependencies/conformance_cache.rb). Its stderr is held until it ends, so the
  # cache can refuse a run that printed a premise stop.
  local key out err status=0
  key=$(mktemp) out=$(mktemp) err=$(mktemp)
  env "${evidence[@]}" ruby "$root/verification/dependencies/conformance_cache.rb" fetch "$SIGFACTORY_CONFORMANCE_CACHE" "$key" "$@" || status=$?
  if [[ $status == 0 ]]; then
    rm -f "$key" "$out" "$err"
    return 0
  fi
  if [[ $status != 3 && $status != 4 ]]; then
    rm -f "$key" "$out" "$err"
    return "$status"
  fi
  local keep=$status
  status=0
  run_conformance "$@" > "$out" 2> "$err" || status=$?
  cat "$out"
  cat "$err" >&2
  if [[ $status == 0 && $keep == 3 ]]; then
    env "${evidence[@]}" ruby "$root/verification/dependencies/conformance_cache.rb" store "$SIGFACTORY_CONFORMANCE_CACHE" "$key" "$out" "$err"
  fi
  rm -f "$key" "$out" "$err"
  return "$status"
}
# Each step's wall time goes to stages.tsv in the output, one line per
# step: its name and seconds. A step ends where the next one starts, and
# steps that run at the same time (job) each give their own seconds,
# so their lines overlap. numbers.rb reads them.
stage_name= stage_start=
stage() {
  local now
  now=$(date +%s%N)
  if [[ -n $stage_name ]]; then
    printf '%s\t%d.%03d\n' "$stage_name" $(((now - stage_start) / 1000000000)) $(((now - stage_start) / 1000000 % 1000)) >> "$output/stages.tsv"
  fi
  stage_name=${1:-} stage_start=$now
}
# Each model of lean/ is compiled once a run, into one folder, and every
# check of the run reads it there. The model's source digest is kept
# beside its .olean, and a second model with the same module name and
# another source stops the run, as Lean would read one in place of the
# other. Each model's imports are compiled first.
lean_build=$(mktemp -d)
# The models of the contracts are built apart, once a run, by
# contracts/lean_build.rb, which certify.rb calls. A caller that names a
# kept folder (SIGFACTORY_LEAN_BUILD) shares its builds with this run.
made_lean_build=
if [[ -z ${SIGFACTORY_LEAN_BUILD:-} ]]; then
  made_lean_build=$(mktemp -d)
  export SIGFACTORY_LEAN_BUILD=$made_lean_build
fi
trap 'rm -f "$lean_build"/*.olean "$lean_build"/*.ilean "$lean_build"/*.sha256 && rmdir "$lean_build"; [[ -z $made_lean_build ]] || rm -r "$made_lean_build"' EXIT
compiled_model() {
  local model=$1 name digest
  name=$(basename "$model" .lean)
  digest=$(sha256sum "$model" | cut -d' ' -f1)
  if [[ -f $lean_build/$name.sha256 ]]; then
    if [[ $(cat "$lean_build/$name.sha256") != "$digest" ]]; then
      echo "two Lean models are named $name: $model and one compiled before it" >&2
      return 1
    fi
    return 0
  fi
  LEAN_PATH="$lean_build" lean -o "$lean_build/$name.olean" "$model"
  echo "$digest" > "$lean_build/$name.sha256"
}
# Steps that read none of each other's output run at the same time, up to
# SIGFACTORY_JOBS of them (the processors, by default). Each keeps its
# stderr, the questions it asks, and its time apart, and joined adds them
# to the run in the order the steps were started, so the output is the one
# a run of one step at a time writes. Only stages.tsv differs: the seconds
# of steps that ran at the same time overlap.
job_folder=$(mktemp -d)
trap 'rm -f "$lean_build"/*.olean "$lean_build"/*.ilean "$lean_build"/*.sha256 && rmdir "$lean_build"; rm -f "$job_folder"/* && rmdir "$job_folder"; for pid in "$servers"/*/pid; do [[ ! -f $pid ]] || kill "$(cat "$pid")" 2> /dev/null || true; done; rm -rf "$servers"' EXIT
job_limit=${SIGFACTORY_JOBS:-$(nproc)}
job_names=()
declare -A took=()
job() {
  local name=$1 index=${#job_names[@]}
  shift
  while (($(jobs -rp | wc -l) >= job_limit)); do
    wait -n || true
  done
  job_names+=("$name")
  (
    export SIGFACTORY_OBSERVED="$job_folder/$index.questions"
    start=$(date +%s%N)
    # Not `"$@" || status=$?`: Bash ignores set -e in a function called on
    # the left of ||, so a failed command in the step would go unseen.
    set +e
    (
      set -e
      "$@"
    ) 2> "$job_folder/$index.err"
    status=$?
    set -e
    echo $((($(date +%s%N) - start) / 1000000)) > "$job_folder/$index.ms"
    echo "$status" > "$job_folder/$index.status"
  ) &
}
# Waits for every step, then adds the stderr and the questions of each in
# the order they started. The first step that failed stops the run, with
# its stderr last.
joined() {
  wait
  local index name
  for index in "${!job_names[@]}"; do
    name=${job_names[$index]}
    cat "$job_folder/$index.err" >&2
    if [[ -f $job_folder/$index.questions ]]; then
      cat "$job_folder/$index.questions" >> "$SIGFACTORY_OBSERVED"
    fi
    took[$name]=$((${took[$name]:-0} + $(cat "$job_folder/$index.ms")))
    if [[ $(cat "$job_folder/$index.status") != 0 ]]; then
      echo "the step $name failed" >&2
      exit 1
    fi
  done
  rm -f "$job_folder"/*
  job_names=()
}
# A stages.tsv line for each named step, with the time its parts took.
staged() {
  local name
  for name in "$@"; do
    printf '%s\t%d.%03d\n' "$name" $((${took[$name]:-0} / 1000)) $((${took[$name]:-0} % 1000)) >> "$output/stages.tsv"
    unset 'took[$name]'
  done
}
stage "reached and inventory"
# A lookup that meets a body nobody read asks here whether a conformance will
# observe it (dependencies/method_digests.rb), in place of stopping the
# contract. evidence_check.rb answers each question from the evidence.
mkdir "$output/evidence"
export SIGFACTORY_OBSERVED="$output/evidence/questions.jsonl"
# The methods the markers hit on this lock, with their archive bodies: the
# evidence judges those alone, as a listed name can be made another way on
# another release and no contract reads it there.
bundle exec ruby verification/dependencies/method_review.rb reached "$app/Gemfile.lock" "$cache" > "$output/reached"
bundle exec ruby verification/dependencies/inventory.rb "$app/Gemfile.lock" "$cache" > "$output/gems.json"
# The contracts that live in folders of their own (verification/contracts).
# No line here names one: the list gives those that the app's lock calls
# for, each with its folder, its Lean model, and what its conformance
# needs: the cases its model prints, the plan of the files it stands on,
# the target's own bundle in place of the one the conformances share, or
# the locked archives to install gems from.
bundle exec ruby verification/contracts/list.rb "$app/Gemfile.lock" > "$output/contracts.txt"
# The conformance of one folder contract, which reads nothing another
# conformance writes.
observed() {
  local contract=$1 folder=$2 model=$3 reads=$4 given=()
  if [[ ,$reads, == *,cases,* ]]; then
    bundle exec ruby verification/contracts/lean_build.rb --cases "$model" > "$output/contracts/$contract/cases.txt"
    given+=(--cases "$output/contracts/$contract/cases.txt")
  fi
  if [[ ,$reads, == *,plan,* ]]; then
    bundle exec ruby verification/contracts/plan.rb "$contract" "$app" "$cache" > "$output/contracts/$contract/plan.json"
    given+=(--plan "$output/contracts/$contract/plan.json")
  fi
  if [[ ,$reads, == *,archives,* ]]; then
    # Here, in the verifier's bundle: the conformance installs the
    # locked archives itself and runs on them in a child Ruby.
    conformance "$folder/${contract}_conformance.rb" "${given[@]}" --lock "$app/Gemfile.lock" --cache "$cache" > "$output/contracts/$contract/observations.json"
  elif [[ ,$reads, == *,application,* ]]; then
    (
      # The application of the run: the copy of the target that
      # SIGFACTORY_TARGET_GEMFILE names, or the shop when the run checks
      # the shop. A target run with no copy stops here with the reason.
      # The conformance boots the folder it runs in, in the test
      # environment. Nothing keys what the application's own code
      # answers, so the result is never a kept one.
      application=$(ruby verification/pipeline/application_of_run.rb "$app" "$root/test/fixture/shop" "$named_target_gemfile")
      if [[ $application != "$root/test/fixture/shop" ]]; then
        target_bundle
        cd "$application"
      else
        conformance_bundle
        # The shop configures a development database alone; its test
        # environment runs on one in memory.
        export DATABASE_URL=sqlite3::memory:
      fi
      export RAILS_ENV=test
      SIGFACTORY_CONFORMANCE_CACHE= conformance "$folder/${contract}_conformance.rb" "${given[@]}"
    ) > "$output/contracts/$contract/observations.json"
  else
    (
      if [[ ,$reads, == *,target,* ]]; then
        target_bundle
        bundle=target
      else
        conformance_bundle
        bundle=conformance
      fi
      if [[ ,$reads, =~ ,boots-([a-z]+), ]]; then
        serving=$bundle-${BASH_REMATCH[1]}
      fi
      conformance "$folder/${contract}_conformance.rb" "${given[@]}"
    ) > "$output/contracts/$contract/observations.json"
  fi
}
stage
# What only the booted application holds, read once by the gem's own
# reader (pipeline/app_facts.rb) for any contract that writes for it
# (`page.app_facts`). It boots the application of the run, as a
# conformance on the application does, with no database of its own.
app_facts_read() {
  local application
  if ! application=$(ruby verification/pipeline/application_of_run.rb "$app" "$root/test/fixture/shop" "$named_target_gemfile" 2> "$output/app_facts.err"); then
    ruby -rjson -e 'puts JSON.generate({ "unresolved" => File.read(ARGV.fetch(0)).strip })' "$output/app_facts.err" > "$output/app_facts.json"
    return 0
  fi
  (
    if [[ $application != "$root/test/fixture/shop" ]]; then
      target_bundle
      cd "$application"
    else
      conformance_bundle
      export DATABASE_URL=sqlite3::memory:
    fi
    export RAILS_ENV=test
    bundle exec ruby "$root/verification/pipeline/app_facts.rb"
  ) > "$output/app_facts.json"
}
job "application facts" app_facts_read
while IFS=$'\t' read -r -u 3 contract folder model reads; do
  if [[ ,$reads, =~ ,boots-([a-z]+), ]]; then
    if [[ ,$reads, == *,target,* ]]; then
      start_server target "${BASH_REMATCH[1]}"
    else
      start_server conformance "${BASH_REMATCH[1]}"
    fi
  fi
done 3< "$output/contracts.txt"
contracts=()
while IFS=$'\t' read -r -u 3 contract folder model reads; do
  contracts+=("conformance $contract")
  mkdir -p "$output/contracts/$contract"
  if [[ -f $folder/${contract}_conformance.rb ]]; then
    job "conformance $contract" observed "$contract" "$folder" "$model" "$reads"
  fi
done 3< "$output/contracts.txt"
model_queries_observed() {
  bundle exec ruby verification/queries/portable_model_queries.rb "$app/Gemfile.lock" "$cache" > "$output/model_query_plan.json"
  (
    conformance_bundle
    conformance "$root"/verification/queries/model_query_conformance.rb "$output/model_query_plan.json"
  ) > "$output/model_query_observations.json"
}
job "conformance model queries" model_queries_observed
# The writers a model's own class and mixins define above Active Record, read
# from a booted copy of the target; without one, no column writer is typed
# on a model whose Model.new is not.
writers_observed() {
  (
    if [[ -n $target_gemfile ]]; then
      target_bundle
      conformance "$root"/verification/models/writer_conformance.rb "${target_gemfile%/*}" 2>/dev/null ||
        echo '{"unresolved": "the copy of the target did not boot"}'
    else
      echo '{"unresolved": "no booted copy of the target"}'
    fi
  ) > "$output/writer_observations.json"
}
job "conformance writers" writers_observed
gem_constants_observed() {
  bundle exec ruby verification/dependencies/portable_gem_constants.rb "$app" > "$output/gem_constant_plan.json"
  (
    target_bundle
    conformance "$root"/verification/dependencies/gem_constant_conformance.rb "$output/gem_constant_plan.json"
  ) > "$output/gem_constant_observations.json"
}
job "conformance gem constants" gem_constants_observed
library_surface_observed() {
  bundle exec ruby verification/pipeline/standard_libraries.rb > "$output/standard_library_plan.json"
  (
    target_bundle
    conformance "$root"/verification/pipeline/library_surface_conformance.rb "$app/Gemfile.lock" "$app" "$output/standard_library_plan.json"
  ) > "$output/library_surface_observations.json"
}
job "conformance library surface" library_surface_observed
joined
stop_servers
staged "${contracts[@]}" "conformance model queries" "conformance writers" "conformance gem constants" "conformance library surface"
if [[ ${#candidate_paths[@]} -gt 0 ]]; then
  stage "conformance candidates"
  bundle exec ruby verification/signatures/candidates.rb plan "${candidate_paths[@]}" > "$output/candidate_plan.json"
  (
    target_bundle
    conformance "$root"/verification/signatures/candidate_conformance.rb "$output/candidate_plan.json" "$app/Gemfile.lock" "$output/library_surface_observations.json"
  ) > "$output/candidate_observations.json"
fi
stage "evidence check"
bundle exec ruby verification/dependencies/evidence_check.rb "$output/evidence"
stage "signatures"
if [[ -n $dependency_bundle ]]; then
  bundle exec ruby verification/pipeline/chain.rb "$app" "$output" "$cache" "$dependency_bundle"
  bundle exec rbs --no-collection -I "$output/combined.rbs" validate
else
  bundle exec ruby verification/pipeline/chain.rb "$app" "$output" "$cache"
fi
stage "validate"
bundle exec rbs --no-collection -I "$output/application_surface.rbs" validate
# The last stages read the standard libraries too, and a candidate may
# return a class of one, so their signatures are validated with them.
mapfile -t stage_libraries < <(bundle exec ruby -rjson -e 'puts JSON.parse(File.read(ARGV.fetch(0))).fetch("standard_libraries").fetch("libraries", [])' "$output/portable.json")
for stage in standard_libraries candidates; do
  if [[ -f "$output/$stage.rbs" ]]; then
    bundle exec rbs --no-collection "${stage_libraries[@]/#/-r}" -I "$output/$stage.rbs" validate
  fi
done
# The test helpers reopen model classes, so they are validated with the
# models' signatures too.
tests=()
if [[ -f "$output/contracts/assertions/signature.rbs" ]]; then
  tests=(-I "$output/contracts/assertions/signature.rbs")
fi
bundle exec rbs -I "$output/portable.rbs" "${tests[@]}" validate
if [[ -f "$output/GemConstantChecks.lean" ]]; then
  stage "lean gem constants"
  compiled_model verification/lean/GemConstant.lean
  LEAN_PATH="$lean_build" lean "$output/GemConstantChecks.lean"
fi
if [[ -n $dependency_bundle ]]; then
  stage "lean composition"
  compiled_model verification/lean/DependencyCoverage.lean
  LEAN_PATH="$lean_build" lean "$output/CompositionChecks.lean"
fi
stage "validate contracts"
validated() {
  bundle exec rbs -I "$1" validate
}
# A contract that adds nothing writes the signatures it was given, so many
# files are the same bytes; `rbs validate` reads nothing but the file, so
# each text is validated once, under the first path that holds it.
declare -A validated_texts=()
validate_once() {
  local digest
  digest=$(sha256sum "$1" | cut -d' ' -f1)
  [[ -z ${validated_texts[$digest]:-} ]] || return 0
  validated_texts[$digest]=$1
  job "validate contracts" validated "$1"
}
while IFS=$'\t' read -r -u 3 contract folder model reads; do
  # A contract at a place the chain calls open wrote signatures that name
  # what a later stage declares; application_surface.rbs, validated
  # above, holds them.
  if [[ -f $output/contracts/$contract/signature.rbs && ! -f $output/contracts/$contract/open ]]; then
    validate_once "$output/contracts/$contract/signature.rbs"
  fi
done 3< "$output/contracts.txt"
validate_once "$output/model_queries.rbs"
joined
unset 'took[validate contracts]'
# The certificate of each folder contract: its writer reads the contract's
# folder of this run, and Lean checks what it wrote against the model.
# The writers run at the same time, and each builds the models that its
# certificate needs (contracts/lean_build.rb): a model two contracts need
# is built once, by whichever writer comes first, and the other reads it.
# Then the checks run at the same time.
stage
certificates=()
written=()
while IFS=$'\t' read -r -u 3 contract folder model reads; do
  certificates+=("certificate $contract")
  written+=("$contract")
done 3< "$output/contracts.txt"
# One Ruby loads the contracts and forks a writer for each, up to
# SIGFACTORY_JOBS at a time: a Ruby of its own for each writer spent most
# of its time loading them. Each writer leaves the LEAN_PATH of the models
# its certificate needs in lean_path: the contract's own, after those of
# the contracts it certifies with. Its time goes to its contract's line.
certificate_times=$(mktemp)
SIGFACTORY_JOBS=$job_limit bundle exec ruby verification/contracts/certify.rb --each "$output/contracts" "$certificate_times" "${written[@]}"
while IFS=$'\t' read -r contract ms; do
  took["certificate $contract"]=$((${took["certificate $contract"]:-0} + ms))
done < "$certificate_times"
rm -f "$certificate_times"
checked() {
  LEAN_PATH="$(cat "$(dirname "$1")/lean_path")" lean "$1"
}
while IFS=$'\t' read -r -u 3 contract folder model reads; do
  if [[ -f $output/contracts/$contract/Checks.lean ]]; then
    job "certificate $contract" checked "$output/contracts/$contract/Checks.lean"
  fi
done 3< "$output/contracts.txt"
joined
staged "${certificates[@]}"
stage "certificate skeleton"
bundle exec ruby verification/pipeline/skeleton_certificates.rb "$output"
compiled_model verification/lean/Skeleton.lean
LEAN_PATH="$lean_build" lean "$output/SkeletonChecks.lean"
stage "certificate model queries"
bundle exec ruby verification/queries/model_query_certificates.rb "$output"
compiled_model verification/lean/ModelQuery.lean
LEAN_PATH="$lean_build" lean "$output/ModelQueryChecks.lean"
# The generators after the conformances read the archives again. A question one
# of them added gets its answer here.
stage "evidence check again"
bundle exec ruby verification/dependencies/evidence_check.rb "$output/evidence" > /dev/null
stage
