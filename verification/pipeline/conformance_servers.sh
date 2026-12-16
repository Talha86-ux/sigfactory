# A conformance that boots the shop as every other of its kind does (the
# word boots-memory or boots-plain of contracts/list.rb) runs in a child of
# a process that booted the shop once for that kind
# (dependencies/conformance_server.rb): the boot was most of its time. The
# server is started as such a conformance is, in the same folder, bundle,
# and environment, with the same evidence, and each child takes the
# conformance's name, its own output, and its own evidence, from a parent
# that only booted. A step names its kind in `serving`; with none, or when
# the server did not boot, the conformance runs alone as before, so a boot
# that fails says why in the conformance's own output.
servers=$(mktemp -d)
serving=
start_server() {
  local bundle=$1 kind=$2 dir=$servers/$1-$2
  [[ ! -d $dir ]] || return 0
  mkdir "$dir"
  mkfifo "$dir/requests"
  # Keep the server as our child. A container's init may never reap
  # an orphan, and a dead server would still answer kill -0.
  (
    if [[ $bundle == target ]]; then target_bundle; else conformance_bundle; fi
    exec env "${evidence[@]}" bundle exec ruby -r "$root/verification/dependencies/run_evidence.rb" \
      "$root/verification/dependencies/conformance_server.rb" "$dir" "$kind"
  ) > "$dir/boot.out" 2> "$dir/boot.err" < /dev/null &
  echo $! > "$dir/pid"
}
# Ends each server once its children have ended, and prints what a server
# said of its own.
stop_servers() {
  local dir pid requests
  for dir in "$servers"/*/; do
    [[ -f $dir/pid ]] || continue
    pid=$(cat "$dir/pid")
    if kill -0 "$pid" 2> /dev/null; then
      exec {requests}<> "$dir/requests"
      echo stop >&"$requests"
      exec {requests}>&-
    fi
    # A failed boot already sent the steps through alone.
    wait "$pid" || [[ ! -f $dir/ready ]]
    [[ ! -s $dir/server.err ]] || cat "$dir/server.err" >&2
    # A server that refused its boot says why on the boot's error output,
    # and each conformance of its kind ran alone: say it once here, so a
    # run shows which hook or open database kept the kind from one boot.
    [[ -f $dir/ready ]] || grep '^conformance_server: ' "$dir/boot.err" >&2 || true
  done
  rm -rf "$servers"
}
alone() {
  env "${evidence[@]}" bundle exec ruby -r "$root/verification/dependencies/run_evidence.rb" "$@"
}
# Runs the conformance in a child of the server of its kind, or alone.
run_conformance() {
  local dir=$servers/$serving pid request reply status=
  if [[ -z $serving || ! -f $dir/pid ]]; then
    alone "$@"
    return
  fi
  pid=$(cat "$dir/pid")
  until [[ -f $dir/ready ]]; do
    if ! kill -0 "$pid" 2> /dev/null; then
      alone "$@"
      return
    fi
    sleep 0.05
  done
  request=$(mktemp -d)
  mkfifo "$request/reply"
  printf '%s\0' "${SIGFACTORY_OBSERVED:-}" "$(pwd -P)" "${BUNDLE_GEMFILE:-$(pwd -P)/Gemfile}" "$@" > "$request/request"
  # Opened for reading and writing, so neither open waits for the other
  # side, and a server that died is seen below.
  exec {reply}<> "$request/reply"
  local requests
  exec {requests}<> "$dir/requests"
  echo "$request" >&"$requests"
  exec {requests}>&-
  # A timed read keeps any digits it saw before the timeout. The next
  # read may see only the newline, or the last zero of a failing code.
  local part
  while true; do
    if read -r -t 1 -u "$reply" part; then
      status+=$part
      break
    fi
    status+=$part
    if ! kill -0 "$pid" 2> /dev/null; then
      status=1
      echo "the conformance server of $serving ended before $1 did" >&2
      break
    fi
  done
  exec {reply}<&-
  [[ ! -f $request/stdout ]] || cat "$request/stdout"
  [[ ! -f $request/stderr ]] || cat "$request/stderr" >&2
  rm -rf "$request"
  return "$status"
}
