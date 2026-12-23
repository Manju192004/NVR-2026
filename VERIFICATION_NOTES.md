# Verification Notes (Local Demo)

Date: 2026-12-21
Folder: `/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate`

## Commands run

```bash
cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
docker compose --profile demo ps
docker compose --profile demo logs --tail=100

curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:8080/api/status
PASS=$(grep '^DASHBOARD_PASSWORD=' .env | cut -d= -f2-)
curl -s -u "admin:$PASS" -o /tmp/ari_status.json -w "HTTP %{http_code}\n" http://localhost:8080/api/status
curl -s -u "admin:$PASS" -o /dev/null -w "HTTP %{http_code} %{content_type}\n" http://localhost:8080/
```

## Observed result (passing)

`docker compose --profile demo ps`:
- `rust-frigate-arivien-1` (arivien/engine:0.3.0) — Up (healthy) — `0.0.0.0:8080->8080/tcp`
- `rust-frigate-mosquitto-1` (eclipse-mosquitto:2) — Up (healthy) — `1883/tcp` (internal)
- `rust-frigate-simulator-1` (arivien/engine:0.3.0) — Up (healthy)

HTTP checks:
- `GET /api/status` without auth: `HTTP 401` (expected when dashboard password is set)
- `GET /api/status` with admin auth: `HTTP 200` (JSON, rules loaded; `rules=5`)
- `GET /` with admin auth: `HTTP 200 text/html; charset=utf-8`

Runtime evidence (logs):
- Mosquitto accepted authenticated connections from `arivien-engine` and `arivien-simulator`.
- Arivien engine loaded 5 rules and processed simulator events (alerts raised/cleared; mock tower outputs toggled).

## Issues found & fixed

1. Mosquitto crash-loop: `password-file: Error: Unable to open pwfile "/mosquitto/config/passwd"`
   - Fixed by setting passwd ownership to `1883:1883` (mosquitto user) and mode `0700`.
   - `scripts/setup.sh` patched to apply correct ownership after passwd creation.

2. Simulator reported `health: starting` indefinitely.
   - Cause: image healthcheck targeted `arivien-engine`; simulator runs `arivien-simulate`.
   - Fixed by adding simulator-specific healthcheck in `docker-compose.yml`.

3. Mosquitto had no compose healthcheck.
   - Added authenticated `$SYS/broker/version` healthcheck in `docker-compose.yml`.

## Reminder
- Rotate `DASHBOARD_PASSWORD` in `.env` before sharing access or using beyond local testing. Restart arivien after change:
  ```bash
  cd "/home/manju/Downloads/VINTEN PROJECT/Rust-Frigate"
  docker compose --profile demo up -d arivien
  ```

## Password rotation (2026-12-21)
- `DASHBOARD_PASSWORD` in `.env` was rotated to a new strong random value (plaintext not recorded).
- Arivien recreated: `docker compose --profile demo up -d --force-recreate arivien`
- Post-rotation checks: all demo containers healthy; `GET /api/status` unauthenticated returned `HTTP 401 {"detail":"login required"}`.
