#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
build=$(mktemp -d)
trap 'rm -f "$build/AssociationExtension.olean" "$build/LocalReturn.olean" "$build/DependencyTuple.olean" "$build/LiteralMethod.olean" "$build/Positionals.olean" "$build/Projection.olean" && rmdir "$build"' EXIT
lean Association.lean
lean -o "$build/LiteralMethod.olean" LiteralMethod.lean
LEAN_PATH="$build" lean BranchReturn.lean
LEAN_PATH="$build" lean -o "$build/DependencyTuple.olean" DependencyTuple.lean
LEAN_PATH="$build" lean DependencyRecord.lean
LEAN_PATH="$build" lean -o "$build/LocalReturn.olean" LocalReturn.lean
LEAN_PATH="$build" lean IndexedReturn.lean
lean ReturningSelf.lean
lean Enum.lean
lean Commands.lean
lean Scopes.lean
lean Aggregate.lean
lean Keys.lean
lean Concern.lean
lean Assertions.lean
lean AssertionPath.lean
lean Finder.lean
lean Update.lean
lean Action.lean
lean Parameters.lean
lean Routes.lean
lean Integration.lean
lean Cookie.lean
lean CookieWriter.lean
lean Redirect.lean
lean ControllerResponse.lean
lean ModelQuery.lean
lean TypedIdentifier.lean
lean MoneyAggregate.lean
lean -o "$build/AssociationExtension.olean" AssociationExtension.lean
LEAN_PATH="$build" lean NamedScope.lean
lean Broadcast.lean
lean Scalar.lean
lean --run Constant.lean | bundle exec ruby constant_replay.rb
lean --run ObjectTuple.lean | bundle exec ruby object_tuple_replay.rb
lean --run Numeric.lean | bundle exec ruby numeric_replay.rb
lean --run Format.lean | bundle exec ruby format_replay.rb
lean --run Tally.lean | bundle exec ruby tally_replay.rb
lean Guard.lean
lean QueryBody.lean
lean Selection.lean
lean Joins.lean
lean Receivers.lean
lean Pluck.lean
lean Forwarding.lean
lean -o "$build/Projection.olean" Projection.lean
LEAN_PATH="$build" lean Constructor.lean
lean Readers.lean
lean -o "$build/Positionals.olean" Positionals.lean
LEAN_PATH="$build" lean Delegates.lean
LEAN_PATH="$build" lean --run Replay.lean | ruby replay.rb
