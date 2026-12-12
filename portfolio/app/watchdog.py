"""Feed & System Health Watchdog with automatic stale/failure alerting."""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Any, Dict, List, Optional

from .db import PortfolioDB, utc_now_iso
from .settings_model import PortfolioSettings


def evaluate_system_health(
    db: PortfolioDB,
    settings: PortfolioSettings,
    now: Optional[datetime] = None,
) -> Dict[str, Any]:
    ts_now = now or datetime.now(timezone.utc)
    providers = db.get_provider_health()
    quotes = db.get_all_latest_quotes()
    alert_states = db.get_alert_states()

    fail_thresh = settings.schedule.health_failure_threshold
    stale_psx_s = settings.schedule.stale_psx_hours * 3600
    stale_crypto_s = settings.schedule.stale_crypto_hours * 3600

    issues: List[Dict[str, Any]] = []
    health_alerts: List[Dict[str, Any]] = []

    for p in providers:
        pname = p["provider"]
        fails = int(p.get("consecutive_failures") or 0)
        st_key = f"FEED_{pname.upper()}:health"
        prev_st = alert_states.get(st_key, {})
        prev_tier = int(prev_st.get("current_tier") or 0)

        if fails >= fail_thresh:
            msg = f"Provider {pname} failed {fails} consecutive checks ({p.get('last_error', 'unknown error')})."
            issues.append({"provider": pname, "severity": "high", "message": msg})
            if prev_tier == 0:
                health_alerts.append(
                    {
                        "alert_type": "health",
                        "severity": "high",
                        "symbol": f"FEED_{pname.upper()}",
                        "title": f"Market Feed Error: {pname}",
                        "message": msg,
                    }
                )
                db.upsert_alert_state(f"FEED_{pname.upper()}", "health", 1, None, None, utc_now_iso(), None, {"error": p.get("last_error", "")})
        elif prev_tier == 1 and p.get("status") in ("ok", "degraded"):
            db.upsert_alert_state(f"FEED_{pname.upper()}", "health", 0, None, None, prev_st.get("last_fired_at"), utc_now_iso(), {})
            health_alerts.append(
                {
                    "alert_type": "health",
                    "severity": "info",
                    "symbol": f"FEED_{pname.upper()}",
                    "title": f"Market Feed Recovered: {pname}",
                    "message": f"Provider {pname} is healthy again via {p.get('active_source', 'primary')}.",
                }
            )

    stale_symbols: List[str] = []
    for sym, q in quotes.items():
        if sym.endswith("-PKR") and q.get("source") == "derived":
            continue
        upd_str = q.get("updated_at")
        is_stale = bool(q.get("is_stale"))
        if upd_str:
            try:
                upd_dt = datetime.fromisoformat(upd_str)
                age_s = (ts_now - upd_dt).total_seconds()
                limit_s = stale_psx_s if q.get("asset_class") in ("psx", "index") else stale_crypto_s
                if age_s > limit_s:
                    is_stale = True
            except ValueError:
                pass
        if is_stale:
            stale_symbols.append(sym)

    if stale_symbols:
        issues.append(
            {
                "provider": "quote_freshness",
                "severity": "medium",
                "message": f"Stale cached quotes in use for: {', '.join(stale_symbols[:8])}",
            }
        )

    overall = "ok"
    if any(i["severity"] == "high" for i in issues):
        overall = "error"
    elif issues or any(p.get("status") == "degraded" for p in providers):
        overall = "degraded"

    return {
        "overall": overall,
        "checked_at": ts_now.replace(microsecond=0).isoformat(),
        "providers": providers,
        "stale_symbols": stale_symbols,
        "issues": issues,
        "new_alerts": health_alerts,
    }
