#!/usr/bin/env bash
# Check the integration contracts with an archived dependency closure.
set -euo pipefail
lock=$(realpath "${1:?lockfile}")
cache=$(realpath "${2:?locked archive cache}")
inventory=$(realpath "${3:?portable run gems.json}")
report=$(realpath -m "${4:?new observation report}")
cd "$(dirname "$0")/../.."
state=$(mktemp -d)
trap 'ruby -rfileutils -e "FileUtils.remove_entry_secure(ARGV.fetch(0))" "$state"' EXIT
bundle exec ruby -e '
  require_relative "verification/testing/portable_integration"
  lock, cache, inventory = ARGV
  bytes = File.binread(lock)
  report = JSON.parse(File.read(inventory))
  raise "Unexpected inventory lock" unless report.fetch("lock") == Digest::SHA256.hexdigest(bytes)
  evidence = PortableIntegration.evidence(bytes, cache) or abort "Missing verified integration sources"
  puts JSON.pretty_generate(evidence)
' "$lock" "$cache" "$inventory" > "$state/evidence.json"
printf '%s\n' '{"actionpack":[],"rack-test":[],"minitest":[]}' > "$state/plan.json"
ruby verification/dependencies/archive_dependency.rb "$inventory" "$cache" "$state" --plan "$state/plan.json"
ruby verification/testing/integration_conformance.rb "$state/activation.tsv" "$state/evidence.json" > "$state/observations.json"
(set -o noclobber; cat "$state/observations.json" > "$report")
