#!/bin/bash
# gem_run.sh <checkout> <run folder> <booted app copy>: runs sigfactory
# facts, rbs, and checked from the given checkout in the app copy (test
# environment, CI=true), copies the app with the noted texts and the
# compiled templates laid over it, runs scarp with calls there, and keeps
# the signatures, the decisions, and the facts in the run folder.
# Ruby 3.4.10 (APP_RUBY names the bin folder of another) runs sigfactory
# in the app's bundle; Ruby 4.0.6 runs scarp
# in the checkout's bundle. The app copy must hold no signature file of
# its own: the measure is what sigfactory derives without one.
set -u
co=$1; run=$2; app=$3
export LANG=C.UTF-8 RAILS_ENV=test CI=true
/usr/bin/rm -rf "$run"; mkdir -p "$run"
cd "$app"
/usr/bin/rm -rf .sigfactory/results.json sig/sigfactory
export PATH=${APP_RUBY:-/opt/rbenv/versions/3.4.10/bin}:$PATH
for c in facts rbs; do
  bundle exec ruby -I"$co/lib" "$co/exe/sigfactory" $c > "$run/$c.log" 2>&1 || echo "$c failed"
done
bundle exec ruby -I"$co/lib" "$co/exe/sigfactory" checked "$run/compiled" > "$run/checked.log" 2>&1 || echo "checked failed"
mkdir -p "$run/noted"
tar -C "$app" --exclude=./log --exclude=./tmp --exclude=./.git -cf - . | tar -C "$run/noted" -xf -
cp -r "$run/compiled/app/." "$run/noted/app/"
cp -r "$run/compiled/noted/." "$run/noted/"
cp "$run/compiled/Steepfile" "$run/noted/Steepfile"
export PATH=/opt/rbenv/versions/4.0.6/bin:$PATH BUNDLE_GEMFILE="$co/Gemfile"
(cd "$run/noted" && bundle exec scarp check --format=json --calls --severity-level=hint --output="$run/calls.json" > "$run/scarp.log" 2>&1)
cp -r "$app/sig/sigfactory" "$run/sig"
cp "$app/.sigfactory/results.json" "$app/.sigfactory/facts.json" "$run/"
echo done
