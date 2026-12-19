# harrbor-api (v0.2.0)

Lightweight no-KVM FastAPI + SQLite service powering Harrbor Native without Immich Server:

- `GET /health` — Readiness probe (`kvm_required: false`, `immich_required: false`, `db_ok`)
- `GET / PUT /api/v1/settings` — Shared & device-override preference sync
- `GET /api/v1/system/telemetry` — Host CPU, memory, disk, uptime, and Google Drive mount status
- `GET /api/v1/system/logs` — Structured recent log entries
- `GET /api/v1/system/umbrel-releases` — Cached `getumbrel/umbrel` releases + `getumbrel/umbrel-apps` latest commit
- `GET /api/v1/photos`, `POST /api/v1/photos/register`, `DELETE /api/v1/photos/{id}` — SQLite photo index with SHA-256 dedupe & stack pairing (originals live on Google Drive)
- `GET / POST /api/v1/fotosuper/jobs`, `PATCH /api/v1/fotosuper/jobs/{id}`, `POST /api/v1/fotosuper/jobs/clear-completed` — Cross-platform Desktop + Android queue
- `GET / PUT /api/v1/portfolio/config`, `GET / PUT /api/v1/portfolio/state`, `GET /api/v1/portfolio/quotes` — Zero-custody portfolio store and live BTC/USD + USD/PKR quotes

## Run Unit Tests

```bash
python3 tests/test_api.py
```
