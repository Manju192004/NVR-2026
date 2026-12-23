# Rust-Frigate (Arivien Vision) — Local Cleanup Guide

This document describes how to clean up a local Rust-Frigate / Arivien Vision setup safely.
It covers the **demo Docker setup** (Mosquitto + Arivien + simulator) and optional removal of local generated files.

> Cleanup can delete local data (SQLite alert DB, Mosquitto data, Frigate media volume, `.env`, passwd file).
> Review the options before running destructive commands.

## 1) What gets created during local setup

Based on this repo's setup flow (`scripts/setup.sh`, `docker-compose.yml`, `LOCAL_SETUP.md`):

### Local files/directories (in repo)
- `.env` (generated from `.env.example`; contains secrets)
- `config/mosquitto/passwd` (generated Mosquitto password file)
- `local/` (may exist locally; not created by Docker demo itself)
- `media/` (repo folder; mounted read-only into Frigate in compose)

### Docker resources (demo profile)
- Containers/services: `mosquitto`, `arivien`, `simulator` (and possibly `frigate` if started manually)
- Docker volumes (named in `docker-compose.yml`):
  - `mosquitto-data`
  - `frigate-media`
  - `arivien-data`
- Docker image built locally by compose:
  - `arivien/engine:${ARIVIEN_VERSION:-0.3.0}` (from `engine/Dockerfile`)

## 2) Recommended cleanup (automated)

A cleanup script is provided in this folder:

- `guide/cleanup.sh`

### Safe default (stops demo containers, keeps data)

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
chmod +x guide/cleanup.sh
./guide/cleanup.sh
```

This runs a demo-profile shutdown (`docker compose --profile demo down`) and keeps:
- Docker volumes (alert DB / broker data / media volume)
- `.env`
- `config/mosquitto/passwd`

### Common cleanup options

Preview actions only (no changes):

```bash
./guide/cleanup.sh --dry-run --all
```

Stop demo and remove Docker volumes (deletes local demo data in volumes):

```bash
./guide/cleanup.sh --volumes
```

Full local Docker cleanup (containers + volumes + locally built arivien image):

```bash
./guide/cleanup.sh --all
```

Also remove local generated secrets/config files (`.env`, mosquitto passwd):

```bash
./guide/cleanup.sh --all --remove-env --remove-passwd
```

Non-interactive (for scripts/automation):

```bash
./guide/cleanup.sh --all --remove-env --remove-passwd --yes
```

## 3) Manual cleanup commands

Run from the repo root:

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
```

### 3.1 Stop demo stack (keep volumes/data)

```bash
docker compose --profile demo down --remove-orphans
```

### 3.2 Stop demo stack and remove volumes (deletes demo data)

```bash
docker compose --profile demo down -v --remove-orphans
```

This removes the named volumes used by the compose project (including Arivien SQLite DB data in `arivien-data`).

### 3.3 Remove the locally built Arivien engine image (optional)

If you want to reclaim space used by the local image:

```bash
# default tag from .env.example / compose
docker image rm arivien/engine:0.3.0 || true
```

If you changed `ARIVIEN_VERSION` in `.env`, remove that tag instead:

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
VER=$(grep '^ARIVIEN_VERSION=' .env 2>/dev/null | cut -d= -f2-)
docker image rm "arivien/engine:${VER:-0.3.0}" || true
```

### 3.4 Remove generated local files (optional)

Remove `.env` (contains secrets):

```bash
rm -f .env
```

Remove Mosquitto passwd file:

```bash
rm -f config/mosquitto/passwd
```

### 3.5 Optional Docker prune (broader cleanup)

Only do this if you understand the impact (it may affect other Docker projects on the same machine).

```bash
docker image prune -f
```

Do **not** run `docker system prune -a` unless you intentionally want to remove unused Docker data across the whole machine.

## 4) Verify cleanup

### Check compose services are gone

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo ps
```

### Check containers (by name pattern)

```bash
docker ps -a --filter "name=rust-frigate"
```

### Check volumes (project name may vary by Docker Compose)

```bash
docker volume ls | grep rust-frigate || true
```

### Check local files

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
ls -la .env config/mosquitto/passwd 2>/dev/null || true
```

## 5) "Start fresh" after cleanup

If you removed `.env` / passwd / volumes and want to re-run local demo setup:

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
./guide/setup-local.sh
```

Or manually:

```bash
./scripts/setup.sh
docker compose --profile demo up -d --build mosquitto arivien simulator
```

## 6) Notes

- `scripts/setup.sh` and `guide/setup-local.sh` generate secrets locally; treat `.env` as sensitive.
- `docker-compose.yml` does not publish Mosquitto to the host by default; dashboard is published on `localhost:8080`.
- If you started non-demo services (for example `frigate`) manually, stop them too:

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose down --remove-orphans
```

- This guide does not delete your source code or git history. It only targets local runtime/config artifacts.
