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
# The wall time of each step, the preparing here and each step of the
# portable check, is in stages.tsv in the output folder.
set -euo pipefail
target=${1:?target: codetriage, lobsters, writebook or campfire}
output=${2:?new output folder}
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
case $target in
  codetriage | lobsters | writebook | campfire) ;;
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
# The preparing steps' times wait beside the output folder, which the
# portable check makes, and go in front of its own steps at the end.
stage_name= stage_start=
stage() {
  local now
  now=$(date +%s%N)
  if [[ -n $stage_name ]]; then
    printf '%s\t%d.%03d\n' "$stage_name" $(((now - stage_start) / 1000000000)) $(((now - stage_start) / 1000000 % 1000)) >> "$output.stages.tsv"
  fi
  stage_name=${1:-} stage_start=$now
}
stage "prepare static copy"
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
  # Some targets have no checksums. The pipeline reads a copy that
  # anchor_lock.rb writes with the digests RubyGems publishes and the
  # commits of the git gems; the submodule keeps its own lock.
  if ! grep -qx CHECKSUMS "$static.partial/Gemfile.lock"; then
    rm -rf "$work/anchored-$commit"
    ruby "$root/verification/dependencies/anchor_lock.rb" "$source/Gemfile.lock" "$work/anchored-$commit" "$cache"
    cp "$work/anchored-$commit/Gemfile.lock" "$static.partial/Gemfile.lock"
  fi
  mv "$static.partial" "$static"
fi

stage "prepare archives"
ruby "$root/verification/dependencies/cache_shop.rb" "$cache" "$static/Gemfile.lock"
stage "prepare booted copy"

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
    cp Gemfile.lock "$work/lock-$commit"
    if [[ -d $work/anchored-$commit ]]; then
      # Resolving again can drop the source variants of native gems.
      ruby "$here/boot_lock.rb" Gemfile.lock
      BUNDLE_FROZEN=true bundle install --quiet
      kept=$(comm -23 <(sort "$work/lock-$commit") <(sort Gemfile.lock))
      added=$(comm -13 <(sort "$work/lock-$commit") <(sort Gemfile.lock) | grep -v ' sha256=[0-9a-f]*$' || true)
      if [[ -n $kept || -n $added ]]; then
        echo "bundle install changed the lock of $target" >&2
        exit 1
      fi
    else
      bundle install --quiet
      if ! diff <(grep -v '^  bundler (' "$work/lock-$commit") <(grep -v '^  bundler (' Gemfile.lock) > /dev/null; then
        echo "bundle install changed the lock of $target" >&2
        exit 1
      fi
    fi
    # Lobsters' routes name a model constant, so its copy boots with a
    # schema; CodeTriage's runs on Postgres, which the copy never reaches.
    if [[ $target == lobsters || $target == writebook || $target == campfire ]]; then
      RAILS_ENV=test bin/rails db:schema:load > /dev/null
    fi
  )
  touch "$booted/.prepared"
fi

# A comparison needs a fresh gem copy for each setting. Only the default
# job also needs the portable signatures and conformance evidence.
if [[ ${3:-} == --prepare-only ]]; then
  exit 0
fi
stage "prepare shop bundle"

# A conformance that boots the shop's gems reads the bodies of the Rails
# that the target locks. Where the target locks another Rails than the
# shop, as Writebook does from git, the shop's bundle would run other
# bodies, and the run stops on them. Such a target lends its own Gemfile
# and bundle instead. It is a copy in its own folder, because the
# conformances on the target's own app tell the two Gemfiles apart by
# their paths.
rails_of() { sed -n 's/^    railties (\(.*\))$/\1/p' "$1"; }
if [[ ! -f $shop/.prepared && $(rails_of "$static/Gemfile.lock") != "$(rails_of "$root/test/fixture/shop/Gemfile.lock")" ]]; then
  rm -rf "$shop"
  mkdir -p "$shop"
  cp "$booted/Gemfile.lock" "$booted/.ruby-version" "$shop/"
  cp "$booted/Gemfile" "$shop/target.rb"
  cp "$here/shop.gemfile" "$shop/Gemfile"
  (
    cd "$shop"
    unset BUNDLE_GEMFILE
    bundle config set --local path "$work/bundle"
    BUNDLE_FROZEN=true bundle install --quiet
  )
  touch "$shop/.prepared"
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

stage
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
if [[ -d $output ]]; then
  cat "$output.stages.tsv" "$output/stages.tsv" 2> /dev/null > "$output.stages.all" || true
  mv "$output.stages.all" "$output/stages.tsv"
  rm -f "$output.stages.tsv"
fi
echo "exit $status: sigfactory $(git -C "$root" rev-parse --short HEAD), $target ${commit:0:8}" | tee -a "$log"
exit "$status"
