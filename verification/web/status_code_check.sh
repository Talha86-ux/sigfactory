#!/usr/bin/env bash
# Check one contract end to end: Rack::Utils.status_code in the shop's rack.
# Observe the method in the shop bundle, write its signature, prove it in Lean
# against the observation, and run Steep on the same callers with the untyped
# signature and with the contract. Run it from outside Bundler.
set -euo pipefail
cache=$(cd "${1:?expected verified shop archive cache}" && pwd)
mkdir "${2:?expected new output directory}"
output=$(cd "$2" && pwd)
cd "$(dirname "$0")/../.."
(
  cd test/fixture/shop
  bundle exec ruby ../../../verification/web/status_code_observation.rb "$cache" "$output/observation.json"
)
bundle exec ruby verification/web/status_code_contract.rb write "$output"
bundle exec ruby verification/web/status_code_contract.rb certify "$output"
mkdir "$output/build"
LEAN_PATH="$output/build" lean -o "$output/build/StatusCode.olean" verification/lean/StatusCode.lean
LEAN_PATH="$output/build" lean "$output/StatusCodeCertificate.lean"
printf 'Lean checked the status_code certificate.\n'
bundle exec ruby verification/web/status_code_callers.rb "$output"
