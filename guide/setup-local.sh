#!/usr/bin/env bash
# Local setup helper for Rust-Frigate (Arivien Vision) demo/real-prep.
# Creates .env + mosquitto passwd and (by default) starts the demo Docker stack.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

MODE="demo"          # demo | real
START_STACK="yes"
CHECK_ONLY="no"
NO_BUILD="no"

usage() {
  cat <<'USAGE'
Usage: ./guide/setup-local.sh [options]

Options:
  --check         Check prerequisites and show detected setup status (no changes)
  --no-start      Prepare .env and mosquitto passwd only; do not start Docker services
  --real          Prepare local config for a real-box setup (no demo simulator start)
  --no-build      When starting demo stack, do not pass --build
  -h, --help      Show this help

Default behavior:
  - prepares .env and config/mosquitto/passwd
  - starts demo stack: mosquitto + arivien + simulator

Examples:
  ./guide/setup-local.sh
  ./guide/setup-local.sh --check
  ./guide/setup-local.sh --no-start
  ./guide/setup-local.sh --real
USAGE
}

log() { printf '%s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
err() { printf 'ERROR: %s\n' "$*" >&2; }

need_cmd() {
  command -v "$1" >/dev/null 2>&1
}

rand_pw() {
  # URL/base64-safe-ish token without chars that break sed replacement in this context
  head -c "${1:-18}" /dev/urandom | base64 | tr -d '/+=' | tr -d '\n' | cut -c1-"${2:-24}"
}

set_env_key() {
  local key="$1" value="$2" file="$3"
  local tmp
  tmp="$(mktemp)"
  awk -v k="$key" -v v="$value" '
    BEGIN { found=0 }
    $0 ~ ("^" k "=") { print k "=" v; found=1; next }
    { print }
    END { if (!found) print k "=" v }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

get_env_key() {
  local key="$1" file="$2"
  grep -E "^${key}=" "$file" | tail -n 1 | cut -d= -f2- || true
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --check) CHECK_ONLY="yes"; shift ;;
    --no-start) START_STACK="no"; shift ;;
    --real) MODE="real"; START_STACK="no"; shift ;;
    --no-build) NO_BUILD="yes"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) err "Unknown argument: $1"; usage; exit 2 ;;
  esac
done

log "Rust-Frigate local setup"
log "Repo root: $REPO_ROOT"
log "Mode: $MODE"

# ---- prerequisite checks ----
missing=0
for cmd in docker; do
  if need_cmd "$cmd"; then
    log "OK: $cmd found ($(command -v "$cmd"))"
  else
    err "$cmd is required but was not found in PATH"
    missing=1
  fi
done

if need_cmd docker && docker compose version >/dev/null 2>&1; then
  log "OK: docker compose available ($(docker compose version | head -n 1))"
elif need_cmd docker-compose; then
  warn "docker compose plugin not found, but docker-compose exists. This repo's docs use 'docker compose'."
  missing=1
else
  err "docker compose plugin is required (command: docker compose)"
  missing=1
fi

if need_cmd git; then
  log "OK: git found ($(git --version))"
else
  warn "git not found (not required to run the demo, but recommended)"
fi

if [[ ! -f "docker-compose.yml" ]]; then
  err "docker-compose.yml not found in $REPO_ROOT"
  exit 1
fi
if [[ ! -f ".env.example" ]]; then
  err ".env.example not found in $REPO_ROOT"
  exit 1
fi
if [[ ! -f "scripts/setup.sh" ]]; then
  warn "scripts/setup.sh not found (continuing with guide script logic)"
fi

if [[ "$missing" -ne 0 ]]; then
  err "Prerequisite check failed. Install missing dependencies and re-run."
  exit 1
fi

# ---- status summary ----
if [[ -f ".env" ]]; then
  log "Status: .env exists"
else
  log "Status: .env missing (will be created from .env.example)"
fi
if [[ -f "config/mosquitto/passwd" ]]; then
  log "Status: config/mosquitto/passwd exists"
else
  log "Status: config/mosquitto/passwd missing (will be created)"
fi

if [[ "$CHECK_ONLY" == "yes" ]]; then
  log "Check-only mode: no files changed, no services started."
  exit 0
fi

# ---- prepare .env ----
created_env="no"
if [[ ! -f ".env" ]]; then
  cp .env.example .env
  created_env="yes"
  log "Created .env from .env.example"
fi

# Ensure required keys exist (keep existing values where present)
for key in MQTT_USER MQTT_PASSWORD FRIGATE_MQTT_PASSWORD DASHBOARD_PASSWORD TOWER_DRIVER ARIVIEN_VERSION; do
  if ! grep -qE "^${key}=" .env; then
    # pull default from example when possible
    default_val="$(get_env_key "$key" .env.example)"
    printf '%s=%s\n' "$key" "$default_val" >> .env
    log "Added missing key to .env: $key"
  fi
done

mqtt_pw="$(get_env_key MQTT_PASSWORD .env)"
frigate_mqtt_pw="$(get_env_key FRIGATE_MQTT_PASSWORD .env)"
dash_pw="$(get_env_key DASHBOARD_PASSWORD .env)"

new_mqtt_pw="no"
new_dash_pw="no"

if [[ -z "$mqtt_pw" || "$mqtt_pw" == "change-me" ]]; then
  mqtt_pw="$(rand_pw 18 24)"
  set_env_key "MQTT_PASSWORD" "$mqtt_pw" .env
  new_mqtt_pw="yes"
  log "Generated random MQTT_PASSWORD in .env"
fi

# Keep Frigate MQTT password aligned unless user already set a different non-default value.
if [[ -z "$frigate_mqtt_pw" || "$frigate_mqtt_pw" == "change-me" || "$new_mqtt_pw" == "yes" && "$frigate_mqtt_pw" == "change-me" ]]; then
  set_env_key "FRIGATE_MQTT_PASSWORD" "$mqtt_pw" .env
  log "Set FRIGATE_MQTT_PASSWORD to match MQTT_PASSWORD"
fi

if [[ -z "$dash_pw" ]]; then
  dash_pw="$(rand_pw 12 20)"
  set_env_key "DASHBOARD_PASSWORD" "$dash_pw" .env
  new_dash_pw="yes"
  log "Generated random DASHBOARD_PASSWORD in .env"
fi

# Ensure MQTT_USER default exists
mqtt_user="$(get_env_key MQTT_USER .env)"
if [[ -z "$mqtt_user" ]]; then
  mqtt_user="arivien"
  set_env_key "MQTT_USER" "$mqtt_user" .env
fi

# ---- create/update mosquitto passwd file ----
mkdir -p config/mosquitto
# shellcheck disable=SC1091
set -a; . ./.env; set +a

if [[ -z "${MQTT_USER:-}" || -z "${MQTT_PASSWORD:-}" ]]; then
  err "MQTT_USER/MQTT_PASSWORD missing in .env after setup."
  exit 1
fi

log "Writing Mosquitto password file (config/mosquitto/passwd)..."
docker run --rm \
  -v "$REPO_ROOT/config/mosquitto:/mosquitto/config" \
  eclipse-mosquitto:2 \
  sh -c "touch /mosquitto/config/passwd && chmod 0700 /mosquitto/config/passwd && mosquitto_passwd -b /mosquitto/config/passwd \"\$MQTT_USER\" \"\$MQTT_PASSWORD\" && chown 1883:1883 /mosquitto/config/passwd && chmod 0700 /mosquitto/config/passwd" \
  >/dev/null

# Fallback: ensure perms if container didn't chown as expected (best effort)
if [[ -f "config/mosquitto/passwd" ]]; then
  chmod 0700 config/mosquitto/passwd 2>/dev/null || true
fi
log "Mosquitto passwd file ready."

# ---- start stack ----
if [[ "$START_STACK" == "yes" ]]; then
  if [[ "$MODE" == "demo" ]]; then
    log "Starting demo stack (mosquitto, arivien, simulator)..."
    if [[ "$NO_BUILD" == "yes" ]]; then
      docker compose --profile demo up -d mosquitto arivien simulator
    else
      docker compose --profile demo up -d --build mosquitto arivien simulator
    fi
  else
    log "Real mode selected: not starting demo simulator."
    log "Start manually for your hardware, for example:"
    log "  docker compose up -d"
  fi
else
  log "Skipping service startup (--no-start/--real)."
fi

# ---- summary ----
log ""
log "Setup complete."
log "Dashboard URL: http://localhost:8080"
log "Dashboard user: admin"
if [[ "$new_dash_pw" == "yes" ]]; then
  log "Dashboard password (save it): ${DASHBOARD_PASSWORD:-$dash_pw}"
else
  log "Dashboard password: (already set in .env; not printed)"
fi
log ""
log "Verification commands:"
log "  docker compose --profile demo ps"
log "  docker compose --profile demo logs --tail=100"
log "  curl -s -o /dev/null -w \"HTTP %{http_code}\\n\" http://localhost:8080/api/status"
log ""
log "Cleanup: see guide/CLEANUP.md and ./guide/cleanup.sh"
