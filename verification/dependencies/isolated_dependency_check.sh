#!/usr/bin/env bash
set -euo pipefail
input=$(realpath "${1:?expected verified dependency inventory}")
output=$(realpath -m "${2:?expected new output directory}")
shift 2
cache=
if [[ ${1:-} == --archive ]]; then
  cache=$(realpath "${2:?expected archive cache}")
  shift 2
fi
if [[ ${1:-} == --plan ]]; then
  set -- --plan "$(realpath "${2:?expected dependency plan}")"
fi
cd "$(dirname "$0")/../.."
if [[ -n $cache ]]; then
  state=$(mktemp -d)
  trap 'ruby -rfileutils -e "FileUtils.remove_entry_secure(ARGV.fetch(0))" "$state"' EXIT
  ruby verification/dependencies/archive_dependency.rb "$input" "$cache" "$state" "$@"
  ruby verification/dependencies/archive_dependency_boot.rb "$state/activation.tsv" "$input" "$output" "$@"
else
  bundle exec ruby verification/dependencies/isolated_dependency.rb "$input" "$output" "$@"
fi
bundle exec ruby verification/dependencies/environment.rb "$output/source.json" "$output/runtime.json" "$output/sig"
bundle exec ruby verification/returns/dependency_storage_environment.rb "$output/runtime.json" "$output/sig"
bundle exec ruby verification/dependencies/dependency_native_sqlite.rb "$output"
bundle exec ruby verification/dependencies/dependency_native_prism.rb "$output"
bundle exec rbs -I "$output/sig" validate
bundle exec ruby verification/returns/dependency_storage_callers.rb "$output/sig"
bundle exec ruby verification/returns/callers.rb "$output/sig"
bundle exec ruby verification/dependencies/dependency_coverage.rb "$input" "$output"
bundle exec ruby verification/dependencies/dependency_entrypoints.rb "$output" "$output/EntrypointChecks.lean" > "$output/entrypoint-suggestions.json"
if [[ -n $cache ]]; then
  bundle exec ruby verification/dependencies/dependency_preflight.rb "$input" "$cache" "$output"
fi
for certificate in projection literal local_return indexed returning_self branch dependency_tuple dependency_record; do
  bundle exec ruby "verification/returns/${certificate}_certificates.rb" "$output"
done
build=$(mktemp -d)
trap 'rm -f "$build/Projection.olean" "$build/LiteralMethod.olean" "$build/DependencyTuple.olean" "$build/LocalReturn.olean" "$build/IndexedReturn.olean" "$build/ReturningSelf.olean" "$build/BranchReturn.olean" "$build/DependencyRecord.olean" "$build/DependencyCoverage.olean" "$build/Constructor.olean" && rmdir "$build"
if [[ -n ${state:-} ]]; then ruby -rfileutils -e "FileUtils.remove_entry_secure(ARGV.fetch(0))" "$state"; fi' EXIT
for model in Projection LiteralMethod DependencyTuple LocalReturn IndexedReturn ReturningSelf BranchReturn DependencyRecord DependencyCoverage; do
  LEAN_PATH="$build" lean -o "$build/${model}.olean" "verification/lean/${model}.lean"
done
bundle exec ruby verification/returns/dependency_storage_certificates.rb "$output/sig"
LEAN_PATH="$build" lean -o "$build/Constructor.olean" verification/lean/Constructor.lean
LEAN_PATH="$build" lean "$output/sig/DependencyStored.lean"
for certificate in Certificates LiteralChecks LocalReturns IndexedChecks SelfChecks BranchChecks DependencyTuples DependencyRecords DependencyCoverageChecks EntrypointChecks; do
  LEAN_PATH="$build" lean "$output/${certificate}.lean"
done
if [[ -n $cache ]]; then
  LEAN_PATH="$build" lean "$output/EntrypointPreflightChecks.lean"
fi
