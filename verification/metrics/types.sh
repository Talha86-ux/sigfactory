#!/usr/bin/env bash
# Counts a target's typed and untyped calls after `sigfactory init`, in a copy
# of the pinned submodule, and writes scarp's per-file CSV to OUT.
# The copy boots with a database of its own, as the plan allows for Writebook
# and Campfire. The submodule itself stays unchanged.
#
#   bash verification/metrics/types.sh verification/targets/writebook RUN OUT.csv
#
# RUN is an empty directory for the copy. BUNDLE_PATH, when set, keeps the
# installed gems between runs.
set -euo pipefail
checkout=$(cd "$(dirname "$0")/../.." && pwd)
target=$(cd "${1:?target directory}" && pwd)
run=${2:?run directory}
out=$(realpath -m "${3:?CSV path}")
mkdir -p "$run"
app="$run/app"
cp -r "$target" "$app"
rm -rf "$app/.git"
cd "$app"
# The pinned .ruby-version names a patch release a runner may not have; the
# bundle installs and boots on any Ruby 3.4.
ruby -e 'print RUBY_VERSION' > .ruby-version
bundler=$(ruby -e 'print File.read("Gemfile.lock")[/BUNDLED WITH\n\s+(\S+)/, 1]')
gem list -i bundler -v "$bundler" > /dev/null || gem install bundler -v "$bundler" --no-document
cat >> Gemfile <<GEMFILE

group :development do
  gem "sigfactory", path: "$checkout"
  gem "scarp", "0.1.0"
end
GEMFILE
# ractor-dispatch ships a signature that reopens Ractor as a module, which
# neither Steep nor scarp can load, so the collection leaves it out. oauth
# and oauth-tty ship signatures that name a type nothing declares; with
# either one loaded the checker reads no file of Lobsters at all.
ruby -I"$checkout/lib" -rsigfactory/init -e 'print Sigfactory::Init::COLLECTION_TEXT' > rbs_collection.yaml
printf 'gems:\n' >> rbs_collection.yaml
for gem in ractor-dispatch oauth oauth-tty; do
  printf '  - name: %s\n    ignore: true\n' "$gem" >> rbs_collection.yaml
done
# CodeTriage commits no database.yml, only the one its CI uses (Postgres on
# localhost, user postgres), which the metrics workflow gives it.
if [ ! -e config/database.yml ] && [ -e config/database.ci.yml ]; then
  cp config/database.ci.yml config/database.yml
fi
# Lobsters commits a sample only, with SQLite files inside the copy.
if [ ! -e config/database.yml ] && [ -e config/database.yml.sample ]; then
  cp config/database.yml.sample config/database.yml
fi
bundle "_${bundler}_" install --quiet
# db:prepare would also run the seeds, and CodeTriage's seeds enqueue jobs
# into Redis, so only the schema is loaded.
bundle "_${bundler}_" exec bin/rails db:create db:schema:load > /dev/null
bundle "_${bundler}_" exec sigfactory init
bundle "_${bundler}_" exec scarp stats --format=csv > "$out"
