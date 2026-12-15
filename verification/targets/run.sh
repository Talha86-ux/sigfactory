#!/usr/bin/env bash
# Prepares one target application of this folder and runs the static
# portable check on it: verification/targets/run.sh <target> <new output folder>.
#
# The target is a submodule here, at its pinned commit. The script never
# changes the submodule: it makes three folders under the work folder
# (SIGFACTORY_TARGET_WORK, /tmp/sigfactory-targets by default), keeps
# them for the next run, and makes them again when the pinned commit moves:
#   static   the files at the pinned commit, which the pipeline reads;
#   booted   a copy with the target's bundle installed, which the
#            conformances that need the target's own gems boot
#            (SIGFACTORY_TARGET_GEMFILE);
#   shop     the shop fixture's Gemfile and lock, with the globalid that
#            the target locks, which the conformances that boot the shop
#            load (SIGFACTORY_CONFORMANCE_GEMFILE).
# The archive cache of the target's lock is there too.
#
# SIGFACTORY_POSTGRES_URL, when set, names a Postgres database for the
# conformances that need one (CodeTriage's datetime columns). The script
# only passes it on: it holds no password.
#
# The run's output goes to the output folder, and its log to
# <output folder>.log, whose last line gives the exit code and the commits.
set -euo pipefail
target=${1:?target: codetriage or lobsters}
output=${2:?new output folder}
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
case $target in
  codetriage | lobsters) ;;
  # Their locks have no checksums: see the skill's "Set up a target
  # application" for the anchored lock they need first.
  writebook | campfire) echo "run.sh does not prepare $target yet" >&2; exit 2 ;;
  *) echo "no target named $target under $here" >&2; exit 2 ;;
esac
[[ -e $output ]] && { echo "$output exists; name a new folder" >&2; exit 2; }
mkdir -p "$(dirname "$output")"
output=$(cd "$(dirname "$output")" && pwd)/$(basename "$output")
log=$output.log

source=$here/$target
if [[ ! -e $source/Gemfile.lock ]]; then
  git -C "$root" submodule update --init "verification/targets/$target"
fi
commit=$(git -C "$source" rev-parse HEAD)
work=${SIGFACTORY_TARGET_WORK:-/tmp/sigfactory-targets}/$target
mkdir -p "$work"
work=$(cd "$work" && pwd)
static=$work/static-$commit
booted=$work/booted-$commit
shop=$work/shop-$commit
cache=$work/cache
ruby_version=$(ruby -e 'print RUBY_VERSION')
bundler_version=$(bundle --version | awk '{print $NF}')

# The lock as the running Ruby and Bundler install it: the targets pin a
# Ruby and a Bundler that a run may not have, and their gems install on
# the ones here. Nothing else of the lock changes.
local_lock() {
  sed -i -e "/^RUBY VERSION\$/{n;s/.*/  ruby $ruby_version/}" -e "/^BUNDLED WITH\$/{n;s/.*/  $bundler_version/}" "$1"
}

if [[ ! -d $static ]]; then
  rm -rf "$static.partial"
  mkdir "$static.partial"
  git -C "$source" archive HEAD | tar -x -C "$static.partial"
  mv "$static.partial" "$static"
fi

ruby "$root/verification/dependencies/cache_shop.rb" "$cache" "$static/Gemfile.lock"

if [[ ! -f $booted/.prepared ]]; then
  rm -rf "$booted"
  cp -a "$static" "$booted"
  echo "$ruby_version" > "$booted/.ruby-version"
  local_lock "$booted/Gemfile.lock"
  case $target in
    codetriage) cp "$booted/config/database.ci.yml" "$booted/config/database.yml" ;;
    lobsters) cp "$booted/config/database.yml.sample" "$booted/config/database.yml" ;;
  esac
  (
    cd "$booted"
    unset BUNDLE_GEMFILE
    bundle config set --local path "$work/bundle"
    # Not frozen: where the lock names another Bundler, Bundler adds the
    # checksum of the one here. The check after it holds every other line.
    cp Gemfile.lock "$work/lock-$commit"
    bundle install --quiet
    if ! diff <(grep -v '^  bundler (' "$work/lock-$commit") <(grep -v '^  bundler (' Gemfile.lock) > /dev/null; then
      echo "bundle install changed the lock of $target" >&2
      exit 1
    fi
    # Lobsters' routes name a model constant, so its copy boots with a
    # schema; CodeTriage's runs on Postgres, which the copy never reaches.
    if [[ $target == lobsters ]]; then
      RAILS_ENV=test bin/rails db:schema:load > /dev/null
    fi
  )
  touch "$booted/.prepared"
fi

if [[ ! -f $shop/.prepared ]]; then
  rm -rf "$shop"
  mkdir -p "$shop"
  cp "$root/test/fixture/shop/Gemfile" "$root/test/fixture/shop/Gemfile.lock" "$shop/"
  # The conformances that load globalid from the shop's bundle find the
  # version the target locks, or Bundler stops with "Could not find
  # 'globalid'".
  wanted=$(sed -n 's/^    globalid (\(.*\))$/\1/p' "$static/Gemfile.lock")
  have=$(sed -n 's/^    globalid (\(.*\))$/\1/p' "$shop/Gemfile.lock")
  (
    cd "$shop"
    unset BUNDLE_GEMFILE
    bundle config set --local path "$work/bundle-shop"
    if [[ -n $wanted && $wanted != "$have" ]]; then
      printf '\ngem "globalid", "%s"\n' "$wanted" >> Gemfile
      bundle lock --update globalid > /dev/null
    fi
    bundle install --quiet
  )
  touch "$shop/.prepared"
fi

status=0
(
  cd "$root"
  export SIGFACTORY_TARGET_GEMFILE=$booted/Gemfile
  export SIGFACTORY_CONFORMANCE_GEMFILE=$shop/Gemfile
  export LANG=C.UTF-8
  # A conformance on the locked archives runs a child Ruby that takes some
  # gems as installed already, at the lock's version, with what they
  # depend on (contracts/conformance.rb). The target's bundle holds them.
  # The child keeps its records in a SQLite database in memory, and a
  # target on another database does not lock sqlite3, so the shop's bundle
  # comes after it. The child activates each locked gem at its version, so
  # the order only decides the gems that the target does not lock.
  bundle_dir() { (cd "$1" && unset BUNDLE_GEMFILE && bundle exec ruby -e 'print Gem.dir'); }
  GEM_PATH=$(bundle_dir "$booted"):$(bundle_dir "$shop"):$(gem env gempath)
  export GEM_PATH
  bash verification/application/portable_check.sh "$static" "$cache" "$output"
) > "$log" 2>&1 || status=$?
echo "exit $status: sigfactory $(git -C "$root" rev-parse --short HEAD), $target ${commit:0:8}" | tee -a "$log"
exit "$status"
