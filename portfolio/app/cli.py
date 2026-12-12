"""Dry-run & diagnostics CLI for Harrbor Portfolio Companion."""

from __future__ import annotations

import argparse
import json
import sys

from .db import PortfolioDB
from .engine import evaluate_drawdowns
from .market_data import MarketDataService
from .news import refresh_all_news
from .telegram_bot import send_telegram_text
from .watchdog import evaluate_system_health


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="portfolio-cli", description="Harrbor Portfolio Companion CLI")
    sub = parser.add_subparsers(dest="cmd", required=True)
    chk = sub.add_parser("check", help="Run live or cached canary price & health checks")
    chk.add_argument("--live", action="store_true", help="Fetch live quotes & news from public endpoints")
    chk.add_argument("--send-test-telegram", action="store_true", help="Send a test Telegram message if configured")

    args = parser.parse_args(argv)
    db = PortfolioDB()
    settings = db.get_settings()

    if args.cmd == "check":
        if args.live:
            mkt = MarketDataService(db)
            mkt.refresh_all(settings)
            refresh_all_news(db, settings, mkt.recent_announcements)
        quotes = db.get_all_latest_quotes()
        histories = {s: db.get_history(s, 180) for s in quotes}
        dips, _, _ = evaluate_drawdowns(settings, quotes, histories, db.get_alert_states(), [])
        health = evaluate_system_health(db, settings)
        news_cnt = len(db.get_news_items(limit=60))

        summary = {
            "overall_health": health["overall"],
            "sample_quotes": {
                k: quotes[k]["price"]
                for k in ("KSE100", "MEBL", "LUCK", "BTC-USD", "GOLD-TOLA-PKR", "USD-PKR")
                if k in quotes
            },
            "drawdowns_count": len(dips),
            "news_count": news_cnt,
        }
        print(json.dumps(summary, indent=2))
        if args.send_test_telegram:
            ok = send_telegram_text(db, "Harrbor Portfolio CLI check passed.", urgent=True)
            print(f"telegram_test={ok}")
        required = ("KSE100", "MEBL", "LUCK", "BTC-USD", "GOLD-TOLA-PKR")
        missing = [r for r in required if r not in quotes]
        if missing:
            print(f"Missing required live quotes: {missing}", file=sys.stderr)
            return 1
        return 0
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
