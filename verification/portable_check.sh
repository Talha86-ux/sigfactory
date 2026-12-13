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
cd "$(dirname "$0")/.."
bundle exec ruby verification/inventory.rb "$app/Gemfile.lock" "$cache" > "$output/gems.json"
bundle exec ruby verification/portable_route_plan.rb "$app" "$cache" > "$output/route_plan.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/route_plan_replay.rb "$output/route_plan.json"
) > "$output/route_observations.json"
bundle exec ruby verification/portable_cookies.rb "$app/Gemfile.lock" "$cache" > "$output/cookie_plan.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/cookie_replay.rb "$output/cookie_plan.json"
) > "$output/cookie_observations.json"
bundle exec ruby verification/portable_redirects.rb "$app/Gemfile.lock" "$cache" > "$output/redirect_plan.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/redirect_replay.rb "$output/redirect_plan.json"
) > "$output/redirect_observations.json"
bundle exec ruby verification/portable_controller_responses.rb "$app/Gemfile.lock" "$cache" > "$output/controller_response_plan.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/controller_response_replay.rb "$output/controller_response_plan.json"
) > "$output/controller_response_observations.json"
bundle exec ruby verification/portable_model_queries.rb "$app/Gemfile.lock" "$cache" > "$output/model_query_plan.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/model_query_replay.rb "$output/model_query_plan.json"
) > "$output/model_query_observations.json"
bundle exec ruby verification/portable_typed_ids.rb "$app" "$cache" > "$output/typed_id_plan.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/typed_id_replay.rb "$output/typed_id_plan.json"
) > "$output/typed_id_observations.json"
bundle exec ruby verification/portable_money.rb "$app" "$cache" > "$output/money_plan.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/money_replay.rb "$output/money_plan.json"
) > "$output/money_observations.json"
bundle exec ruby verification/portable_application.rb "$app/Gemfile.lock" "$cache" > "$output/application_plan.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/application_replay.rb "$output/application_plan.json"
) > "$output/application_observations.json"
bundle exec ruby -e \
  'require_relative "verification/inventory"; require_relative "verification/portable_duration"; puts JSON.pretty_generate(PortableDuration.plan(File.binread(ARGV.fetch(0)), ARGV.fetch(1)))' \
  "$app/Gemfile.lock" "$cache" > "$output/duration_plan.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/duration_replay.rb "$output/duration_plan.json"
) > "$output/duration_observations.json"
bundle exec ruby verification/assertion_calls_replay.rb "$app/Gemfile.lock" "$cache" > "$output/assertion_call_observations.json"
bundle exec ruby verification/cable_assertion_replay.rb "$app/Gemfile.lock" "$cache" > "$output/cable_assertion_observations.json"
bundle exec ruby verification/global_id_replay.rb "$app/Gemfile.lock" "$cache" > "$output/global_id_observations.json"
bundle exec ruby -e \
  'require_relative "verification/inventory"; require_relative "verification/portable_transaction"; puts JSON.pretty_generate(PortableTransaction.plan(File.binread(ARGV.fetch(0)), ARGV.fetch(1)))' \
  "$app/Gemfile.lock" "$cache" > "$output/transaction_plan.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/transaction_replay.rb "$output/transaction_plan.json"
) > "$output/transaction_observations.json"
bundle exec ruby -e \
  'require_relative "verification/inventory"; require_relative "verification/portable_reader_expressions"; puts JSON.pretty_generate(PortableReaderExpressions.plan(File.binread(ARGV.fetch(0)), ARGV.fetch(1)))' \
  "$app/Gemfile.lock" "$cache" > "$output/reader_expression_plan.json"
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/reader_expression_replay.rb "$output/reader_expression_plan.json"
) > "$output/reader_expression_observations.json"
if [[ -n $dependency_bundle ]]; then
  bundle exec ruby verification/portable.rb "$app" "$output" "$cache" "$dependency_bundle"
  bundle exec rbs --no-collection -I "$output/combined.rbs" validate
else
  bundle exec ruby verification/portable.rb "$app" "$output" "$cache"
fi
bundle exec rbs --no-collection -I "$output/application_surface.rbs" validate
bundle exec rbs -I "$output/portable.rbs" -I "$output/tests.rbs" validate
bundle exec ruby verification/portable_certificates.rb "$output"
if [[ -f "$output/DurationChecks.lean" ]]; then
  duration_build=$(mktemp -d)
  (
    trap 'rm -f "$duration_build/Duration.olean"; rmdir "$duration_build"' EXIT
    lean -o "$duration_build/Duration.olean" verification/Duration.lean
    LEAN_PATH="$duration_build" lean "$output/DurationChecks.lean"
  )
fi
build=$(mktemp -d)
trap 'rm -f "$build/ApplicationSurface.olean" "$build/DependencyCoverage.olean" "$build/Concern.olean" "$build/NamedScope.olean" "$build/AssociationExtension.olean" "$build/MoneyAggregate.olean" "$build/TypedIdentifier.olean" "$build/Enum.olean" "$build/ModelQuery.olean" "$build/ControllerResponse.olean" "$build/Redirect.olean" "$build/CookieWriter.olean" "$build/Cookie.olean" "$build/Integration.olean" "$build/Routes.olean" "$build/Parameters.olean" "$build/Numeric.olean" "$build/ObjectTuple.olean" "$build/Scalar.olean" "$build/Action.olean" "$build/Finder.olean" "$build/AssertionPath.olean" && rmdir "$build"' EXIT
if [[ -n $dependency_bundle ]]; then
  lean -o "$build/DependencyCoverage.olean" verification/DependencyCoverage.lean
  LEAN_PATH="$build" lean "$output/CompositionChecks.lean"
fi
lean -o "$build/AssertionPath.olean" verification/AssertionPath.lean
LEAN_PATH="$build" lean "$output/PortableChecks.lean"
if [[ -f "$output/AssertionCallChecks.lean" ]]; then
  LEAN_PATH="$build" lean "$output/AssertionCallChecks.lean"
fi
if [[ -f "$output/CableAssertionChecks.lean" ]]; then
  LEAN_PATH="$build" lean "$output/CableAssertionChecks.lean"
fi
if [[ -f "$output/TransactionChecks.lean" ]]; then
  (
    trap 'rm -f "$build/Transaction.olean"' EXIT
    lean -o "$build/Transaction.olean" verification/Transaction.lean
    LEAN_PATH="$build" lean "$output/TransactionChecks.lean"
  )
fi
if [[ -f "$output/GlobalIDChecks.lean" ]]; then
  (
    trap 'rm -f "$build/GlobalIDEncoding.olean"' EXIT
    lean -o "$build/GlobalIDEncoding.olean" verification/GlobalIDEncoding.lean
    LEAN_PATH="$build" lean "$output/GlobalIDChecks.lean"
  )
fi
if [[ -f "$output/ReaderExpressionChecks.lean" ]]; then
  (
    trap 'rm -f "$build/ReaderExpression.olean"' EXIT
    lean -o "$build/ReaderExpression.olean" verification/ReaderExpression.lean
    LEAN_PATH="$build" lean "$output/ReaderExpressionChecks.lean"
  )
fi
bundle exec rbs -I "$output/flow.rbs" validate
bundle exec rbs -I "$output/updates.rbs" validate
bundle exec rbs -I "$output/predicates.rbs" validate
bundle exec rbs -I "$output/effects.rbs" validate
bundle exec rbs -I "$output/scalars.rbs" validate
bundle exec rbs -I "$output/constants.rbs" validate
bundle exec rbs -I "$output/objects.rbs" validate
bundle exec rbs -I "$output/numeric.rbs" validate
bundle exec rbs -I "$output/formatted.rbs" validate
bundle exec rbs -I "$output/parameters.rbs" validate
bundle exec rbs -I "$output/routed.rbs" validate
bundle exec rbs -I "$output/integrated.rbs" validate
bundle exec rbs -I "$output/cookies.rbs" validate
bundle exec rbs -I "$output/formatter.rbs" validate
bundle exec rbs -I "$output/redirects.rbs" validate
bundle exec rbs -I "$output/controller_responses.rbs" validate
bundle exec rbs -I "$output/model_queries.rbs" validate
bundle exec ruby verification/finder_certificates.rb "$output"
lean -o "$build/Finder.olean" verification/Finder.lean
LEAN_PATH="$build" lean "$output/FinderChecks.lean"
bundle exec ruby verification/action_certificates.rb "$output"
lean -o "$build/Action.olean" verification/Action.lean
LEAN_PATH="$build" lean "$output/ActionChecks.lean"
bundle exec ruby verification/scalar_certificates.rb "$output"
lean -o "$build/Scalar.olean" verification/Scalar.lean
LEAN_PATH="$build" lean "$output/ScalarChecks.lean"
bundle exec ruby verification/object_certificates.rb "$output"
lean -o "$build/ObjectTuple.olean" verification/ObjectTuple.lean
LEAN_PATH="$build" lean "$output/ObjectChecks.lean"
bundle exec ruby verification/numeric_certificates.rb "$output"
lean -o "$build/Numeric.olean" verification/Numeric.lean
LEAN_PATH="$build" lean "$output/NumericChecks.lean"
bundle exec ruby verification/parameter_certificates.rb "$output"
lean -o "$build/Parameters.olean" verification/Parameters.lean
LEAN_PATH="$build" lean "$output/ParameterChecks.lean"
bundle exec ruby verification/route_certificates.rb "$output"
lean -o "$build/Routes.olean" verification/Routes.lean
LEAN_PATH="$build" lean "$output/RouteChecks.lean"
bundle exec ruby verification/integration_certificates.rb "$output"
lean -o "$build/Integration.olean" verification/Integration.lean
LEAN_PATH="$build" lean "$output/IntegrationChecks.lean"
bundle exec ruby verification/cookie_certificates.rb "$output"
lean -o "$build/Cookie.olean" verification/Cookie.lean
LEAN_PATH="$build" lean "$output/CookieChecks.lean"
bundle exec ruby verification/cookie_writer_certificates.rb "$output"
lean -o "$build/CookieWriter.olean" verification/CookieWriter.lean
LEAN_PATH="$build" lean "$output/CookieWriterChecks.lean"
bundle exec ruby verification/redirect_certificates.rb "$output"
lean -o "$build/Redirect.olean" verification/Redirect.lean
LEAN_PATH="$build" lean "$output/RedirectChecks.lean"
bundle exec ruby verification/controller_response_certificates.rb "$output"
lean -o "$build/ControllerResponse.olean" verification/ControllerResponse.lean
LEAN_PATH="$build" lean "$output/ControllerResponseChecks.lean"
bundle exec ruby verification/model_query_certificates.rb "$output"
lean -o "$build/ModelQuery.olean" verification/ModelQuery.lean
lean -o "$build/Enum.olean" verification/Enum.lean
LEAN_PATH="$build" lean "$output/ModelQueryChecks.lean"
bundle exec ruby verification/typed_id_certificates.rb "$output"
lean -o "$build/TypedIdentifier.olean" verification/TypedIdentifier.lean
LEAN_PATH="$build" lean "$output/TypedIdChecks.lean"
bundle exec ruby verification/money_certificates.rb "$output"
lean -o "$build/MoneyAggregate.olean" verification/MoneyAggregate.lean
LEAN_PATH="$build" lean "$output/MoneyChecks.lean"
bundle exec ruby verification/association_extension_certificates.rb "$output"
lean -o "$build/AssociationExtension.olean" verification/AssociationExtension.lean
LEAN_PATH="$build" lean "$output/AssociationExtensionChecks.lean"
bundle exec ruby verification/named_scope_certificates.rb "$output"
LEAN_PATH="$build" lean -o "$build/NamedScope.olean" verification/NamedScope.lean
LEAN_PATH="$build" lean "$output/NamedScopeChecks.lean"
bundle exec ruby verification/portable_concern_certificates.rb "$output"
lean -o "$build/Concern.olean" verification/Concern.lean
LEAN_PATH="$build" lean "$output/PortableConcernChecks.lean"
bundle exec ruby verification/application_certificates.rb "$output"
lean -o "$build/ApplicationSurface.olean" verification/ApplicationSurface.lean
LEAN_PATH="$build" lean "$output/ApplicationSurfaceChecks.lean"
