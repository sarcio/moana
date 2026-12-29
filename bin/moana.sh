#!/bin/sh
# Runs moana with the directory above bin/ as the home directory (conf/, logs/, out/, data/).
#   bin/moana.sh start                  run the agent in the foreground
#   bin/moana.sh daemon [command]       run it in the background (command: start, the default, or "was TCT SALES",
#                                       "web APA SALES", "url SALES"); output goes to out/moana*.out and the
#                                       process id to moana*.pid in the home directory
#   bin/moana.sh stop [command]         stop the agent started with daemon (the same command, default start)
#   bin/moana.sh status
#   bin/moana.sh dashboard [--port N]   run the dashboard on its own (Java 8+), no servlet container needed
# An agent command is refused while the daemon of the same command runs: two agents on one home directory
# would check every target twice and send every alarm twice.
# MOANA_HOME, MOANA_JAR, MOANA_WAR and JAVA_OPTS can be set in the environment, and MOANA_START_WAIT (seconds
# daemon waits before it looks whether the agent stayed up, default 2).
HOME_DIR=${MOANA_HOME:-$(cd "$(dirname "$0")/.." && pwd)}
JAVA=${JAVA_HOME:+$JAVA_HOME/bin/}java
if [ "$1" = "dashboard" ]; then
  shift
  WAR=${MOANA_WAR:-$HOME_DIR/moana-dashboard.war}
  [ -f "$WAR" ] || WAR=$HOME_DIR/dist/moana-dashboard.war
  exec "$JAVA" $JAVA_OPTS -jar "$WAR" --home "$HOME_DIR" "$@"
fi
JAR=${MOANA_JAR:-$HOME_DIR/moana.jar}
[ -f "$JAR" ] || JAR=$HOME_DIR/dist/moana.jar

# name of the pid and output files of an agent command: moana for start, moana-was-TCT-SALES for "was TCT SALES"
name() {
  n=moana
  [ "$1" = "start" ] || for a in "$@"; do n=$n-$(printf '%s' "$a" | tr -c 'A-Za-z0-9_\n' '_'); done
  echo "$n"
}
# the process id in the pid file when that process is still there, else nothing
running() {
  [ -f "$1" ] || return 1
  pid=$(cat "$1" 2>/dev/null)
  case "$pid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$pid" 2>/dev/null || return 1
  # the number may belong to another program by now (after a reboot)
  args=$(ps -p "$pid" -o args= 2>/dev/null)
  [ -z "$args" ] || case "$args" in *moana*) ;; *) return 1 ;; esac
  echo "$pid"
}
agent_command() {
  case "$1" in start|was|web|url) return 0 ;; esac
  return 1
}

case "$1" in
  daemon)
    shift
    [ $# -gt 0 ] || set -- start
    agent_command "$1" || { echo "daemon runs an agent command: start, was, web or url" >&2; exit 1; }
    N=$(name "$@")
    PID_FILE=$HOME_DIR/$N.pid
    if pid=$(running "$PID_FILE"); then
      echo "moana $* is already running (pid $pid, $PID_FILE)" >&2
      exit 1
    fi
    mkdir -p "$HOME_DIR/out"
    OUT=$HOME_DIR/out/$N.out
    nohup "$JAVA" $JAVA_OPTS -Dmoana.home="$HOME_DIR" -jar "$JAR" "$@" >> "$OUT" 2>&1 &
    echo $! > "$PID_FILE"
    # a wrong command or an empty targets.conf ends at once: say so instead of leaving a pid file behind
    sleep "${MOANA_START_WAIT:-2}"
    if pid=$(running "$PID_FILE"); then
      echo "moana $* started (pid $pid), output in $OUT"
    else
      rm -f "$PID_FILE"
      echo "moana $* did not stay up; the end of $OUT:" >&2
      tail -5 "$OUT" >&2
      exit 1
    fi
    ;;
  stop)
    shift
    [ $# -gt 0 ] || set -- start
    PID_FILE=$HOME_DIR/$(name "$@").pid
    if pid=$(running "$PID_FILE"); then
      kill "$pid"
      n=0
      while kill -0 "$pid" 2>/dev/null && [ $n -lt 20 ]; do sleep 1; n=$((n + 1)); done
      if kill -0 "$pid" 2>/dev/null; then
        echo "moana $* (pid $pid) is still running after 20 seconds" >&2
        exit 1
      fi
      rm -f "$PID_FILE"
      echo "moana $* stopped (pid $pid)"
    else
      rm -f "$PID_FILE"
      echo "moana $* is not running"
    fi
    ;;
  *)
    if agent_command "$1" && pid=$(running "$HOME_DIR/$(name "$@").pid"); then
      echo "moana $* is already running in the background (pid $pid): bin/moana.sh stop $*" >&2
      exit 1
    fi
    exec "$JAVA" $JAVA_OPTS -Dmoana.home="$HOME_DIR" -jar "$JAR" "$@"
    ;;
esac
