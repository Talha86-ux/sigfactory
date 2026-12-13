#!/usr/bin/env bash
# Check the Rails layer of a status Symbol on a target application: observe
# rack_status_code and head in a booted copy, write their signatures, prove
# them in Lean against the observation, and check the target's own files
# with the untyped collection and with the contract. The copy must be
# prepared as the skill says (bundle, test database, sigfactory init).
set -euo pipefail
app=$(cd "${1:?expected a prepared copy of the target application}" && pwd)
cache=$(cd "${2:?expected the anchored archive cache of that target}" && pwd)
mkdir "${3:?expected new output directory}"
output=$(cd "$3" && pwd)
cd "$(dirname "$0")/../.."
(
  cd "$app"
  RAILS_ENV=test bundle exec bin/rails runner "$OLDPWD/verification/web/rails_status_observation.rb" "$cache" "$output/observation.json"
)
bundle exec ruby verification/web/rails_status_contract.rb write "$output"
bundle exec ruby verification/web/rails_status_contract.rb certify "$output"
mkdir "$output/build"
LEAN_PATH="$output/build" lean -o "$output/build/StatusCode.olean" verification/lean/StatusCode.lean
LEAN_PATH="$output/build" lean "$output/RailsStatusCertificate.lean"
printf 'Lean checked the Rails status certificate.\n'
ruby verification/web/rails_status_callers.rb "$app" "$output"
