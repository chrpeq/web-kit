# shellcheck shell=bash
# Shared helpers for the gates and tests that need a headless browser and a
# local static server. Source this file; it defines functions only.
#
# Browser selection, first match wins:
#   1. the path given by the caller (a --browser flag), else $WEB_KIT_BROWSER
#   2. chrome-headless-shell, chromium, chromium-browser, google-chrome,
#      google-chrome-stable on PATH
#   3. a Playwright download under ${PLAYWRIGHT_BROWSERS_PATH:-~/.cache/ms-playwright}

# find_browser [PATH] — print the browser executable, or return 1.
find_browser() {
  local want=${1:-${WEB_KIT_BROWSER:-}}
  if [[ -n "$want" ]]; then
    [[ -x "$want" ]] && { printf '%s\n' "$want"; return 0; }
    return 1
  fi
  local name path
  for name in chrome-headless-shell chromium chromium-browser google-chrome google-chrome-stable; do
    path=$(command -v "$name" 2>/dev/null) && { printf '%s\n' "$path"; return 0; }
  done
  local cache=${PLAYWRIGHT_BROWSERS_PATH:-$HOME/.cache/ms-playwright}
  for path in "$cache"/chromium_headless_shell-*/chrome-headless-shell-linux64/chrome-headless-shell \
              "$cache"/chromium-*/chrome-linux*/chrome; do
    [[ -x "$path" ]] && { printf '%s\n' "$path"; return 0; }
  done
  return 1
}

# browser_flags PROFILE_DIR — print the flags every headless run uses, one per
# line. A private profile directory keeps the run away from any desktop
# browser profile; --no-sandbox is added only when running as root, where
# Chromium refuses to start without it.
browser_flags() {
  printf '%s\n' --headless --disable-gpu --no-first-run --no-default-browser-check \
    --disable-extensions --hide-scrollbars "--user-data-dir=$1"
  [[ $(id -u) -eq 0 ]] && printf '%s\n' --no-sandbox
  return 0
}

# start_server DIR PIDFILE [SERVER_SCRIPT] — serve DIR on 127.0.0.1 at an
# ephemeral port, wait until it answers, and print the port. Over file:// a
# page cannot read cssRules from a linked stylesheet, so token probes need HTTP.
# SERVER_SCRIPT, when given, is run as `python3 SERVER_SCRIPT PORT DIR` in place
# of the standard library's static server.
start_server() {
  local dir=$1 pidfile=$2 script=${3:-} port
  # The port is chosen here and bound by the server process a moment later. That
  # gap is a race in principle; it is accepted for a loopback server that lives
  # for one check on a single-user machine, and a lost race fails the readiness
  # loop below rather than passing silently.
  port=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()')
  if [[ -n "$script" ]]; then
    python3 "$script" "$port" "$dir" >/dev/null 2>&1 &
  else
    python3 -m http.server "$port" --bind 127.0.0.1 --directory "$dir" >/dev/null 2>&1 &
  fi
  echo $! > "$pidfile"
  for _ in $(seq 1 50); do
    if python3 -c "import socket,sys;s=socket.socket();s.settimeout(0.2);sys.exit(s.connect_ex(('127.0.0.1',$port)))" 2>/dev/null; then
      printf '%s\n' "$port"
      return 0
    fi
    sleep 0.1
  done
  return 1
}

# stop_server PIDFILE
stop_server() {
  [[ -f "$1" ]] && kill "$(cat "$1")" 2>/dev/null
  return 0
}
