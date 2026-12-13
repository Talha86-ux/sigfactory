#!/usr/bin/env bash
# Verify the generated Lean certificates separately from the Ruby tooling.
set -euo pipefail
output=$(cd "${1:?expected shop report directory}" && pwd)
cd "$(dirname "$0")/.."
bundle exec ruby verification/projection_certificates.rb "$output"
bundle exec ruby verification/literal_certificates.rb "$output"
bundle exec ruby verification/branch_certificates.rb "$output"
bundle exec ruby verification/dependency_tuple_certificates.rb "$output"
bundle exec ruby verification/dependency_record_certificates.rb "$output"
bundle exec ruby verification/local_return_certificates.rb "$output"
bundle exec ruby verification/indexed_certificates.rb "$output"
bundle exec ruby verification/dependency_storage_certificates.rb "$output/sig"
bundle exec ruby verification/returning_self_certificates.rb "$output"
if [[ -d "$output/app" ]]; then
  bundle exec ruby verification/constructor_certificates.rb "$output/app"
fi
if [[ -f "$output/app/models.json" ]]; then
  bundle exec ruby verification/model_certificates.rb "$output/app"
fi
if [[ -f "$output/dsl_trace.json" ]]; then
  bundle exec ruby verification/dsl_certificates.rb "$output"
fi
if [[ -f "$output/scopes.json" ]]; then
  bundle exec ruby verification/scope_certificates.rb "$output"
fi
if [[ -f "$output/aggregate_rule.json" ]]; then
  bundle exec ruby verification/aggregate_certificates.rb "$output"
fi
if [[ -f "$output/concerns.json" ]]; then
  bundle exec ruby verification/concern_certificates.rb "$output"
fi
if [[ -f "$output/testing.rbs" ]]; then
  bundle exec ruby verification/test_certificates.rb "$output"
fi
bundle exec ruby verification/guard_certificates.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/unsaved_projection_replay.rb
)
lean --run verification/Scalar.lean | (
  cd test/fixture/shop
  bundle exec ruby ../../../verification/scalar_replay.rb
)
lean --run verification/Broadcast.lean | (
  cd test/fixture/shop
  bundle exec ruby ../../../verification/broadcast_replay.rb
)
lean --run verification/Parameters.lean | (
  cd test/fixture/shop
  bundle exec ruby ../../../verification/parameters_replay.rb
)
lean --run verification/Action.lean | (
  cd test/fixture/shop
  bundle exec ruby ../../../verification/action_replay.rb
)
lean --run verification/Update.lean | (
  cd test/fixture/shop
  bundle exec ruby ../../../verification/update_replay.rb
)
cd verification
build=$(mktemp -d)
trap 'rm -f "$build/IndexedReturn.olean" "$build/LocalReturn.olean" "$build/DependencyRecord.olean" "$build/DependencyTuple.olean" "$build/BranchReturn.olean" "$build/ReturningSelf.olean" "$build/LiteralMethod.olean" "$build/Receivers.olean" "$build/Joins.olean" "$build/Selection.olean" "$build/QueryBody.olean" "$build/Positionals.olean" "$build/Delegates.olean" "$build/Guard.olean" "$build/Assertions.olean" "$build/Concern.olean" "$build/Aggregate.olean" "$build/Scopes.olean" "$build/Commands.olean" "$build/Enum.olean" "$build/Projection.olean" "$build/Constructor.olean" && rmdir "$build"' EXIT
lean -o "$build/Projection.olean" Projection.lean
lean -o "$build/LiteralMethod.olean" LiteralMethod.lean
LEAN_PATH="$build" lean "$output/LiteralChecks.lean"
LEAN_PATH="$build" lean -o "$build/BranchReturn.olean" BranchReturn.lean
LEAN_PATH="$build" lean "$output/BranchChecks.lean"
LEAN_PATH="$build" lean -o "$build/DependencyTuple.olean" DependencyTuple.lean
LEAN_PATH="$build" lean "$output/DependencyTuples.lean"
LEAN_PATH="$build" lean -o "$build/DependencyRecord.olean" DependencyRecord.lean
LEAN_PATH="$build" lean "$output/DependencyRecords.lean"
LEAN_PATH="$build" lean -o "$build/LocalReturn.olean" LocalReturn.lean
LEAN_PATH="$build" lean "$output/LocalReturns.lean"
LEAN_PATH="$build" lean -o "$build/IndexedReturn.olean" IndexedReturn.lean
LEAN_PATH="$build" lean "$output/IndexedChecks.lean"
lean -o "$build/ReturningSelf.olean" ReturningSelf.lean
LEAN_PATH="$build" lean "$output/SelfChecks.lean"
LEAN_PATH="$build" lean "$output/Certificates.lean"
if [[ -d "$output/app" ]]; then
  LEAN_PATH="$build" lean -o "$build/Constructor.olean" Constructor.lean
  LEAN_PATH="$build" lean "$output/app/Stored.lean"
  LEAN_PATH="$build" lean "$output/sig/DependencyStored.lean"
fi
if [[ -f "$output/app/models.json" ]]; then
  lean -o "$build/Enum.olean" Enum.lean
  LEAN_PATH="$build" lean "$output/app/Status.lean"
fi
if [[ -f "$output/dsl_trace.json" ]]; then
  lean -o "$build/Commands.olean" Commands.lean
  LEAN_PATH="$build" lean "$output/app/CommandsShop.lean"
fi
if [[ -f "$output/scopes.json" ]]; then
  lean -o "$build/Scopes.olean" Scopes.lean
  LEAN_PATH="$build" lean "$output/ShopScopes.lean"
fi
if [[ -f "$output/aggregate_rule.json" ]]; then
  lean -o "$build/Aggregate.olean" Aggregate.lean
  LEAN_PATH="$build" lean "$output/ShopSum.lean"
fi
if [[ -f "$output/id_trace.json" ]]; then
  lean --run Keys.lean | bundle exec ruby id_replay.rb "$output"
fi
if [[ -f "$output/concerns.json" ]]; then
  lean -o "$build/Concern.olean" Concern.lean
  LEAN_PATH="$build" lean "$output/ShopConcern.lean"
fi
if [[ -f "$output/testing.rbs" ]]; then
  lean -o "$build/Assertions.olean" Assertions.lean
  LEAN_PATH="$build" lean "$output/ShopAssertions.lean"
fi
lean -o "$build/Guard.olean" Guard.lean
LEAN_PATH="$build" lean "$output/GuardChecks.lean"
if [[ -f "$output/dynamic_trace.json" ]]; then
  bundle exec ruby delegate_certificates.rb "$output"
  lean -o "$build/Positionals.olean" Positionals.lean
  LEAN_PATH="$build" lean -o "$build/Delegates.olean" Delegates.lean
  LEAN_PATH="$build" lean "$output/DelegateChecks.lean"
fi
if [[ -f "$output/query_replay.json" ]]; then
  bundle exec ruby query_certificates.rb "$output"
  lean -o "$build/QueryBody.olean" QueryBody.lean
  LEAN_PATH="$build" lean "$output/QueryChecks.lean"
fi
if [[ -f "$output/selection_trace.json" ]]; then
  bundle exec ruby selection_certificates.rb "$output"
  lean -o "$build/Selection.olean" Selection.lean
  LEAN_PATH="$build" lean "$output/SelectChecks.lean"
fi
if [[ -f "$output/join_trace.json" ]]; then
  bundle exec ruby join_certificates.rb "$output"
  lean -o "$build/Joins.olean" Joins.lean
  LEAN_PATH="$build" lean "$output/JoinChecks.lean"
fi
if [[ -f "$output/consumer_trace.json" ]]; then
  bundle exec ruby receiver_certificates.rb "$output"
  lean -o "$build/Receivers.olean" Receivers.lean
  LEAN_PATH="$build" lean "$output/ReceiverChecks.lean"
fi
