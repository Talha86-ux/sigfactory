#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
# A new experiment goes into the directory of the behavior it describes;
# README.md lists the directories and the placement rule.
flat=$(find . -maxdepth 1 -type f \( -name '*.rb' -o -name '*.lean' \) | sort)
if [[ -n $flat ]]; then
  printf 'Move these files into an area directory (see verification/README.md):\n%s\n' "$flat" >&2
  exit 1
fi
# A marker that no reviewed method holds is the weakest premise; their count
# may only go down, and so may the listed methods that have no claim.
ruby metrics/premises.rb --check
ruby dependencies/method_review.rb check
bundle exec ruby metrics/premises_test.rb
bundle exec ruby metrics/call_gap_test.rb
bundle exec ruby metrics/declared_in_test.rb
bundle exec ruby signatures/candidates_test.rb
bundle exec ruby application/portable_standard_libraries_test.rb
bundle exec ruby dependencies/tree_digest_test.rb
bundle exec ruby dependencies/method_digests_test.rb
bundle exec ruby dependencies/method_review_test.rb
bundle exec ruby dependencies/active_definitions_test.rb
bundle exec ruby dependencies/run_evidence_test.rb
bundle exec ruby dependencies/closure_sources_test.rb
bundle exec ruby dependencies/evidence_check_test.rb
bundle exec ruby dependencies/installed_archives_test.rb
bundle exec ruby dependencies/loaded_gems_test.rb
bundle exec ruby dependencies/conformance_cache_test.rb
build=$(mktemp -d)
trap 'rm -f "$build/AssociationExtension.olean" "$build/LocalReturn.olean" "$build/DependencyTuple.olean" "$build/LiteralMethod.olean" "$build/Positionals.olean" "$build/Projection.olean" && rmdir "$build"' EXIT
lean lean/Association.lean
lean lean/Migration.lean
lean -o "$build/LiteralMethod.olean" lean/LiteralMethod.lean
LEAN_PATH="$build" lean lean/BranchReturn.lean
LEAN_PATH="$build" lean -o "$build/DependencyTuple.olean" lean/DependencyTuple.lean
LEAN_PATH="$build" lean lean/DependencyRecord.lean
LEAN_PATH="$build" lean -o "$build/LocalReturn.olean" lean/LocalReturn.lean
LEAN_PATH="$build" lean lean/IndexedReturn.lean
lean lean/ReturningSelf.lean
lean lean/Enum.lean
lean lean/Commands.lean
lean lean/Scopes.lean
lean lean/Aggregate.lean
lean lean/Keys.lean
lean lean/Concern.lean
lean lean/Assertions.lean
lean lean/AssertionPath.lean
lean lean/Finder.lean
lean lean/Update.lean
lean lean/Action.lean
# The contracts that live in folders of their own (contracts/README.md):
# each Lean model, then each test of the folder. A certificate must fail
# when its subject is taken away, and such a test runs Lean on made-up
# output folders.
bundle exec ruby contracts/contracts_test.rb
bundle exec ruby contracts/conformance_test.rb
bundle exec ruby contracts/probe_test.rb
folder_contracts=$(bundle exec ruby contracts/list.rb)
while IFS=$'\t' read -r -u 3 contract folder model reads; do
  if [[ $model != - ]]; then
    lean "$model"
  fi
  for test in "$folder"/*_test.rb; do
    if [[ -f $test ]]; then
      bundle exec ruby "$test"
    fi
  done
done 3<<< "$folder_contracts"
lean lean/Routes.lean
lean lean/Integration.lean
lean lean/Capybara.lean
lean lean/Devise.lean
lean lean/Cookie.lean
bundle exec ruby web/cookie_certificates_test.rb
lean lean/CookieWriter.lean
bundle exec ruby web/cookie_writer_certificates_test.rb
lean lean/Redirect.lean
bundle exec ruby web/redirect_certificates_test.rb
lean lean/ControllerResponse.lean
bundle exec ruby web/application_certificates_test.rb
lean lean/ModelQuery.lean
lean lean/TypedIdentifier.lean
lean lean/MoneyAggregate.lean
lean -o "$build/AssociationExtension.olean" lean/AssociationExtension.lean
LEAN_PATH="$build" lean lean/NamedScope.lean
lean lean/Broadcast.lean
lean lean/Scalar.lean
lean lean/Blank.lean
lean lean/GemConstant.lean
lean --run lean/Constant.lean | bundle exec ruby values/constant_conformance.rb
lean --run lean/ObjectTuple.lean | bundle exec ruby values/object_tuple_conformance.rb
lean --run lean/Numeric.lean | bundle exec ruby values/numeric_conformance.rb
lean --run lean/Format.lean | bundle exec ruby values/format_conformance.rb
lean --run lean/Tally.lean | bundle exec ruby values/tally_conformance.rb
lean lean/Guard.lean
lean lean/QueryBody.lean
lean lean/Selection.lean
lean lean/Joins.lean
lean lean/Receivers.lean
lean lean/Pluck.lean
lean lean/Forwarding.lean
lean lean/KeywordHash.lean
lean lean/KeywordNames.lean
lean -o "$build/Projection.olean" lean/Projection.lean
LEAN_PATH="$build" lean lean/Constructor.lean
lean lean/Readers.lean
lean -o "$build/Positionals.olean" lean/Positionals.lean
LEAN_PATH="$build" lean lean/Delegates.lean
LEAN_PATH="$build" lean --run lean/Conformance.lean | ruby signatures/conformance.rb
