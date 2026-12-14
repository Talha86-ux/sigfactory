#!/usr/bin/env bash
# Run from outside Bundler so the shop can activate its own locked dependencies.
set -euo pipefail
cache=$(cd "${1:?expected cache directory}" && pwd)
mkdir "${2:?expected new output directory}"
output=$(cd "$2" && pwd)
cd "$(dirname "$0")/../.."
bundle exec ruby verification/shop/shop.rb "$cache" > "$output/source.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/queries/finder_conformance.rb >&2
  bundle exec ruby ../../../verification/shop/runtime.rb "$output/source.json"
) > "$output/runtime.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/shop/dynamic_trace.rb "$output/runtime.json"
) > "$output/dynamic_trace.json"
bundle exec ruby verification/returns/delegates.rb "$output" "$cache"
bundle exec ruby verification/dependencies/environment.rb "$output/source.json" "$output/runtime.json" "$output/sig"
bundle exec ruby verification/returns/dependency_storage_environment.rb "$output/runtime.json" "$output/sig"
bundle exec rbs -I "$output/sig" validate
bundle exec ruby verification/returns/dependency_storage_callers.rb "$output/sig"
bundle exec ruby verification/returns/callers.rb "$output/sig"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/returns/constructor_conformance.rb "$output/app"
  bundle exec ruby ../../../verification/models/models.rb "$output/app"
  bundle exec ruby ../../../verification/models/dsl_trace.rb > "$output/dsl_trace.json"
)
bundle exec ruby verification/models/dsl.rb "$output" "$cache"
bundle exec rbs -I "$output/sig" -I "$output/app" validate
bundle exec ruby verification/returns/constructor_callers.rb "$output/app/constructors.rbs" "$output/sig/readers.rbs"
bundle exec ruby verification/models/model_callers.rb "$output"
bundle exec ruby verification/models/dsl_callers.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/models/concern_trace.rb > "$output/concern_trace.json"
  bundle exec ruby ../../../verification/models/id_trace.rb "$output/app/constructors.json" > "$output/id_trace.json"
  bundle exec ruby ../../../verification/queries/aggregate_trace.rb > "$output/aggregates.json"
  bundle exec ruby ../../../verification/queries/scope_trace.rb "$output/app/dsl.json"
) > "$output/scopes.json"
bundle exec ruby verification/queries/aggregates.rb "$output" "$cache"
bundle exec ruby verification/queries/scopes.rb "$output"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/app/models.rbs" -I "$output/scoped.rbs" -I "$output/conversions.rbs" validate
bundle exec ruby verification/queries/scope_callers.rb "$output"
bundle exec ruby verification/queries/aggregate_callers.rb "$output"
bundle exec ruby verification/models/id_signatures.rb "$output"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/key_models.rbs" -I "$output/key_scopes.rbs" -I "$output/conversions.rbs" validate
bundle exec ruby verification/models/id_callers.rb "$output"
bundle exec ruby verification/models/concerns.rb "$output" "$cache"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/key_models.rbs" -I "$output/key_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" validate
bundle exec ruby verification/models/concern_callers.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby -Itest ../../../verification/testing/test_trace.rb "$output/test_trace.json"
)
bundle exec ruby verification/testing/test_contracts.rb "$output" "$cache"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/key_models.rbs" -I "$output/test_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" -I "$output/testing.rbs" validate
bundle exec ruby verification/testing/test_callers.rb "$output"
bundle exec ruby verification/queries/query_bodies.rb "$output" "$cache"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/queries/query_conformance.rb "$output"
)
bundle exec ruby verification/queries/query_contracts.rb "$output"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/key_models.rbs" -I "$output/query_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" -I "$output/testing.rbs" -I "$output/queries.rbs" validate
bundle exec ruby verification/queries/query_callers.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/queries/selection_trace.rb "$output"
)
bundle exec ruby verification/queries/selections.rb "$output" "$cache"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/selected_models.rbs" -I "$output/query_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" -I "$output/testing.rbs" -I "$output/queries.rbs" -I "$output/selections.rbs" validate
bundle exec ruby verification/queries/selection_callers.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/queries/join_trace.rb "$output"
)
bundle exec ruby verification/queries/joins.rb "$output" "$cache"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/selected_models.rbs" -I "$output/query_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" -I "$output/testing.rbs" -I "$output/joined.rbs" -I "$output/selections.rbs" validate
bundle exec ruby verification/queries/join_callers.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/queries/consumer_trace.rb
) > "$output/consumer_trace.json"
bundle exec ruby verification/queries/consumers.rb "$output"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/consumer_models.rbs" -I "$output/consumer_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" -I "$output/consumer_testing.rbs" -I "$output/joined.rbs" -I "$output/selections.rbs" -I "$output/consumers.rbs" validate
bundle exec ruby verification/queries/consumer_callers.rb "$output"
bundle exec ruby verification/shop/shop_diagnostics.rb "$output"
