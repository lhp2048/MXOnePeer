#!/bin/sh
# MXOnePeer calls: sh service.sh install|start|stop|restart|status|uninstall
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
RUN="$ROOT/run"
PID="$RUN/service.pid"
mkdir -p "$RUN"

running() {
  if [ -f "$PID" ]; then
    pid=$(cat "$PID" 2>/dev/null || true)
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      return 0
    fi
  fi
  return 1
}

start_svc() {
  if running; then
    echo "already running"
    return 0
  fi
  sh -c 'while true; do sleep 3600; done' >/dev/null 2>&1 &
  echo $! > "$PID"
  echo "started"
}

stop_svc() {
  if running; then
    kill "$(cat "$PID")" 2>/dev/null || true
    wait "$(cat "$PID")" 2>/dev/null || true
  fi
  rm -f "$PID"
  echo "stopped"
}

json_field() {
  sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$ROOT/product.json" | head -n 1
}

json_number() {
  sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\\([0-9][0-9]*\\).*/\\1/p" "$ROOT/product.json" | head -n 1
}

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

write_record() {
  id=$(json_field id)
  case "$id" in
    ""|*[!A-Za-z0-9_-]*)
      echo "product.json id 不正确" >&2
      exit 1
      ;;
  esac
  record_dir="$HOME/.mxonepeer/services"
  dest="$record_dir/$id.json"
  mkdir -p "$record_dir"
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  installed_at=$now
  if [ -f "$dest" ]; then
    prev=$(sed -n 's/.*"installedAt"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$dest" | head -n 1)
    if [ -n "$prev" ]; then
      installed_at=$prev
    fi
  fi
  port=$(json_number port)
  if [ -z "$port" ]; then
    port=0
  fi
  tmp="$dest.tmp"
  cat > "$tmp" <<EOF
{
  "productId": "$(json_escape "$id")",
  "title": "$(json_escape "$(json_field title)")",
  "subtitle": "$(json_escape "$(json_field subtitle)")",
  "version": "$(json_escape "$(json_field version)")",
  "installDir": "$(json_escape "$ROOT")",
  "port": $port,
  "healthPath": "$(json_escape "$(json_field healthPath)")",
  "serviceScript": "service.sh",
  "installedAt": "$installed_at",
  "updatedAt": "$now"
}
EOF
  mv "$tmp" "$dest"
}

remove_record() {
  id=$(json_field id)
  case "$id" in
    ""|*[!A-Za-z0-9_-]*)
      return 0
      ;;
  esac
  rm -f "$HOME/.mxonepeer/services/$id.json"
}

case "${1:-}" in
  install)
    echo installed > "$RUN/installed"
    write_record
    echo "installed"
    ;;
  start)
    start_svc
    ;;
  stop)
    stop_svc
    ;;
  restart)
    stop_svc
    start_svc
    ;;
  status)
    if running; then
      echo "running"
    else
      echo "stopped"
    fi
    ;;
  uninstall)
    stop_svc
    rm -f "$RUN/installed"
    remove_record
    echo "uninstalled"
    ;;
  *)
    echo "usage: sh service.sh install|start|stop|restart|status|uninstall" >&2
    exit 1
    ;;
esac
