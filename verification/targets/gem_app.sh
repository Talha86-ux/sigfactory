#!/usr/bin/env bash
# Makes a copy of a target that runs the gem from this checkout, as an
# app does after `sigfactory init`:
#   verification/targets/gem_app.sh <target> <new folder>
# It starts from the booted copy that run.sh prepared and keeps under
# SIGFACTORY_TARGET_WORK, so run.sh runs first. own_results.rb and
# renamable.rb read such a copy. The copy runs in the test environment,
# whose database run.sh loaded for Lobsters and Writebook; CodeTriage's is
# the Postgres that its database.ci.yml names, and this script loads its
# schema there. It writes <new folder>.env for the scripts that read the copy.
set -euo pipefail
target=${1:?target: codetriage, lobsters or writebook}
app=${2:?new folder}
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
[[ -e $app ]] && { echo "$app exists; name a new folder" >&2; exit 2; }
commit=$(git -C "$root" ls-tree HEAD "verification/targets/$target" | awk '{print $3}')
work=${SIGFACTORY_TARGET_WORK:-/tmp/sigfactory-targets}/$target
booted=$work/booted-$commit
[[ -f $booted/.prepared ]] || { echo "run.sh has not prepared $booted" >&2; exit 2; }
scarp=$(sed -n 's/^    scarp (\([0-9.]*\))$/\1/p' "$root/Gemfile.lock" | head -1)

cp -a "$booted" "$app"
cd "$app"
unset BUNDLE_GEMFILE
export RAILS_ENV=test
printf '\ngem "sigfactory", path: "%s"\ngem "scarp", "%s", require: false\n' "$root" "$scarp" >> Gemfile
bundle install --quiet
if [[ $target == codetriage ]]; then
  bin/rails db:create db:schema:load > /dev/null
fi
bundle exec sigfactory init > /dev/null
# own_results.rb and renamable.rb run the scarp binary itself, which needs
# the rbs gem it was built with. <new folder>.env puts both where they look.
# It names the binary's own folder: the gem's exe/scarp is a Ruby script
# that loads the gem, which a Ruby outside the bundle cannot find.
scarp_dir=$(bundle exec ruby -e 'require "scarp/executable"; print File.dirname(Scarp.executable)')
rbs_dir=$(bundle exec ruby -e 'print Gem.loaded_specs.fetch("rbs").full_gem_path')
printf 'export PATH=%q:"$PATH"\nexport SCARP_RBS_DIR=%q\nexport RAILS_ENV=test\n' "$scarp_dir" "$rbs_dir" > "$app.env"
