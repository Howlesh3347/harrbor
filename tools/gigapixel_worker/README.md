# Windows Gigapixel Queue Worker

Connects your Windows Topaz Gigapixel installation to the live queue at `https://api.harrbor.com`.

## Setup
```powershell
$env:HARRBOR_API_URL = "https://api.harrbor.com"
$env:HARRBOR_API_TOKEN = "<paste token from server .env>"
py -3 tools\gigapixel_worker\worker.py
```

- Automatically checks `Harrbor\apps\topaz\` first, then `D:\Programs\...`.
- Stays completely idle (never opens Topaz) when zero jobs are pending.
- Uses a temporary staging folder deleted immediately after each job completes.
