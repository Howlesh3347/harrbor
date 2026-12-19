# harrbor-api

Lightweight FastAPI service powering Harrbor Native without requiring KVM:

- `GET /health` — Service readiness probe
- `GET / PUT /api/v1/settings` — Lightweight shared & device-override preference sync (never working data)
- `GET /api/v1/system/telemetry` — Host CPU, memory, disk, and uptime metrics
- `GET /api/v1/system/umbrel-releases` — Cached GitHub release tracker for `getumbrel/umbrel` and `getumbrel/umbrel-apps`

## Local Setup

```bash
cp .env.example .env
docker compose up -d --build
```
