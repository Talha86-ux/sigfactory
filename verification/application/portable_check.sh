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
target_gemfile=$conformance_gemfile
if [[ -n ${SIGFACTORY_TARGET_GEMFILE:-} ]]; then
  target_gemfile=$(cd "$(dirname "$SIGFACTORY_TARGET_GEMFILE")" && pwd)/$(basename "$SIGFACTORY_TARGET_GEMFILE")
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
conformance() {
  local evidence=(SIGFACTORY_RUN_EVIDENCE="$output/evidence" SIGFACTORY_REACHED="$output/reached" SIGFACTORY_INVENTORY="$output/gems.json")
  if [[ -z ${SIGFACTORY_CONFORMANCE_CACHE:-} ]]; then
    env "${evidence[@]}" bundle exec ruby -r "$root/verification/dependencies/run_evidence.rb" "$@"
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
  env "${evidence[@]}" bundle exec ruby -r "$root/verification/dependencies/run_evidence.rb" "$@" > "$out" 2> "$err" || status=$?
  cat "$out"
  cat "$err" >&2
  if [[ $status == 0 && $keep == 3 ]]; then
    env "${evidence[@]}" ruby "$root/verification/dependencies/conformance_cache.rb" store "$SIGFACTORY_CONFORMANCE_CACHE" "$key" "$out" "$err"
  fi
  rm -f "$key" "$out" "$err"
  return "$status"
}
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
bundle exec ruby verification/web/portable_route_plan.rb "$app" "$cache" > "$output/route_plan.json"
(
  # When the target's bundle is not the one the shop boots on (only it is
  # named, or both are named apart, as for a target moved to another
  # release), the route conformance boots the target's own copy, which holds that
  # Gemfile, in its test environment: its draw block needs the app's gems
  # and models.
  if [[ -n $target_gemfile && $target_gemfile != "$conformance_gemfile" ]]; then
    target_bundle
    export SIGFACTORY_ROUTE_APP=${target_gemfile%/*}
  else
    conformance_bundle
  fi
  conformance "$root"/verification/web/route_plan_conformance.rb "$output/route_plan.json"
) > "$output/route_observations.json"
# A named route helper in a view, a controller test, and a system test, on
# the same boot as the route conformance.
(
  if [[ -n $target_gemfile && $target_gemfile != "$conformance_gemfile" ]]; then
    target_bundle
    export SIGFACTORY_ROUTE_APP=${target_gemfile%/*}
  else
    conformance_bundle
  fi
  conformance "$root"/verification/web/route_helper_conformance.rb
) > "$output/route_helper_observations.json"
bundle exec ruby verification/web/portable_cookies.rb "$app/Gemfile.lock" "$cache" > "$output/cookie_plan.json"
(
  conformance_bundle
  conformance "$root"/verification/web/cookie_conformance.rb "$output/cookie_plan.json"
) > "$output/cookie_observations.json"
bundle exec ruby verification/web/portable_redirects.rb "$app/Gemfile.lock" "$cache" > "$output/redirect_plan.json"
(
  conformance_bundle
  conformance "$root"/verification/web/redirect_conformance.rb "$output/redirect_plan.json"
) > "$output/redirect_observations.json"
bundle exec ruby verification/web/portable_controller_responses.rb "$app/Gemfile.lock" "$cache" > "$output/controller_response_plan.json"
(
  conformance_bundle
  conformance "$root"/verification/web/controller_response_conformance.rb "$output/controller_response_plan.json"
) > "$output/controller_response_observations.json"
# The dispatch and strong parameter cases come from their Lean models; the
# conformances run each case through the gems' own callbacks and parameters.
lean --run verification/lean/Action.lean > "$output/action_cases.txt"
(
  conformance_bundle
  conformance "$root"/verification/web/action_conformance.rb "$output/action_cases.txt"
) > "$output/action_observations.txt"
# The contracts that live in folders of their own (verification/contracts).
# No line here names one: the list gives those that the app's lock calls
# for, each with its folder and its Lean model. A conformance runs on the
# cases its model prints.
bundle exec ruby verification/contracts/list.rb "$app/Gemfile.lock" > "$output/contracts.txt"
while IFS=$'\t' read -r -u 3 contract folder model; do
  mkdir -p "$output/contracts/$contract"
  if [[ -f $folder/${contract}_conformance.rb ]]; then
    lean --run "$model" > "$output/contracts/$contract/cases.txt"
    (
      conformance_bundle
      conformance "$folder/${contract}_conformance.rb" "$output/contracts/$contract/cases.txt"
    ) > "$output/contracts/$contract/observations.txt"
  fi
done 3< "$output/contracts.txt"
bundle exec ruby verification/queries/portable_model_queries.rb "$app/Gemfile.lock" "$cache" > "$output/model_query_plan.json"
(
  conformance_bundle
  conformance "$root"/verification/queries/model_query_conformance.rb "$output/model_query_plan.json"
) > "$output/model_query_observations.json"
# The writers a model's own class and mixins define above Active Record, read
# from a booted copy of the target; without one, no column writer is typed
# on a model whose Model.new is not.
(
  if [[ -n $target_gemfile ]]; then
    target_bundle
    conformance "$root"/verification/models/writer_conformance.rb "${target_gemfile%/*}" 2>/dev/null ||
      echo '{"unresolved": "the copy of the target did not boot"}'
  else
    echo '{"unresolved": "no booted copy of the target"}'
  fi
) > "$output/writer_observations.json"
bundle exec ruby verification/models/portable_typed_ids.rb "$app" "$cache" > "$output/typed_id_plan.json"
(
  conformance_bundle
  conformance "$root"/verification/models/typed_id_conformance.rb "$output/typed_id_plan.json"
) > "$output/typed_id_observations.json"
bundle exec ruby verification/models/portable_money.rb "$app" "$cache" > "$output/money_plan.json"
(
  conformance_bundle
  conformance "$root"/verification/models/money_conformance.rb "$output/money_plan.json"
) > "$output/money_observations.json"
(
  target_bundle
  conformance "$root"/verification/testing/nokogiri_conformance.rb "$app/Gemfile.lock"
) > "$output/nokogiri_observations.json"
bundle exec ruby -e \
  'require_relative "verification/testing/portable_capybara"; puts JSON.pretty_generate(PortableCapybara.plan(File.binread(ARGV.fetch(0)), ARGV.fetch(1)))' \
  "$app/Gemfile.lock" "$cache" > "$output/capybara_plan.json"
(
  target_bundle
  conformance "$root"/verification/testing/capybara_conformance.rb "$output/capybara_plan.json"
) > "$output/capybara_observations.json"
# The integration test's requests and assertions need no app: the
# conformance runs them on the target's gems against a Rack lambda.
bundle exec ruby -e \
  'require_relative "verification/testing/portable_integration"; puts JSON.pretty_generate(PortableIntegration.evidence(File.binread(ARGV.fetch(0)), ARGV.fetch(1)) || { unresolved: "no verified integration sources" })' \
  "$app/Gemfile.lock" "$cache" > "$output/integration_evidence.json"
(
  target_bundle
  conformance "$root"/verification/testing/integration_conformance.rb - "$output/integration_evidence.json"
) > "$output/integration_observations.json"
bundle exec ruby -e \
  'require_relative "verification/web/portable_devise"; plan = PortableDevise.plan(File.binread(ARGV.fetch(0)), ARGV.fetch(1)); plan[:requests] = PortableDevise.mappings(File.binread(ARGV.fetch(2))) unless plan[:unresolved]; puts JSON.pretty_generate(plan)' \
  "$app/Gemfile.lock" "$cache" "$app/config/routes.rb" > "$output/devise_plan.json"
(
  target_bundle
  conformance "$root"/verification/web/devise_conformance.rb "$output/devise_plan.json"
) > "$output/devise_observations.json"
bundle exec ruby verification/dependencies/portable_gem_constants.rb "$app" > "$output/gem_constant_plan.json"
(
  target_bundle
  conformance "$root"/verification/dependencies/gem_constant_conformance.rb "$output/gem_constant_plan.json"
) > "$output/gem_constant_observations.json"
bundle exec ruby verification/application/portable_standard_libraries.rb > "$output/standard_library_plan.json"
(
  target_bundle
  conformance "$root"/verification/application/library_surface_conformance.rb "$app/Gemfile.lock" "$app" "$output/standard_library_plan.json"
) > "$output/library_surface_observations.json"
if [[ ${#candidate_paths[@]} -gt 0 ]]; then
  bundle exec ruby verification/signatures/candidates.rb plan "${candidate_paths[@]}" > "$output/candidate_plan.json"
  (
    target_bundle
    conformance "$root"/verification/signatures/candidate_conformance.rb "$output/candidate_plan.json" "$app/Gemfile.lock" "$output/library_surface_observations.json"
  ) > "$output/candidate_observations.json"
fi
bundle exec ruby verification/web/portable_application.rb "$app/Gemfile.lock" "$cache" > "$output/application_plan.json"
(
  conformance_bundle
  conformance "$root"/verification/web/application_conformance.rb "$output/application_plan.json"
) > "$output/application_observations.json"
bundle exec ruby -e \
  'require_relative "verification/dependencies/inventory"; require_relative "verification/values/portable_duration"; puts JSON.pretty_generate(PortableDuration.plan(File.binread(ARGV.fetch(0)), ARGV.fetch(1)))' \
  "$app/Gemfile.lock" "$cache" > "$output/duration_plan.json"
(
  conformance_bundle
  conformance "$root"/verification/values/duration_conformance.rb "$output/duration_plan.json"
) > "$output/duration_observations.json"
bundle exec ruby verification/values/portable_core_ext.rb "$app/Gemfile.lock" "$cache" > "$output/core_ext_plan.json"
(
  conformance_bundle
  conformance "$root"/verification/values/core_ext_conformance.rb "$output/core_ext_plan.json"
) > "$output/core_ext_observations.json"
conformance verification/testing/assertion_calls_conformance.rb "$app/Gemfile.lock" "$cache" > "$output/assertion_call_observations.json"
conformance verification/testing/cable_assertion_conformance.rb "$app/Gemfile.lock" "$cache" > "$output/cable_assertion_observations.json"
conformance verification/models/global_id_conformance.rb "$app/Gemfile.lock" "$cache" > "$output/global_id_observations.json"
bundle exec ruby -e \
  'require_relative "verification/dependencies/inventory"; require_relative "verification/queries/portable_transaction"; puts JSON.pretty_generate(PortableTransaction.plan(File.binread(ARGV.fetch(0)), ARGV.fetch(1)))' \
  "$app/Gemfile.lock" "$cache" > "$output/transaction_plan.json"
(
  conformance_bundle
  conformance "$root"/verification/queries/transaction_conformance.rb "$output/transaction_plan.json"
) > "$output/transaction_observations.json"
bundle exec ruby -e \
  'require_relative "verification/dependencies/inventory"; require_relative "verification/models/portable_reader_expressions"; puts JSON.pretty_generate(PortableReaderExpressions.plan(File.binread(ARGV.fetch(0)), ARGV.fetch(1)))' \
  "$app/Gemfile.lock" "$cache" > "$output/reader_expression_plan.json"
(
  conformance_bundle
  conformance "$root"/verification/models/reader_expression_conformance.rb "$output/reader_expression_plan.json"
) > "$output/reader_expression_observations.json"
bundle exec ruby verification/queries/portable_temporal.rb "$app/Gemfile.lock" "$cache" > "$output/temporal_postgres_plan.json"
(
  target_bundle
  conformance "$root"/verification/queries/temporal_postgres_conformance.rb "$output/temporal_postgres_plan.json"
) > "$output/temporal_postgres_observations.json"
bundle exec ruby verification/dependencies/evidence_check.rb "$output/evidence"
if [[ -n $dependency_bundle ]]; then
  bundle exec ruby verification/application/portable.rb "$app" "$output" "$cache" "$dependency_bundle"
  bundle exec rbs --no-collection -I "$output/combined.rbs" validate
else
  bundle exec ruby verification/application/portable.rb "$app" "$output" "$cache"
fi
bundle exec rbs --no-collection -I "$output/application_surface.rbs" validate
# The last stages read the standard libraries too, and a candidate may
# return a class of one, so their signatures are validated with them.
mapfile -t stage_libraries < <(bundle exec ruby -rjson -e 'puts JSON.parse(File.read(ARGV.fetch(0))).fetch("standard_libraries").fetch("libraries", [])' "$output/portable.json")
for stage in standard_libraries candidates; do
  if [[ -f "$output/$stage.rbs" ]]; then
    bundle exec rbs --no-collection "${stage_libraries[@]/#/-r}" -I "$output/$stage.rbs" validate
  fi
done
bundle exec rbs -I "$output/portable.rbs" -I "$output/tests.rbs" validate
bundle exec ruby verification/application/portable_certificates.rb "$output"
if [[ -f "$output/CapybaraChecks.lean" ]]; then
  capybara_build=$(mktemp -d)
  (
    trap 'rm -f "$capybara_build/Capybara.olean"; rmdir "$capybara_build"' EXIT
    lean -o "$capybara_build/Capybara.olean" verification/lean/Capybara.lean
    LEAN_PATH="$capybara_build" lean "$output/CapybaraChecks.lean"
  )
fi
if [[ -f "$output/DeviseChecks.lean" ]]; then
  devise_build=$(mktemp -d)
  (
    trap 'rm -f "$devise_build/Devise.olean"; rmdir "$devise_build"' EXIT
    lean -o "$devise_build/Devise.olean" verification/lean/Devise.lean
    LEAN_PATH="$devise_build" lean "$output/DeviseChecks.lean"
  )
fi
if [[ -f "$output/DurationChecks.lean" ]]; then
  duration_build=$(mktemp -d)
  (
    trap 'rm -f "$duration_build/Duration.olean"; rmdir "$duration_build"' EXIT
    lean -o "$duration_build/Duration.olean" verification/lean/Duration.lean
    LEAN_PATH="$duration_build" lean "$output/DurationChecks.lean"
  )
fi
if [[ -f "$output/GemConstantChecks.lean" ]]; then
  gem_constant_build=$(mktemp -d)
  (
    trap 'rm -f "$gem_constant_build/GemConstant.olean"; rmdir "$gem_constant_build"' EXIT
    lean -o "$gem_constant_build/GemConstant.olean" verification/lean/GemConstant.lean
    LEAN_PATH="$gem_constant_build" lean "$output/GemConstantChecks.lean"
  )
fi
if [[ -f "$output/CoreExtChecks.lean" ]]; then
  core_ext_build=$(mktemp -d)
  (
    trap 'rm -f "$core_ext_build/Blank.olean"; rmdir "$core_ext_build"' EXIT
    lean -o "$core_ext_build/Blank.olean" verification/lean/Blank.lean
    LEAN_PATH="$core_ext_build" lean "$output/CoreExtChecks.lean"
  )
fi
build=$(mktemp -d)
trap 'rm -f "$build/ApplicationSurface.olean" "$build/DependencyCoverage.olean" "$build/Concern.olean" "$build/NamedScope.olean" "$build/AssociationExtension.olean" "$build/MoneyAggregate.olean" "$build/TypedIdentifier.olean" "$build/Enum.olean" "$build/ModelQuery.olean" "$build/ControllerResponse.olean" "$build/Redirect.olean" "$build/CookieWriter.olean" "$build/Cookie.olean" "$build/Integration.olean" "$build/ControllerTest.olean" "$build/Skeleton.olean" "$build/Routes.olean" "$build/Numeric.olean" "$build/ObjectTuple.olean" "$build/Scalar.olean" "$build/Action.olean" "$build/Finder.olean" "$build/AssertionPath.olean" && rmdir "$build"' EXIT
if [[ -n $dependency_bundle ]]; then
  lean -o "$build/DependencyCoverage.olean" verification/lean/DependencyCoverage.lean
  LEAN_PATH="$build" lean "$output/CompositionChecks.lean"
fi
lean -o "$build/AssertionPath.olean" verification/lean/AssertionPath.lean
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
    lean -o "$build/Transaction.olean" verification/lean/Transaction.lean
    LEAN_PATH="$build" lean "$output/TransactionChecks.lean"
  )
fi
if [[ -f "$output/GlobalIDChecks.lean" ]]; then
  (
    trap 'rm -f "$build/GlobalIDEncoding.olean"' EXIT
    lean -o "$build/GlobalIDEncoding.olean" verification/lean/GlobalIDEncoding.lean
    LEAN_PATH="$build" lean "$output/GlobalIDChecks.lean"
  )
fi
if [[ -f "$output/ReaderExpressionChecks.lean" ]]; then
  (
    trap 'rm -f "$build/ReaderExpression.olean"' EXIT
    lean -o "$build/ReaderExpression.olean" verification/lean/ReaderExpression.lean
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
while IFS=$'\t' read -r -u 3 contract folder model; do
  if [[ -f $output/contracts/$contract/signature.rbs ]]; then
    bundle exec rbs -I "$output/contracts/$contract/signature.rbs" validate
  fi
done 3< "$output/contracts.txt"
bundle exec rbs -I "$output/routed.rbs" validate
bundle exec rbs -I "$output/integrated.rbs" validate
bundle exec rbs -I "$output/cookies.rbs" validate
bundle exec rbs -I "$output/formatter.rbs" validate
bundle exec rbs -I "$output/redirects.rbs" validate
bundle exec rbs -I "$output/controller_responses.rbs" validate
bundle exec rbs -I "$output/model_queries.rbs" validate
bundle exec ruby verification/queries/finder_certificates.rb "$output"
lean -o "$build/Finder.olean" verification/lean/Finder.lean
LEAN_PATH="$build" lean "$output/FinderChecks.lean"
bundle exec ruby verification/web/action_certificates.rb "$output"
lean -o "$build/Action.olean" verification/lean/Action.lean
LEAN_PATH="$build" lean "$output/ActionChecks.lean"
bundle exec ruby verification/values/scalar_certificates.rb "$output"
lean -o "$build/Scalar.olean" verification/lean/Scalar.lean
LEAN_PATH="$build" lean "$output/ScalarChecks.lean"
bundle exec ruby verification/values/object_certificates.rb "$output"
lean -o "$build/ObjectTuple.olean" verification/lean/ObjectTuple.lean
LEAN_PATH="$build" lean "$output/ObjectChecks.lean"
bundle exec ruby verification/values/numeric_certificates.rb "$output"
lean -o "$build/Numeric.olean" verification/lean/Numeric.lean
LEAN_PATH="$build" lean "$output/NumericChecks.lean"
# The certificate of each folder contract: its writer reads the contract's
# folder of this run, and Lean checks what it wrote against the model.
while IFS=$'\t' read -r -u 3 contract folder model; do
  bundle exec ruby verification/contracts/certify.rb "$contract" "$output/contracts/$contract"
  if [[ -f $output/contracts/$contract/Checks.lean ]]; then
    contract_build=$(mktemp -d)
    (
      compiled=$contract_build/$(basename "$model" .lean).olean
      trap 'rm -f "$compiled"; rmdir "$contract_build"' EXIT
      lean -o "$compiled" "$model"
      LEAN_PATH="$contract_build" lean "$output/contracts/$contract/Checks.lean"
    )
  fi
done 3< "$output/contracts.txt"
bundle exec ruby verification/web/route_certificates.rb "$output"
lean -o "$build/Routes.olean" verification/lean/Routes.lean
LEAN_PATH="$build" lean "$output/RouteChecks.lean"
bundle exec ruby verification/testing/integration_certificates.rb "$output"
lean -o "$build/Integration.olean" verification/lean/Integration.lean
LEAN_PATH="$build" lean "$output/IntegrationChecks.lean"
bundle exec ruby verification/testing/controller_test_certificates.rb "$output"
lean -o "$build/ControllerTest.olean" verification/lean/ControllerTest.lean
LEAN_PATH="$build" lean "$output/ControllerTestChecks.lean"
bundle exec ruby verification/application/skeleton_certificates.rb "$output"
lean -o "$build/Skeleton.olean" verification/lean/Skeleton.lean
LEAN_PATH="$build" lean "$output/SkeletonChecks.lean"
bundle exec ruby verification/web/cookie_certificates.rb "$output"
lean -o "$build/Cookie.olean" verification/lean/Cookie.lean
LEAN_PATH="$build" lean "$output/CookieChecks.lean"
bundle exec ruby verification/web/cookie_writer_certificates.rb "$output"
lean -o "$build/CookieWriter.olean" verification/lean/CookieWriter.lean
LEAN_PATH="$build" lean "$output/CookieWriterChecks.lean"
bundle exec ruby verification/web/redirect_certificates.rb "$output"
lean -o "$build/Redirect.olean" verification/lean/Redirect.lean
LEAN_PATH="$build" lean "$output/RedirectChecks.lean"
bundle exec ruby verification/web/controller_response_certificates.rb "$output"
lean -o "$build/ControllerResponse.olean" verification/lean/ControllerResponse.lean
LEAN_PATH="$build" lean "$output/ControllerResponseChecks.lean"
bundle exec ruby verification/queries/model_query_certificates.rb "$output"
lean -o "$build/ModelQuery.olean" verification/lean/ModelQuery.lean
lean -o "$build/Enum.olean" verification/lean/Enum.lean
LEAN_PATH="$build" lean "$output/ModelQueryChecks.lean"
bundle exec ruby verification/models/typed_id_certificates.rb "$output"
lean -o "$build/TypedIdentifier.olean" verification/lean/TypedIdentifier.lean
LEAN_PATH="$build" lean "$output/TypedIdChecks.lean"
bundle exec ruby verification/models/money_certificates.rb "$output"
lean -o "$build/MoneyAggregate.olean" verification/lean/MoneyAggregate.lean
LEAN_PATH="$build" lean "$output/MoneyChecks.lean"
bundle exec ruby verification/models/association_extension_certificates.rb "$output"
lean -o "$build/AssociationExtension.olean" verification/lean/AssociationExtension.lean
LEAN_PATH="$build" lean "$output/AssociationExtensionChecks.lean"
bundle exec ruby verification/queries/named_scope_certificates.rb "$output"
LEAN_PATH="$build" lean -o "$build/NamedScope.olean" verification/lean/NamedScope.lean
LEAN_PATH="$build" lean "$output/NamedScopeChecks.lean"
bundle exec ruby verification/models/portable_concern_certificates.rb "$output"
lean -o "$build/Concern.olean" verification/lean/Concern.lean
LEAN_PATH="$build" lean "$output/PortableConcernChecks.lean"
bundle exec ruby verification/web/application_certificates.rb "$output"
lean -o "$build/ApplicationSurface.olean" verification/lean/ApplicationSurface.lean
LEAN_PATH="$build" lean "$output/ApplicationSurfaceChecks.lean"
# The generators after the conformances read the archives again. A question one
# of them added gets its answer here.
bundle exec ruby verification/dependencies/evidence_check.rb "$output/evidence" > /dev/null
