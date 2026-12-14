#!/usr/bin/env bash
# Verify the generated Lean certificates separately from the Ruby tooling.
set -euo pipefail
output=$(cd "${1:?expected shop report directory}" && pwd)
cd "$(dirname "$0")/../.."
bundle exec ruby verification/returns/projection_certificates.rb "$output"
bundle exec ruby verification/returns/literal_certificates.rb "$output"
bundle exec ruby verification/returns/branch_certificates.rb "$output"
bundle exec ruby verification/returns/dependency_tuple_certificates.rb "$output"
bundle exec ruby verification/returns/dependency_record_certificates.rb "$output"
bundle exec ruby verification/returns/local_return_certificates.rb "$output"
bundle exec ruby verification/returns/indexed_certificates.rb "$output"
bundle exec ruby verification/returns/dependency_storage_certificates.rb "$output/sig"
bundle exec ruby verification/returns/returning_self_certificates.rb "$output"
if [[ -d "$output/app" ]]; then
  bundle exec ruby verification/returns/constructor_certificates.rb "$output/app"
fi
if [[ -f "$output/app/models.json" ]]; then
  bundle exec ruby verification/models/model_certificates.rb "$output/app"
fi
if [[ -f "$output/dsl_trace.json" ]]; then
  bundle exec ruby verification/models/dsl_certificates.rb "$output"
fi
if [[ -f "$output/scopes.json" ]]; then
  bundle exec ruby verification/queries/scope_certificates.rb "$output"
fi
if [[ -f "$output/aggregate_rule.json" ]]; then
  bundle exec ruby verification/queries/aggregate_certificates.rb "$output"
fi
if [[ -f "$output/concerns.json" ]]; then
  bundle exec ruby verification/models/concern_certificates.rb "$output"
fi
if [[ -f "$output/testing.rbs" ]]; then
  bundle exec ruby verification/testing/test_certificates.rb "$output"
fi
bundle exec ruby verification/returns/guard_certificates.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/queries/unsaved_projection_conformance.rb
)
lean --run verification/lean/Scalar.lean | (
  cd test/fixture/shop
  bundle exec ruby ../../../verification/values/scalar_conformance.rb
)
lean --run verification/lean/Broadcast.lean | (
  cd test/fixture/shop
  bundle exec ruby ../../../verification/web/broadcast_conformance.rb
)
lean --run verification/contracts/gems/actionpack/strong_parameters/StrongParameters.lean | (
  cd test/fixture/shop
  bundle exec ruby ../../../verification/contracts/gems/actionpack/strong_parameters/strong_parameters_conformance.rb
)
lean --run verification/lean/Action.lean | (
  cd test/fixture/shop
  bundle exec ruby ../../../verification/web/action_conformance.rb
)
lean --run verification/lean/Update.lean | (
  cd test/fixture/shop
  bundle exec ruby ../../../verification/queries/update_conformance.rb
)
cd verification
build=$(mktemp -d)
trap 'rm -f "$build/IndexedReturn.olean" "$build/LocalReturn.olean" "$build/DependencyRecord.olean" "$build/DependencyTuple.olean" "$build/BranchReturn.olean" "$build/ReturningSelf.olean" "$build/LiteralMethod.olean" "$build/Receivers.olean" "$build/Joins.olean" "$build/Selection.olean" "$build/QueryBody.olean" "$build/Positionals.olean" "$build/Delegates.olean" "$build/Guard.olean" "$build/Assertions.olean" "$build/Concern.olean" "$build/Aggregate.olean" "$build/Scopes.olean" "$build/Commands.olean" "$build/Enum.olean" "$build/Projection.olean" "$build/Constructor.olean" && rmdir "$build"' EXIT
lean -o "$build/Projection.olean" lean/Projection.lean
lean -o "$build/LiteralMethod.olean" lean/LiteralMethod.lean
LEAN_PATH="$build" lean "$output/LiteralChecks.lean"
LEAN_PATH="$build" lean -o "$build/BranchReturn.olean" lean/BranchReturn.lean
LEAN_PATH="$build" lean "$output/BranchChecks.lean"
LEAN_PATH="$build" lean -o "$build/DependencyTuple.olean" lean/DependencyTuple.lean
LEAN_PATH="$build" lean "$output/DependencyTuples.lean"
LEAN_PATH="$build" lean -o "$build/DependencyRecord.olean" lean/DependencyRecord.lean
LEAN_PATH="$build" lean "$output/DependencyRecords.lean"
LEAN_PATH="$build" lean -o "$build/LocalReturn.olean" lean/LocalReturn.lean
LEAN_PATH="$build" lean "$output/LocalReturns.lean"
LEAN_PATH="$build" lean -o "$build/IndexedReturn.olean" lean/IndexedReturn.lean
LEAN_PATH="$build" lean "$output/IndexedChecks.lean"
lean -o "$build/ReturningSelf.olean" lean/ReturningSelf.lean
LEAN_PATH="$build" lean "$output/SelfChecks.lean"
LEAN_PATH="$build" lean "$output/Certificates.lean"
if [[ -d "$output/app" ]]; then
  LEAN_PATH="$build" lean -o "$build/Constructor.olean" lean/Constructor.lean
  LEAN_PATH="$build" lean "$output/app/Stored.lean"
  LEAN_PATH="$build" lean "$output/sig/DependencyStored.lean"
fi
if [[ -f "$output/app/models.json" ]]; then
  lean -o "$build/Enum.olean" lean/Enum.lean
  LEAN_PATH="$build" lean "$output/app/Status.lean"
fi
if [[ -f "$output/dsl_trace.json" ]]; then
  lean -o "$build/Commands.olean" lean/Commands.lean
  LEAN_PATH="$build" lean "$output/app/CommandsShop.lean"
fi
if [[ -f "$output/scopes.json" ]]; then
  lean -o "$build/Scopes.olean" lean/Scopes.lean
  LEAN_PATH="$build" lean "$output/ShopScopes.lean"
fi
if [[ -f "$output/aggregate_rule.json" ]]; then
  lean -o "$build/Aggregate.olean" lean/Aggregate.lean
  LEAN_PATH="$build" lean "$output/ShopSum.lean"
fi
if [[ -f "$output/id_trace.json" ]]; then
  lean --run lean/Keys.lean | bundle exec ruby models/id_conformance.rb "$output"
fi
if [[ -f "$output/concerns.json" ]]; then
  lean -o "$build/Concern.olean" lean/Concern.lean
  LEAN_PATH="$build" lean "$output/ShopConcern.lean"
fi
if [[ -f "$output/testing.rbs" ]]; then
  lean -o "$build/Assertions.olean" lean/Assertions.lean
  LEAN_PATH="$build" lean "$output/ShopAssertions.lean"
fi
lean -o "$build/Guard.olean" lean/Guard.lean
LEAN_PATH="$build" lean "$output/GuardChecks.lean"
if [[ -f "$output/dynamic_trace.json" ]]; then
  bundle exec ruby returns/delegate_certificates.rb "$output"
  lean -o "$build/Positionals.olean" lean/Positionals.lean
  LEAN_PATH="$build" lean -o "$build/Delegates.olean" lean/Delegates.lean
  LEAN_PATH="$build" lean "$output/DelegateChecks.lean"
fi
if [[ -f "$output/query_conformance.json" ]]; then
  bundle exec ruby queries/query_certificates.rb "$output"
  lean -o "$build/QueryBody.olean" lean/QueryBody.lean
  LEAN_PATH="$build" lean "$output/QueryChecks.lean"
fi
if [[ -f "$output/selection_trace.json" ]]; then
  bundle exec ruby queries/selection_certificates.rb "$output"
  lean -o "$build/Selection.olean" lean/Selection.lean
  LEAN_PATH="$build" lean "$output/SelectChecks.lean"
fi
if [[ -f "$output/join_trace.json" ]]; then
  bundle exec ruby queries/join_certificates.rb "$output"
  lean -o "$build/Joins.olean" lean/Joins.lean
  LEAN_PATH="$build" lean "$output/JoinChecks.lean"
fi
if [[ -f "$output/consumer_trace.json" ]]; then
  bundle exec ruby returns/receiver_certificates.rb "$output"
  lean -o "$build/Receivers.olean" lean/Receivers.lean
  LEAN_PATH="$build" lean "$output/ReceiverChecks.lean"
fi
