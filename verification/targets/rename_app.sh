#!/usr/bin/env bash
# Give tydy the files of a plain clone and the signatures of the gem.
# Only the disposable copy from gem_app.sh boots. No target files go into
# the report, and no Git state is copied from the build repository.
set -euo pipefail
pin=${1:?pinned target checkout}
app=${2:?initialized app}
run=${3:?new run folder}
mode=${4:?contract and body settings}
case $mode in
  shipped-off | shipped-on | bare-off | bare-on | templates | templates-on | tests) ;;
  *) echo "unknown rename setting: $mode" >&2; exit 2 ;;
esac

# Each setting runs on a fresh app. In particular the bare runs must ask
# Reflect again, because a shipped contract changes what the gem asks for.
# The tests setting follows full_check.rb --tests. Its facts, rounds
# and signatures must stay together for the frozen check below.
if [[ $mode != shipped-off && $mode != tests ]]; then
  (
    cd "$app"
    # templates-on turns both switches on, as a user who wants every type
    # does: with body types off, every variable a template reads stays
    # untyped, so the templates setting alone cannot show what they give.
    if [[ $mode == templates* ]]; then
      printf '\nSigfactory.check_templates = true\n' >> config/sigfactory.rb
    fi
    if [[ $mode == *-on ]]; then
      printf '\nSigfactory.types_from_bodies = true\n' >> config/sigfactory.rb
    fi
    for command in facts rbs; do
      if [[ $mode == bare-* ]]; then
        bundle exec ruby -rsigfactory -e 'exit Sigfactory::CLI.new(contracts: []).run(ARGV)' "$command"
      elif [[ ($mode == shipped-on || $mode == templates-on) && $command == rbs ]]; then
        # Only the body rounds use the pinned binary. Keep diagnostics on their usual checker.
        SIGFACTORY_CHECKER=scarp SCARP_EXECUTABLE=${5:?pinned scarp} bundle exec sigfactory "$command"
      else
        bundle exec sigfactory "$command"
      fi
    done
  )
fi

checked=$run/checked
git clone --quiet --no-local "$pin" "$checked"
git -C "$checked" checkout --quiet --detach "$(git -C "$pin" rev-parse HEAD)"
# Keep the clone's own Git index. A tree of just the checked files loses
# templates and any Ruby code outside the Steepfile.
cp "$app"/{Gemfile,Gemfile.lock,Steepfile} "$checked/"
mkdir -p "$checked/config"
cp "$app/config/sigfactory.rb" "$checked/config/"
# A contract may have gone away since the last committed signatures.
# Copying over them would leave files that the gem removed.
if [[ -e $checked/sig ]]; then mv "$checked/sig" "$run/before"; fi
cp -R "$app/sig" "$checked/sig"
# tydy reads, in place of the plain files, each text the gem's checker
# reads that is not the file on disk: the Ruby files with the notes the gem
# adds (`@type self` and the like), and, in the templates setting, each
# template compiled. Without them a call that only a note resolves stays
# unresolved for tydy, so a rename counts a blocker the gem's own check
# never sees.
(
  cd "$app"
  if [[ $mode == tests ]]; then
    SIGFACTORY_CHECKER=scarp bundle exec sigfactory checked --frozen "$run/compiled"
    cp "$run/compiled/Steepfile" "$checked/Steepfile"
  elif [[ $mode == templates* ]]; then
    bundle exec sigfactory templates "$run/compiled"
  elif [[ $mode == bare-* ]]; then
    bundle exec ruby -rsigfactory -e 'exit Sigfactory::CLI.new(contracts: []).run(ARGV)' checked "$run/compiled"
  else
    bundle exec sigfactory checked "$run/compiled"
  fi
)

