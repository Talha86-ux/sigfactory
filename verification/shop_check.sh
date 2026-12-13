#!/usr/bin/env bash
# Run from outside Bundler so the shop can activate its own locked dependencies.
set -euo pipefail
cache=$(cd "${1:?expected cache directory}" && pwd)
mkdir "${2:?expected new output directory}"
output=$(cd "$2" && pwd)
cd "$(dirname "$0")/.."
bundle exec ruby verification/shop.rb "$cache" > "$output/source.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/finder_replay.rb >&2
  bundle exec ruby ../../../verification/runtime.rb "$output/source.json"
) > "$output/runtime.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/dynamic_trace.rb "$output/runtime.json"
) > "$output/dynamic_trace.json"
bundle exec ruby verification/delegates.rb "$output" "$cache"
bundle exec ruby verification/environment.rb "$output/source.json" "$output/runtime.json" "$output/sig"
bundle exec ruby verification/dependency_storage_environment.rb "$output/runtime.json" "$output/sig"
bundle exec rbs -I "$output/sig" validate
bundle exec ruby verification/dependency_storage_callers.rb "$output/sig"
bundle exec ruby verification/callers.rb "$output/sig"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/constructor_replay.rb "$output/app"
  bundle exec ruby ../../../verification/models.rb "$output/app"
  bundle exec ruby ../../../verification/dsl_trace.rb > "$output/dsl_trace.json"
)
bundle exec ruby verification/dsl.rb "$output" "$cache"
bundle exec rbs -I "$output/sig" -I "$output/app" validate
bundle exec ruby verification/constructor_callers.rb "$output/app/constructors.rbs" "$output/sig/readers.rbs"
bundle exec ruby verification/model_callers.rb "$output"
bundle exec ruby verification/dsl_callers.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/concern_trace.rb > "$output/concern_trace.json"
  bundle exec ruby ../../../verification/id_trace.rb "$output/app/constructors.json" > "$output/id_trace.json"
  bundle exec ruby ../../../verification/aggregate_trace.rb > "$output/aggregates.json"
  bundle exec ruby ../../../verification/scope_trace.rb "$output/app/dsl.json"
) > "$output/scopes.json"
bundle exec ruby verification/aggregates.rb "$output" "$cache"
bundle exec ruby verification/scopes.rb "$output"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/app/models.rbs" -I "$output/scoped.rbs" -I "$output/conversions.rbs" validate
bundle exec ruby verification/scope_callers.rb "$output"
bundle exec ruby verification/aggregate_callers.rb "$output"
bundle exec ruby verification/id_signatures.rb "$output"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/key_models.rbs" -I "$output/key_scopes.rbs" -I "$output/conversions.rbs" validate
bundle exec ruby verification/id_callers.rb "$output"
bundle exec ruby verification/concerns.rb "$output" "$cache"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/key_models.rbs" -I "$output/key_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" validate
bundle exec ruby verification/concern_callers.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby -Itest ../../../verification/test_trace.rb "$output/test_trace.json"
)
bundle exec ruby verification/test_contracts.rb "$output" "$cache"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/key_models.rbs" -I "$output/test_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" -I "$output/testing.rbs" validate
bundle exec ruby verification/test_callers.rb "$output"
bundle exec ruby verification/query_bodies.rb "$output" "$cache"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/query_replay.rb "$output"
)
bundle exec ruby verification/query_contracts.rb "$output"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/key_models.rbs" -I "$output/query_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" -I "$output/testing.rbs" -I "$output/queries.rbs" validate
bundle exec ruby verification/query_callers.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/selection_trace.rb "$output"
)
bundle exec ruby verification/selections.rb "$output" "$cache"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/selected_models.rbs" -I "$output/query_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" -I "$output/testing.rbs" -I "$output/queries.rbs" -I "$output/selections.rbs" validate
bundle exec ruby verification/selection_callers.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/join_trace.rb "$output"
)
bundle exec ruby verification/joins.rb "$output" "$cache"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/selected_models.rbs" -I "$output/query_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" -I "$output/testing.rbs" -I "$output/joined.rbs" -I "$output/selections.rbs" validate
bundle exec ruby verification/join_callers.rb "$output"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/consumer_trace.rb
) > "$output/consumer_trace.json"
bundle exec ruby verification/consumers.rb "$output"
bundle exec rbs -I "$output/sig" -I "$output/app/constructors.rbs" -I "$output/consumer_models.rbs" -I "$output/consumer_scopes.rbs" -I "$output/conversions.rbs" -I "$output/concerns.rbs" -I "$output/consumer_testing.rbs" -I "$output/joined.rbs" -I "$output/selections.rbs" -I "$output/consumers.rbs" validate
bundle exec ruby verification/consumer_callers.rb "$output"
bundle exec ruby verification/shop_diagnostics.rb "$output"
