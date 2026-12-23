# Arivien Vision (Rust-Frigate) — Local Setup Record

## Source
- Repo: https://github.com/txrunx/arivien-vision
- Local path: `/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate`
- Setup date: 2026-12-21 (local machine)

## What this is
Arivien Vision is a Rust-based "AI Box" engine that sits on top of Frigate + MQTT.
It applies business rules (absence, restricted zone, tray/classification checks), drives a tower light/buzzer, and sends notifications.
This local setup uses the **demo (no cameras)** profile.

## Prerequisites (verified on this machine)
- Git: `/usr/bin/git`
- Docker: `Docker version 29.10.2`
- Docker Compose: `v5.8.1`
- Rust/Cargo: not installed on host (not required for Docker demo; engine is built inside Docker)

## Exact setup commands used

1. Clone repository into the target folder:
   ```bash
   git clone https://github.com/txrunx/arivien-vision.git "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
   ```

2. Run first-time setup (creates `.env` with random passwords and writes Mosquitto passwd file):
   ```bash
   cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
   chmod +x scripts/setup.sh
   ./scripts/setup.sh
   ```

3. Start demo stack (no cameras): Mosquitto + Arivien engine + simulator
   ```bash
   cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
   docker compose --profile demo up -d --build mosquitto arivien simulator
   ```

## Generated/important local files
- `.env` — generated from `.env.example` by `scripts/setup.sh` (contains secrets; **do not commit**)
- `config/mosquitto/passwd` — generated Mosquitto password file
- `LOCAL_SETUP.md` — this setup record
- `VERIFICATION_NOTES.md` — verification summary/notes

## Local access / ports
- Arivien dashboard (host): `http://localhost:8080` (mapped to container `8080`)
- Dashboard login:
  - User: `admin`
  - Password: stored in `.env` as `DASHBOARD_PASSWORD` (initial password was rotated; plaintext intentionally not recorded in this document)
- Mosquitto MQTT: internal container port `1883` (not published to host in this compose setup)
- Frigate: **not started** in demo profile

## Security reminder
- **`DASHBOARD_PASSWORD` was rotated** (strong random value) in `.env` on 2026-12-21; plaintext not stored in docs/chat.
- Rotate it again before sharing access or using beyond local testing.
  After changing it, recreate/restart the engine:
  ```bash
  cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
  docker compose --profile demo up -d --force-recreate arivien
  ```

## Fixes applied during local setup (to make demo run cleanly)

1. **Mosquitto passwd permission error (fixed)**
   - Symptom: mosquitto crashed loop with `password-file: Error: Unable to open pwfile "/mosquitto/config/passwd"`.
   - Cause: `setup.sh` created `config/mosquitto/passwd` as `root:root` mode `0700`, but mosquitto runs as user `mosquitto` (uid 1883).
   - Fix applied to file:
     ```bash
     cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
     docker run --rm -v "$PWD/config/mosquitto:/mosquitto/config" eclipse-mosquitto:2 \
       sh -c "chown 1883:1883 /mosquitto/config/passwd && chmod 0700 /mosquitto/config/passwd"
     docker compose --profile demo restart mosquitto
     ```
   - Prevention: patched `scripts/setup.sh` to `chown 1883:1883 /mosquitto/config/passwd` after creating it.

2. **Simulator healthcheck mismatch (fixed)**
   - Symptom: simulator container stayed in `health: starting` even though it was running.
   - Cause: image healthcheck runs `arivien-engine --healthcheck`, but simulator container runs `arivien-simulate`.
   - Fix: added a simulator-specific healthcheck override in `docker-compose.yml`:
     `test: ["CMD-SHELL", "tr '\\0' ' ' < /proc/1/cmdline | grep -q arivien-simulate"]`

3. **Mosquitto healthcheck added (for clear status)**
   - Added a compose healthcheck for mosquitto (authenticated `$SYS/broker/version` probe) so `docker compose ps` reports mosquitto health.

## Health checks / verification commands

Status:
```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo ps
```

Logs:
```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo logs --tail=100
```

Dashboard/API (unauthenticated should return 401 when password is set):
```bash
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:8080/api/status
```

Dashboard/API (authenticated, expects HTTP 200 + JSON):
```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
PASS=$(grep '^DASHBOARD_PASSWORD=' .env | cut -d= -f2-)
curl -s -u "admin:$PASS" http://localhost:8080/api/status
```

Root dashboard page (authenticated, expects HTTP 200 HTML):
```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
PASS=$(grep '^DASHBOARD_PASSWORD=' .env | cut -d= -f2-)
curl -s -u "admin:$PASS" -o /dev/null -w "HTTP %{http_code} %{content_type}\n" http://localhost:8080/
```

## Useful commands

Stop demo stack:
```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo down
```

Restart after config change:
```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo up -d --build
```

Validate config (no live DB touch):
```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose run --rm --no-deps arivien arivien-engine --config /config/arivien.yml --check
```

## Notes
- Demo uses `TOWER_DRIVER=mock` (no physical GPIO/relay required).
- The simulator publishes fake Frigate MQTT messages (scripted shift): occluded tray (ignored), wrong bottle, stockroom entry, operator walking away.
- For a real camera setup, follow the README "Real box" section and edit `config/frigate/config.yml` + `.env` + `config/arivien.yml`.
