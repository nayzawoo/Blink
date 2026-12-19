#!/usr/bin/env bash
set -euo pipefail

# Blink interactive & CLI deployment helper
# Safe for both chatserver (1.9Gi RAM, -j 1) and setserver (7.8Gi RAM).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

DO_PULL=1
MODE=""

run_systemctl() {
  if [ "$(id -u)" -eq 0 ]; then
    systemctl "$@"
  else
    sudo systemctl "$@"
  fi
}

has_unit() {
  systemctl list-unit-files "${1}.service" >/dev/null 2>&1 \
    && systemctl is-enabled "$1" >/dev/null 2>&1
}

has_pm2_app() {
  command -v pm2 >/dev/null 2>&1 && pm2 describe "$1" >/dev/null 2>&1
}

print_help() {
  cat <<'EOF'
Usage: ./deploy.sh [OPTIONS]

Run with no options to launch the interactive menu.

Options:
  --production     Auto-detect server services (chat-agent / set-agent / blink-web),
                   pull latest code, build safely, restart, and check /healthz.
  --chat           Build chat-agent (-j 1 low-RAM safe), restart, check :8790/healthz.
  --set            Build set-agent, restart, check :8788/healthz.
  --web            Build web PWA (web/dist) and reload PM2 blink-web.
  --status         Show systemd, PM2, and /healthz status (no build/restart).
  --no-pull        Skip `git pull` before building.
  -h, --help       Show this help message.

Examples:
  ./deploy.sh                       # Interactive menu
  ./deploy.sh --production          # Full deploy for current server
  ./deploy.sh --chat --no-pull      # Rebuild & restart chat-agent without pulling
  ./deploy.sh --web                 # Rebuild PWA & reload PM2
  ./deploy.sh --status              # Check live service health
EOF
}

do_git_pull() {
  if [ "$DO_PULL" -eq 1 ]; then
    echo "==> Pulling latest code..."
    git pull --ff-only
  else
    echo "==> Skipping git pull (--no-pull)."
  fi
}

check_health() {
  local label="$1"
  local url="$2"
  local code
  code="$(curl -sS -o /dev/null -w '%{http_code}' -m 5 "$url" || echo "ERR")"
  echo "    ${label} (${url}) -> HTTP ${code}"
}

deploy_chat() {
  echo "==> Building chat-agent (-j 1, low-RAM safe)..."
  (cd blink-monitor && cargo build --release -p chat-agent -j 1)
  echo "==> Restarting chat-agent..."
  run_systemctl restart chat-agent
  run_systemctl is-active chat-agent
  sleep 1
  check_health "chat-agent" "http://127.0.0.1:8790/healthz"
}

deploy_set() {
  echo "==> Building set-agent..."
  (cd blink-monitor && cargo build --release -p set-agent)
  echo "==> Restarting set-agent..."
  run_systemctl restart set-agent
  run_systemctl is-active set-agent
  sleep 1
  check_health "set-agent" "http://127.0.0.1:8788/healthz"
}

deploy_web() {
  echo "==> Building web PWA..."
  npm run build --prefix web
  if has_pm2_app "blink-web"; then
    echo "==> Reloading blink-web (PM2)..."
    pm2 reload blink-web --update-env
  else
    echo "==> Starting blink-web (PM2)..."
    pm2 startOrReload ecosystem.config.cjs --update-env
  fi
  sleep 1
  check_health "blink-web" "http://127.0.0.1:8787/"
}

deploy_production() {
  local did_something=0
  if has_unit "chat-agent"; then
    deploy_chat
    did_something=1
  fi
  if has_unit "set-agent"; then
    deploy_set
    did_something=1
  fi
  if has_pm2_app "blink-web"; then
    deploy_web
    did_something=1
  fi
  if [ "$did_something" -eq 0 ]; then
    echo "No enabled Blink production services detected on this machine."
    echo "Try --chat, --set, --web, or --status."
    exit 1
  fi
}

show_status() {
  echo "==> Service Status"
  if has_unit "chat-agent"; then
    echo -n "chat-agent.service: "; systemctl is-active chat-agent || true
    check_health "chat-agent" "http://127.0.0.1:8790/healthz"
  fi
  if has_unit "set-agent"; then
    echo -n "set-agent.service:  "; systemctl is-active set-agent || true
    check_health "set-agent" "http://127.0.0.1:8788/healthz"
  fi
  if has_unit "stick-ir-api"; then
    echo -n "stick-ir-api:       "; systemctl is-active stick-ir-api || true
    check_health "stick-ir-api" "http://127.0.0.1:3020/healthz"
  fi
  if has_pm2_app "blink-web"; then
    echo "blink-web (PM2):    present"
    check_health "blink-web" "http://127.0.0.1:8787/"
  fi
}

interactive_menu() {
  echo "=========================================="
  echo "  Blink Deploy Helper ($(hostname))"
  echo "=========================================="
  echo "  1) Production auto-deploy (detect → build → restart)"
  echo "  2) chatserver: chat-agent only (-j 1 low-RAM safe)"
  echo "  3) setserver:  set-agent only"
  echo "  4) Web PWA:    build + PM2 reload blink-web"
  echo "  5) Status & /healthz check"
  echo "  0) Exit"
  echo "------------------------------------------"
  read -r -p "Select an option [0-5]: " choice

  case "$choice" in
    1) MODE="production" ;;
    2) MODE="chat" ;;
    3) MODE="set" ;;
    4) MODE="web" ;;
    5) MODE="status" ;;
    0) echo "Cancelled."; exit 0 ;;
    *) echo "Invalid option: $choice"; exit 1 ;;
  esac

  if [ "$MODE" != "status" ]; then
    read -r -p "Run 'git pull --ff-only' first? [Y/n]: " pull_ans
    case "${pull_ans:-Y}" in
      [nN]*) DO_PULL=0 ;;
      *) DO_PULL=1 ;;
    esac
  fi
}

# Parse CLI flags
while [ "$#" -gt 0 ]; do
  case "$1" in
    --production) MODE="production" ;;
    --chat) MODE="chat" ;;
    --set) MODE="set" ;;
    --web) MODE="web" ;;
    --status) MODE="status" ;;
    --no-pull) DO_PULL=0 ;;
    -h|--help) print_help; exit 0 ;;
    *)
      echo "Unknown option: $1"
      echo
      print_help
      exit 1
      ;;
  esac
  shift
done

if [ -z "$MODE" ]; then
  interactive_menu
fi

case "$MODE" in
  status)
    show_status
    ;;
  production)
    do_git_pull
    deploy_production
    echo "==> Done."
    ;;
  chat)
    do_git_pull
    deploy_chat
    echo "==> Done."
    ;;
  set)
    do_git_pull
    deploy_set
    echo "==> Done."
    ;;
  web)
    do_git_pull
    deploy_web
    echo "==> Done."
    ;;
esac
