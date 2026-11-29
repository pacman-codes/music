# LAIN on a small VPS

Target: two vCPUs, approximately 2 GiB physical RAM, swap available, one
owner. This is a conservative deployment configuration, not a capacity
benchmark. Keep existing music and web containers unchanged during staging.

## 1. Inspect the existing installation

From the repository directory, on the VPS:

```sh
git status --short
git rev-parse --short HEAD
docker compose version
docker compose ps
docker compose exec -T music python -c 'import os; from pathlib import Path; print(Path(os.environ.get("MUSIC_DB_PATH","data/music.db")).resolve())'
ss -ltnp | grep -E ':(80|443|8085|8086)([[:space:]]|$)' || true
systemctl is-active nginx caddy apache2 || true
```

The existing DB must be /app/data/music.db for the default clone command.
If different, identify the actual mounted file before copying. Do not
dump .env or docker inspect output containing secrets. A dirty checkout,
unknown database path or a conflicting port 8086 requires investigation.

## 2. Stage the lightweight API

Only deploy an approved main revision after verifying CI and repository
status. The following assumes the default database location and a fresh
standalone volume with no music.db. Never delete an existing standalone
volume merely to rerun this procedure.

```sh
git pull --ff-only origin main
docker compose config -q
COMPOSE_PARALLEL_LIMIT=1 docker compose --profile migration build standalone-migrate
docker compose --profile migration run --rm --no-deps standalone-migrate
COMPOSE_PARALLEL_LIMIT=1 docker compose --profile standalone build standalone
docker compose --profile standalone up -d --no-deps standalone
curl --fail http://127.0.0.1:8086/healthz
docker compose exec -T standalone python -m music_bot.native_doctor --integrity
```

Clone uses SQLite's online backup API and refuses to overwrite an existing
DB. Existing services need not be stopped for a staging snapshot if the
read-only source is accessible. If copying fails (e.g. SQLite WAL/shm
permissions), investigate and use a consistent backup or a brief planned
writer pause; never copy live SQLite bytes with plain cp. There is no
bidirectional sync; changes to the old collection after this snapshot are
not transferred automatically. Retain the old volume as rollback and backup.

The new API listens only on 127.0.0.1:8086, one Uvicorn process, concurrency
limit 24, 384 MiB memory ceiling and 1.5 CPU ceiling. No TensorFlow or FFmpeg
required for the lightweight build. Limits are not measured typical usage.
Docker health checks inspect the SQLite schema and audio directory read-only.
The native doctor reports library counts, available audio and integrity
without exposing credentials. Do not require playable audio until transfer.

## 3. Migrate existing authorized files

Only for files the owner has permission to store. The one-off container
uses the legacy bot token to retrieve existing file IDs, not to poll/send
messages. The normal native API never gets this token. Keep batches small.

```sh
COMPOSE_PARALLEL_LIMIT=1 docker compose --profile migration build standalone-audio-migrate
docker compose --profile migration run --rm --no-deps standalone-audio-migrate \
  python -m music_bot.native_cli migrate-telegram-audio --confirm-authorized --limit 10
docker compose exec -T standalone python -m music_bot.native_doctor --integrity --require-audio
```

Repeat using --after and the next_after cursor as needed. Files above the
hosted Telegram Bot API limit or unavailable file IDs require authorized
local import. Unmigrated metadata does not count as playable audio.
Migration container is limited to 320 MiB, 0.5 CPU, one sequential download.
No token or pairing code should be pasted into support logs.

## 4. HTTPS and client smoke test

Inspect the actual reverse proxy first. Preserve existing legacy routes
and certificate renewal. Route /v1/ and optionally a dedicated native
health route on the existing HTTPS hostname to 127.0.0.1:8086, preserving
the entire /v1/ path and Range/Authorization headers. Alternatively use a
separate HTTPS hostname and configure that hostname in the Flutter client.
Never publish port 8086 directly. Verify trusted TLS, authenticated
byte-range playback, and no credentials in access logs. For Nginx, a
location /v1/ with proxy_pass http://127.0.0.1:8086; (no trailing URI slash)
preserves the path. Set client_max_body_size 128k, proxy_buffering off,
proxy_cache off, and access_log off in that location; preserve upstream
Authorization and Range. Validate the existing config and reload only
after review. Do not replace the full server block blindly.

```sh
# On the VPS; keep the printed one-time secret private.
docker compose exec standalone python -m music_bot.native_cli pair
```

Install the tested Android build or sign the iOS build, pair and play an
actual migrated track; check pause/resume, seeking and background playback.
Only then consider stopping legacy music/web. Never remove the old data
volume. Rollback during staging: stop standalone (and any optional native
workers), restore only changed proxy routes, retain both volumes.

## 5. Resource policy

- API 384 MiB / 1.5 CPU ceiling.
- Optional prefetch 320 MiB / 0.5 CPU ceiling, one active transfer.
- Migration clone 256 MiB / 0.5 CPU; audio migration 320 MiB / 0.5 CPU.
- Media (FFmpeg) and neural profiles remain off on this host for initial
  release; use original streaming quality in the app.
- Source prefetch requires explicitly approved audio hosts and sources; no
  automatic arbitrary audio search/download. Leave it off until configured.
- Do not use --profile '*' or enable all optional workers together.
- docker stats --no-stream, free -h and df -h after real playback are the
  acceptance measurements. Observe swap and OOM restarts; limits do not
  guarantee a process can operate under all workloads. Do not run image
  builds during heavy processing or playback.

For now, do not enable MusiCNN or continuous FFmpeg. Remote processing
will be a later independent project, not a requirement for this rollout.
