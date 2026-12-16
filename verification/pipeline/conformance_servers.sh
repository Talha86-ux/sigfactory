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
#
# Every wait on a server has a bound, so a server that hangs costs a line
# and the bound, never the job's timeout: a boot waits at most
# SIGFACTORY_SERVER_SECONDS (300) after the server started, and so does the
# end of a server after `stop`; one served conformance waits at most
# SIGFACTORY_CONFORMANCE_SECONDS (600). A boot took tens of seconds and the
# slowest conformance under a minute, so each bound is ten times that.
servers=$(mktemp -d)
serving=
start_server() {
  local bundle=$1 kind=$2 dir=$servers/$1-$2
  [[ ! -d $dir ]] || return 0
  mkdir "$dir"
  mkfifo "$dir/requests"
  # The bound on the boot runs from here, not from each step that waits,
  # so once it passed every later step of the kind runs alone at once.
  printf '%(%s)T\n' -1 > "$dir/started"
  # Keep the server as our child. A container's init may never reap
  # an orphan, and a dead server would still answer kill -0.
  (
    if [[ $bundle == target ]]; then target_bundle; else conformance_bundle; fi
    exec env "${evidence[@]}" bundle exec ruby -r "$root/verification/dependencies/run_evidence.rb" \
      "$root/verification/dependencies/conformance_server.rb" "$dir" "$kind"
  ) > "$dir/boot.out" 2> "$dir/boot.err" < /dev/null &
  echo $! > "$dir/pid"
}
# Whether the server still runs. kill -0 also answers for a server that
# ended and that the shell which started it has not reaped yet, and a step
# runs in a subshell that cannot reap it, so a zombie counts as ended.
server_alive() {
  local stat
  kill -0 "$1" 2> /dev/null || return 1
  [[ -r /proc/$1/stat ]] || return 0
  stat=$(< "/proc/$1/stat") || return 1
  stat=${stat##*) }
  [[ ${stat:0:1} != Z ]]
}
# Waits until the server's folder holds ready or the server ended, at most
# SIGFACTORY_SERVER_SECONDS after the server started. Fails when the bound
# passed first.
server_booted() {
  local dir=$1 pid=$2 now limit
  limit=$(($(cat "$dir/started") + ${SIGFACTORY_SERVER_SECONDS:-300}))
  until [[ -f $dir/ready ]] || ! server_alive "$pid"; do
    printf -v now '%(%s)T' -1
    ((now < limit)) || return 1
    sleep 0.05
  done
}
# Ends a server that passed a bound, with the children it forked, which
# would otherwise outlive the run.
kill_server() {
  pkill -KILL -P "$1" 2> /dev/null || true
  kill -KILL "$1" 2> /dev/null || true
}
# Ends each server once its children have ended, and prints what a server
# said of its own.
stop_servers() {
  local dir pid requests status=0 limit
  for dir in "$servers"/*/; do
    [[ -f $dir/pid ]] || continue
    pid=$(cat "$dir/pid")
    # A FIFO keeps no line once its last open end closes, so a stop sent
    # before the server opened its requests is lost, and the server then
    # waits on them forever. The server opens them before it writes
    # ready, so the stop goes only to a server that is ready.
    if ! server_booted "$dir" "$pid"; then
      echo "the conformance server of $(basename "$dir") did not boot in ${SIGFACTORY_SERVER_SECONDS:-300} seconds, so it was killed" >&2
      kill_server "$pid"
      wait "$pid" 2> /dev/null || true
      status=1
      continue
    fi
    if server_alive "$pid"; then
      exec {requests}<> "$dir/requests"
      echo stop >&"$requests"
      exec {requests}>&-
      limit=$((SECONDS + ${SIGFACTORY_SERVER_SECONDS:-300}))
      while server_alive "$pid" && ((SECONDS < limit)); do
        sleep 0.05
      done
      if server_alive "$pid"; then
        echo "the conformance server of $(basename "$dir") did not end in ${SIGFACTORY_SERVER_SECONDS:-300} seconds after stop, so it was killed with its children" >&2
        kill_server "$pid"
        wait "$pid" 2> /dev/null || true
        status=1
        continue
      fi
    fi
    # A failed boot already sent the steps through alone.
    wait "$pid" || [[ ! -f $dir/ready ]] || status=1
    [[ ! -s $dir/server.err ]] || cat "$dir/server.err" >&2
    # A server that refused its boot says why on the boot's error output,
    # and each conformance of its kind ran alone: say it once here, so a
    # run shows which hook or open database kept the kind from one boot.
    [[ -f $dir/ready ]] || grep '^conformance_server: ' "$dir/boot.err" >&2 || true
  done
  rm -rf "$servers"
  return "$status"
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
  if ! server_booted "$dir" "$pid"; then
    echo "the conformance server of $serving did not boot in ${SIGFACTORY_SERVER_SECONDS:-300} seconds, so $1 runs alone" >&2
    alone "$@"
    return
  fi
  # A server whose child passed its bound may make every child hang the
  # same way, and each would cost the bound in turn: the later steps of
  # the kind run alone.
  if [[ ! -f $dir/ready || -f $dir/hung ]]; then
    alone "$@"
    return
  fi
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
  local part limit=$((SECONDS + ${SIGFACTORY_CONFORMANCE_SECONDS:-600}))
  while true; do
    if read -r -t 1 -u "$reply" part; then
      status+=$part
      break
    fi
    status+=$part
    if ! server_alive "$pid"; then
      status=1
      echo "the conformance server of $serving ended before $1 did" >&2
      break
    fi
    if ((SECONDS >= limit)); then
      status=1
      : > "$dir/hung"
      echo "$1 did not end in ${SIGFACTORY_CONFORMANCE_SECONDS:-600} seconds in the conformance server of $serving, so the later steps of its kind run alone" >&2
      break
    fi
  done
  exec {reply}<&-
  [[ ! -f $request/stdout ]] || cat "$request/stdout"
  [[ ! -f $request/stderr ]] || cat "$request/stderr" >&2
  rm -rf "$request"
  return "$status"
}
