# Rust-Frigate (Arivien Vision) — Local Setup Guide

This guide explains how to set up and run this repository locally on a Linux machine using Docker.
It is based on the files in this repo (`README.md`, `docker-compose.yml`, `scripts/setup.sh`, `config/*`).

## 1) What this project is (from repo docs)

Arivien Vision is a Rust-based "AI Box" engine that works on top of Frigate + MQTT.
It applies rules (absence, restricted zone, tray/classification checks), drives a tower light/buzzer, and sends notifications.

**Local demo mode (no cameras)** runs:
- `mosquitto` (MQTT broker)
- `arivien` (Rust engine + dashboard)
- `simulator` (publishes fake Frigate MQTT messages)

Source references:
- `README.md`
- `docker-compose.yml`
- `LOCAL_SETUP.md`

## 2) Prerequisites

### Required (for Docker demo setup)
- Linux shell (bash)
- Git
- Docker Engine
- Docker Compose plugin (`docker compose ...`)

### Optional
- Rust/Cargo (only needed if you want to build/run the engine outside Docker)
  - Repo docs mention: stable Rust 1.80+ (`engine/Cargo.toml` uses Rust 2021; README says "stable Rust 1.80 or newer")

### Quick prerequisite check

```bash
git --version
docker --version
docker compose version
```

If Docker is installed but not usable by your user, you may need to run Docker commands with `sudo` or add your user to the `docker` group (then re-login).

## 3) Repository location

This guide assumes the repo is here:

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
```

If your path is different, `cd` to your clone location first.

## 4) Recommended local setup (automated)

A local setup script is provided in this folder:

- `guide/setup-local.sh`

### What the script does
- Checks prerequisites (`docker`, `docker compose`)
- Creates `.env` from `.env.example` if missing
- Generates random `MQTT_PASSWORD` / `FRIGATE_MQTT_PASSWORD` and `DASHBOARD_PASSWORD` when empty
- Creates `config/mosquitto/passwd` using the `eclipse-mosquitto:2` container
- Fixes mosquitto passwd file ownership/permissions (`1883:1883`, `0700`) to avoid the startup permission error
- Starts the demo stack (`mosquitto`, `arivien`, `simulator`) by default

### Run it

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
chmod +x guide/setup-local.sh
./guide/setup-local.sh
```

### Useful script options

```bash
./guide/setup-local.sh --help
./guide/setup-local.sh --check          # checks only, no changes
./guide/setup-local.sh --no-start       # prepare .env/passwd only
./guide/setup-local.sh --real           # prepare local config for real-box flow (no demo start)
```

## 5) Manual local setup (Docker demo, no cameras)

Use this if you prefer to run commands yourself.

### 5.1 Create `.env` and MQTT password file

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
chmod +x scripts/setup.sh
./scripts/setup.sh
```

`scripts/setup.sh` (current repo behavior):
- copies `.env.example` to `.env` if missing
- generates a random MQTT password and dashboard password (if empty)
- writes `config/mosquitto/passwd`

**Known local issue (observed in this workspace):** Mosquitto may fail to start if `config/mosquitto/passwd` is owned by root with restrictive permissions. If that happens, run:

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker run --rm -v "$PWD/config/mosquitto:/mosquitto/config" eclipse-mosquitto:2 \
  sh -c "chown 1883:1883 /mosquitto/config/passwd && chmod 0700 /mosquitto/config/passwd"
```

Then restart mosquitto (or the whole demo stack).

### 5.2 Start demo stack

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo up -d --build mosquitto arivien simulator
```

## 6) Access the local dashboard

- Dashboard URL: `http://localhost:8080`
- Username: `admin`
- Password: value of `DASHBOARD_PASSWORD` in `.env`

To print the configured password locally (be careful; this is a secret):

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
grep '^DASHBOARD_PASSWORD=' .env | cut -d= -f2-
```

## 7) Verify the setup

### 7.1 Check container status

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo ps
```

Expected demo services:
- `mosquitto`
- `arivien`
- `simulator`

### 7.2 Check logs

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo logs --tail=100
```

### 7.3 Check API/dashboard

Unauthenticated API request should return `401` when a dashboard password is set:

```bash
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:8080/api/status
```

Authenticated API request should return `200` and JSON:

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
PASS=$(grep '^DASHBOARD_PASSWORD=' .env | cut -d= -f2-)
curl -s -u "admin:$PASS" http://localhost:8080/api/status
```

Dashboard root page (authenticated) should return `200`:

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
PASS=$(grep '^DASHBOARD_PASSWORD=' .env | cut -d= -f2-)
curl -s -u "admin:$PASS" -o /dev/null -w "HTTP %{http_code} %{content_type}\n" http://localhost:8080/
```

## 8) Useful local commands

### Stop demo stack (keeps volumes/data)

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo down
```

### Restart demo stack after config changes

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo up -d --build
```

### Validate Arivien config without touching the live DB

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose run --rm --no-deps arivien arivien-engine --config /config/arivien.yml --check
```

### Run engine tests locally (requires Rust/Cargo)

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate/engine"
cargo test
```

## 9) Real camera / real box setup (summary)

For a real deployment (not demo simulator), follow `README.md` and `docs/installer-guide.md`.

High-level steps:
1. Run setup (`./scripts/setup.sh` or `./guide/setup-local.sh --real`)
2. Edit `.env` (camera credentials, notification settings, dashboard password)
3. Edit `config/frigate/config.yml` (camera IPs, detector settings for your hardware)
4. Start the stack for your hardware:
   - Pi 5 + AI HAT+: `docker compose -f docker-compose.yml -f compose.hailo.yml up -d`
   - Jetson Orin Nano: `docker compose -f docker-compose.yml -f compose.jetson.yml up -d`
   - Laptop/CPU PoC: `docker compose up -d`
5. Configure zones/models in Frigate UI (`https://<box-ip>:8971`)
6. Edit `config/arivien.yml` rules and restart `arivien`
7. Open dashboard (`http://<box-ip>:8080`) and test tower/alerts

## 10) Troubleshooting

### Mosquitto crashes with passwd file permission error
Symptom (logs): `Unable to open pwfile "/mosquitto/config/passwd"`

Fix:

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker run --rm -v "$PWD/config/mosquitto:/mosquitto/config" eclipse-mosquitto:2 \
  sh -c "chown 1883:1883 /mosquitto/config/passwd && chmod 0700 /mosquitto/config/passwd"
docker compose --profile demo restart mosquitto
```

### `docker compose` not found
- Install Docker Compose plugin, or use a Docker distribution that includes it.
- Verify with: `docker compose version`

### Dashboard login fails
- Confirm username is `admin`
- Read current password from `.env` (`DASHBOARD_PASSWORD`)
- If you changed `.env`, recreate/restart arivien:

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo up -d --force-recreate arivien
```

### Port 8080 already in use
- Stop the conflicting process/container, or change the host port mapping in `docker-compose.yml` (`"8080:8080"`)

### Simulator keeps running but you want a clean demo reset
- Use the cleanup script (`guide/cleanup.sh`) with volume removal for a full local reset (see `guide/CLEANUP.md`)

## 11) Notes / safety

- `.env` contains secrets (MQTT/dashboard/passwords/tokens). Do not commit it.
- Demo mode uses `TOWER_DRIVER=mock` (no physical relay/GPIO required).
- MQTT is not published to the host by default in `docker-compose.yml` (only internal container networking).
- The repo may already contain local changes/files (for example `LOCAL_SETUP.md`, images, local env files). Review before deleting anything.
