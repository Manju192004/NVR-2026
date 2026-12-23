#!/usr/bin/env bash
# Local cleanup helper for Rust-Frigate (Arivien Vision).
# Default: stop demo containers (keeps volumes and local secret files).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

REMOVE_VOLUMES="no"
REMOVE_IMAGES="no"
REMOVE_ENV="no"
REMOVE_PASSWD="no"
PRUNE_DANGLING="no"
INCLUDE_NON_DEMO="no"
YES="no"
DRY_RUN="no"
STOP_STACK="yes"

usage() {
  cat <<'USAGE'
Usage: ./guide/cleanup.sh [options]

Safe default (no data loss):
  Stops the demo Docker stack and keeps volumes, .env, and mosquitto passwd.

Options:
  --volumes             Remove Docker volumes too (deletes Arivien DB / mosquitto data / frigate-media volume)
  --images              Remove locally built arivien/engine image tag (from .env ARIVIEN_VERSION or 0.3.0)
  --remove-env          Delete .env (contains secrets)
  --remove-passwd       Delete config/mosquitto/passwd
  --remove-local-generated  Delete both .env and config/mosquitto/passwd
  --prune-dangling      Run 'docker image prune -f' (only dangling images)
  --include-non-demo    Also run 'docker compose down --remove-orphans' (for non-demo services like frigate)
  --no-stop             Do not stop containers (useful with file-removal-only actions)
  --all                 Equivalent to: --volumes --images --include-non-demo
  --dry-run             Print what would be done without making changes
  --yes                 Skip confirmation prompt for destructive actions
  -h, --help            Show this help

Examples:
  ./guide/cleanup.sh
  ./guide/cleanup.sh --volumes
  ./guide/cleanup.sh --all --remove-local-generated
  ./guide/cleanup.sh --dry-run --all --remove-local-generated
USAGE
}

log() { printf '%s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
err() { printf 'ERROR: %s\n' "$*" >&2; }

have_cmd() { command -v "$1" >/dev/null 2>&1; }

confirm() {
  local prompt="$1"
  if [[ "$YES" == "yes" ]]; then
    return 0
  fi
  if [[ ! -t 0 ]]; then
    err "Confirmation required but no TTY available. Re-run with --yes."
    return 1
  fi
  printf '%s [y/N]: ' "$prompt"
  read -r ans
  [[ "$ans" == "y" || "$ans" == "Y" || "$ans" == "yes" || "$ans" == "YES" ]]
}

run_cmd() {
  if [[ "$DRY_RUN" == "yes" ]]; then
    printf '[dry-run]'
    printf ' %q' "$@"
    printf '\n'
    return 0
  fi
  "$@"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --volumes) REMOVE_VOLUMES="yes"; shift ;;
    --images) REMOVE_IMAGES="yes"; shift ;;
    --remove-env) REMOVE_ENV="yes"; shift ;;
    --remove-passwd) REMOVE_PASSWD="yes"; shift ;;
    --remove-local-generated) REMOVE_ENV="yes"; REMOVE_PASSWD="yes"; shift ;;
    --prune-dangling) PRUNE_DANGLING="yes"; shift ;;
    --include-non-demo) INCLUDE_NON_DEMO="yes"; shift ;;
    --no-stop) STOP_STACK="no"; shift ;;
    --all) REMOVE_VOLUMES="yes"; REMOVE_IMAGES="yes"; INCLUDE_NON_DEMO="yes"; shift ;;
    --dry-run) DRY_RUN="yes"; shift ;;
    --yes) YES="yes"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) err "Unknown argument: $1"; usage; exit 2 ;;
  esac
done

log "Rust-Frigate local cleanup"
log "Repo root: $REPO_ROOT"

if [[ ! -f "docker-compose.yml" ]]; then
  warn "docker-compose.yml not found in current directory; Docker compose cleanup may fail."
fi

DOCKER_OK="no"
COMPOSE_OK="no"
if have_cmd docker; then
  DOCKER_OK="yes"
  if docker compose version >/dev/null 2>&1; then
    COMPOSE_OK="yes"
  fi
else
  warn "docker not found. Docker cleanup steps will be skipped."
fi

# Determine image tag (best effort)
ARIVIEN_VERSION="0.3.0"
if [[ -f ".env" ]]; then
  env_ver=$(grep -E '^ARIVIEN_VERSION=' .env | tail -n1 | cut -d= -f2- || true)
  if [[ -n "$env_ver" ]]; then
    ARIVIEN_VERSION="$env_ver"
  fi
fi
IMAGE_TAG="arivien/engine:${ARIVIEN_VERSION}"

# ---- summary / confirmation ----
log ""
log "Planned actions:"
if [[ "$STOP_STACK" == "yes" ]]; then
  if [[ "$COMPOSE_OK" == "yes" ]]; then
    if [[ "$REMOVE_VOLUMES" == "yes" ]]; then
      log "  - docker compose --profile demo down -v --remove-orphans (STOP + REMOVE VOLUMES)"
    else
      log "  - docker compose --profile demo down --remove-orphans (stop demo containers; keep volumes)"
    fi
    if [[ "$INCLUDE_NON_DEMO" == "yes" ]]; then
      if [[ "$REMOVE_VOLUMES" == "yes" ]]; then
        log "  - docker compose down -v --remove-orphans (also non-demo services)"
      else
        log "  - docker compose down --remove-orphans (also non-demo services)"
      fi
    fi
  else
    log "  - Docker compose not available; container stop steps will be skipped"
  fi
else
  log "  - Skip container stop (--no-stop)"
fi

if [[ "$REMOVE_IMAGES" == "yes" ]]; then
  log "  - Remove Docker image: $IMAGE_TAG (if present)"
fi
if [[ "$PRUNE_DANGLING" == "yes" ]]; then
  log "  - docker image prune -f"
fi
if [[ "$REMOVE_ENV" == "yes" ]]; then
  log "  - Delete file: .env"
fi
if [[ "$REMOVE_PASSWD" == "yes" ]]; then
  log "  - Delete file: config/mosquitto/passwd"
fi
if [[ "$REMOVE_VOLUMES" == "yes" || "$REMOVE_ENV" == "yes" || "$REMOVE_PASSWD" == "yes" || "$REMOVE_IMAGES" == "yes" ]]; then
  log ""
  log "WARNING: This may permanently delete local runtime data/secrets."
fi

needs_confirm="no"
if [[ "$REMOVE_VOLUMES" == "yes" || "$REMOVE_ENV" == "yes" || "$REMOVE_PASSWD" == "yes" || "$REMOVE_IMAGES" == "yes" || "$PRUNE_DANGLING" == "yes" ]]; then
  needs_confirm="yes"
fi

if [[ "$needs_confirm" == "yes" ]]; then
  if ! confirm "Proceed with cleanup?"; then
    log "Cleanup cancelled."
    exit 0
  fi
fi

# ---- stop containers ----
if [[ "$STOP_STACK" == "yes" && "$COMPOSE_OK" == "yes" ]]; then
  log ""
  log "Stopping demo stack..."
  if [[ "$REMOVE_VOLUMES" == "yes" ]]; then
    run_cmd docker compose --profile demo down -v --remove-orphans
  else
    run_cmd docker compose --profile demo down --remove-orphans
  fi

  if [[ "$INCLUDE_NON_DEMO" == "yes" ]]; then
    log "Stopping non-demo compose services (if any)..."
    if [[ "$REMOVE_VOLUMES" == "yes" ]]; then
      run_cmd docker compose down -v --remove-orphans
    else
      run_cmd docker compose down --remove-orphans
    fi
  fi
elif [[ "$STOP_STACK" == "yes" && "$DOCKER_OK" == "yes" && "$COMPOSE_OK" != "yes" ]]; then
  warn "docker is installed but 'docker compose' is unavailable; skipping compose shutdown."
fi

# ---- remove image ----
if [[ "$REMOVE_IMAGES" == "yes" ]]; then
  log ""
  if [[ "$DOCKER_OK" == "yes" ]]; then
    log "Removing image $IMAGE_TAG (if present)..."
    if [[ "$DRY_RUN" == "yes" ]]; then
      printf '[dry-run] docker image rm %q || true\n' "$IMAGE_TAG"
    else
      docker image rm "$IMAGE_TAG" || true
    fi
  else
    warn "Docker not available; cannot remove image $IMAGE_TAG"
  fi
fi

# ---- prune dangling images ----
if [[ "$PRUNE_DANGLING" == "yes" ]]; then
  log ""
  if [[ "$DOCKER_OK" == "yes" ]]; then
    log "Pruning dangling Docker images..."
    run_cmd docker image prune -f
  else
    warn "Docker not available; cannot prune images"
  fi
fi

# ---- remove local files ----
if [[ "$REMOVE_ENV" == "yes" ]]; then
  log ""
  if [[ -f ".env" ]]; then
    log "Removing .env"
    if [[ "$DRY_RUN" == "yes" ]]; then
      printf '[dry-run] rm -f %q\n' "$REPO_ROOT/.env"
    else
      rm -f "$REPO_ROOT/.env"
    fi
  else
    log ".env not present (nothing to remove)"
  fi
fi

if [[ "$REMOVE_PASSWD" == "yes" ]]; then
  log ""
  if [[ -f "config/mosquitto/passwd" ]]; then
    log "Removing config/mosquitto/passwd"
    if [[ "$DRY_RUN" == "yes" ]]; then
      printf '[dry-run] rm -f %q\n' "$REPO_ROOT/config/mosquitto/passwd"
    else
      rm -f "$REPO_ROOT/config/mosquitto/passwd"
    fi
  else
    log "config/mosquitto/passwd not present (nothing to remove)"
  fi
fi

# ---- post-cleanup status ----
log ""
log "Cleanup complete."
log "Status check commands:"
log "  docker compose --profile demo ps"
log "  docker ps -a --filter \"name=rust-frigate\""
log "  docker volume ls | grep rust-frigate || true"
log "  ls -la .env config/mosquitto/passwd 2>/dev/null || true"
