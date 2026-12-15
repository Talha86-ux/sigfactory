#!/usr/bin/env bash
# Exercise the archive, proof, and portable checking pipeline with a small fixture plan.
set -euo pipefail

cache=$(cd "${1:?expected verified shop archive cache}" && pwd)
mkdir "${2:?expected new output directory}"
output=$(cd "$2" && pwd)
cd "$(dirname "$0")/.."

printf 'Writing Lean verification output to %s\n' "$output"
bundle exec ruby verification/dependencies/inventory.rb test/fixture/shop/Gemfile.lock "$cache" > "$output/inventory.json"
cat > "$output/plan.json" <<'JSON'
{"rack":["rack","rack/null_logger","rack/events"],"rake":["rake"]}
JSON

if ! bash verification/dependencies/isolated_dependency_check.sh "$output/inventory.json" "$output/dependencies" \
  --archive "$cache" --plan "$output/plan.json" > "$output/dependencies.log" 2>&1; then
  tail -n 25 "$output/dependencies.log" >&2
  exit 1
fi
bundle exec ruby -rjson -e '
  count = JSON.parse(File.read(ARGV.fetch(0))).fetch("summary").fetch("total_rbs_members")
  abort "The smoke plan did not emit a dependency signature" unless count.positive?
  puts "Verified #{count} dependency method declarations"
' "$output/dependencies/coverage.json"

if ! bash verification/application/portable_check.sh test/fixture/shop "$cache" "$output/portable" \
  "$output/dependencies" > "$output/portable.log" 2>&1; then
  tail -n 25 "$output/portable.log" >&2
  exit 1
fi
bundle exec ruby verification/application/call_verdicts.rb "$output/portable/checked"
printf 'Checked the shop fixture. See %s\n' "$output/portable/portable.json"
