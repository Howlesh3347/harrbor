"""FastAPI server, scheduler, alert evaluator, and Wealthfolio Custom Market Data Provider."""

from __future__ import annotations

import asyncio
import logging
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional
from zoneinfo import ZoneInfo

from apscheduler.schedulers.background import BackgroundScheduler
from fastapi import FastAPI, HTTPException, Query
from pydantic import BaseModel, Field

from . import VERSION
from .db import PortfolioDB
from .engine import (
    compute_allocation,
    compute_deposit_plan,
    compute_dividend_recycling,
    evaluate_drawdowns,
)
from .market_data import MarketDataService
from .news import build_portfolio_news_brief, maybe_enhance_brief_with_llm, refresh_all_news
from .settings_model import PortfolioSettings, assert_no_secret_material
from .telegram_bot import PortfolioTelegramBot, format_status_message, send_telegram_text
from .watchdog import evaluate_system_health
from .wealthfolio_sync import read_portfolio_snapshot

logger = logging.getLogger("portfolio.main")


class PlanRequest(BaseModel):
    amount_pkr: float = Field(..., ge=0.0)
    mode: str = Field("monthly")
    rebalance_weighted: bool = False


class LogActionRequest(BaseModel):
    action_type: str = Field(..., pattern=r"^(buy|sell|dividend|reserve_set|sleeve_set)$")
    sleeve_id: str = Field(..., min_length=1, max_length=40)
    amount_pkr: float = Field(..., ge=0.0)
    symbol: str = ""
    quantity: Optional[float] = None
    unit: str = "PKR"
    binance_btc_qty: Optional[float] = None
    notes: str = ""


class SecretUpdateRequest(BaseModel):
    telegram_bot_token: Optional[str] = None
    telegram_chat_id: Optional[str] = None
    llm_api_key: Optional[str] = None


class SettingsUpdateRequest(BaseModel):
    settings: PortfolioSettings
    secrets: Optional[SecretUpdateRequest] = None


def run_market_and_alerts_cycle(db: PortfolioDB, market: MarketDataService, with_news: bool = True) -> Dict[str, Any]:
    settings = db.get_settings()
    m_res = market.refresh_all(settings)
    news_items = db.get_news_items(limit=60)
    if with_news and settings.news.enabled:
        news_items = refresh_all_news(db, settings, market.recent_announcements)

    quotes = db.get_all_latest_quotes()
    histories = {sym: db.get_history(sym, max(120, settings.drawdown.lookback_days + 10)) for sym in quotes}
    states = db.get_alert_states()
    dips, new_dip_alerts, next_states = evaluate_drawdowns(
        settings, quotes, histories, states, market.recent_announcements
    )
    for st in next_states:
        db.upsert_alert_state(
            st["symbol"],
            st["alert_type"],
            st["current_tier"],
            st["peak_price"],
            st["last_price"],
            st["last_fired_at"],
            st["recovered_at"],
            st["metadata"],
        )

    for al in new_dip_alerts:
        sent = False
        if settings.telegram.enabled and settings.telegram.notify_dips:
            sent = send_telegram_text(db, f"{al['title']}\n\n{al['message']}")
        db.add_alert_event(al["alert_type"], al["severity"], al["symbol"], al["title"], al["message"], sent)

    health = evaluate_system_health(db, settings)
    for hal in health.get("new_alerts", []):
        sent = False
        if settings.telegram.enabled and settings.telegram.notify_health:
            sent = send_telegram_text(db, f"{hal['title']}\n\n{hal['message']}", urgent=(hal["severity"] == "high"))
        db.add_alert_event(hal["alert_type"], hal["severity"], hal["symbol"], hal["title"], hal["message"], sent)

    return {"market": m_res, "dips_count": len(dips), "new_alerts": len(new_dip_alerts), "health": health["overall"], "news_count": len(news_items)}


def _payday_job(db: PortfolioDB) -> None:
    settings = db.get_settings()
    if not (settings.telegram.enabled and settings.telegram.notify_payday):
        return
    snap = read_portfolio_snapshot(db, settings)
    alloc = compute_allocation(settings, snap["sleeve_values_pkr"], snap["dip_reserve_pkr"])
    quotes = db.get_all_latest_quotes()
    histories = {s: db.get_history(s, 180) for s in quotes}
    dips, _, _ = evaluate_drawdowns(settings, quotes, histories, db.get_alert_states(), [])
    plan = compute_deposit_plan(
        settings,
        settings.monthly_budget_pkr,
        "monthly",
        alloc,
        dips,
        snap["binance_btc_qty"],
        quotes.get("BTC-USD", {}).get("price"),
        quotes.get("USD-PKR", {}).get("price"),
    )
    lines = ["Monthly Payday Digest", format_status_message(db), "", f"Plan for PKR {settings.monthly_budget_pkr:,.0f}:"]
    for a in plan["actions"]:
        lines.append(f"{a['step']}. {a['title']}")
    for w in plan["warnings"]:
        lines.append(f"! {w['title']}: {w['detail']}")
    send_telegram_text(db, "\n".join(lines))


def create_app(db: Optional[PortfolioDB] = None, enable_scheduler: bool = True) -> FastAPI:
    store = db or PortfolioDB()
    market = MarketDataService(store)
    tg_bot = PortfolioTelegramBot(store, lambda: run_market_and_alerts_cycle(store, market, True))
    scheduler: Optional[BackgroundScheduler] = None

    @asynccontextmanager
    async def lifespan(_app: FastAPI):
        nonlocal scheduler
        if enable_scheduler:
            settings = store.get_settings()
            tz = ZoneInfo(settings.schedule.timezone or "Asia/Karachi")
            scheduler = BackgroundScheduler(timezone=tz)
            # Initial non-blocking warm refresh shortly after boot
            scheduler.add_job(lambda: run_market_and_alerts_cycle(store, market, True), "date")
            scheduler.add_job(
                lambda: run_market_and_alerts_cycle(store, market, True),
                "interval",
                hours=settings.schedule.crypto_check_hours,
                id="periodic_market_refresh",
                replace_existing=True,
            )
            scheduler.add_job(
                lambda: run_market_and_alerts_cycle(store, market, True),
                "cron",
                day_of_week="mon-fri",
                hour=settings.schedule.psx_check_hour,
                minute=settings.schedule.psx_check_minute,
                id="psx_close_check",
                replace_existing=True,
            )
            scheduler.add_job(
                lambda: _payday_job(store),
                "cron",
                day=settings.schedule.payday_day,
                hour=settings.schedule.payday_hour,
                minute=0,
                id="payday_digest",
                replace_existing=True,
            )
            scheduler.start()
            asyncio.create_task(tg_bot.start())
        try:
            yield
        finally:
            if scheduler:
                scheduler.shutdown(wait=False)
            await tg_bot.stop()

    api = FastAPI(title="Harrbor Portfolio Companion", version=VERSION, lifespan=lifespan)

    def _overview_payload() -> Dict[str, Any]:
        settings = store.get_settings()
        snap = read_portfolio_snapshot(store, settings)
        alloc = compute_allocation(settings, snap["sleeve_values_pkr"], snap["dip_reserve_pkr"])
        quotes = store.get_all_latest_quotes()
        histories = {s: store.get_history(s, max(120, settings.drawdown.lookback_days + 10)) for s in quotes}
        dips, _, _ = evaluate_drawdowns(settings, quotes, histories, store.get_alert_states(), market.recent_announcements)
        health = evaluate_system_health(store, settings)
        default_plan = compute_deposit_plan(
            settings,
            settings.monthly_budget_pkr,
            "monthly",
            alloc,
            dips,
            snap["binance_btc_qty"],
            quotes.get("BTC-USD", {}).get("price"),
            quotes.get("USD-PKR", {}).get("price"),
        )
        news_items = store.get_news_items(limit=40)
        brief = build_portfolio_news_brief(settings, news_items, alloc, dips)
        return {
            "version": VERSION,
            "settings": settings.model_dump(),
            "snapshot": snap,
            "allocation": alloc,
            "quotes": quotes,
            "drawdowns": dips,
            "default_plan": default_plan,
            "health": health,
            "news_brief": brief,
            "recent_actions": store.get_logged_actions(limit=15),
            "alert_history": store.get_alert_history(limit=25),
            "manual_balances": store.get_manual_balances(),
        }

    @api.get("/health")
    def health_check() -> Dict[str, Any]:
        return {"ok": True, "version": VERSION}

    @api.get("/api/overview")
    def get_overview() -> Dict[str, Any]:
        return _overview_payload()

    @api.post("/api/plan")
    def calculate_plan(req: PlanRequest) -> Dict[str, Any]:
        settings = store.get_settings()
        snap = read_portfolio_snapshot(store, settings)
        alloc = compute_allocation(settings, snap["sleeve_values_pkr"], snap["dip_reserve_pkr"])
        quotes = store.get_all_latest_quotes()
        histories = {s: store.get_history(s, max(120, settings.drawdown.lookback_days + 10)) for s in quotes}
        dips, _, _ = evaluate_drawdowns(settings, quotes, histories, store.get_alert_states(), market.recent_announcements)
        return compute_deposit_plan(
            settings=settings,
            amount_pkr=req.amount_pkr,
            mode=req.mode,
            allocation=alloc,
            drawdown_rows=dips,
            binance_btc_qty=snap["binance_btc_qty"],
            btc_usd_price=quotes.get("BTC-USD", {}).get("price"),
            usd_pkr_price=quotes.get("USD-PKR", {}).get("price"),
            rebalance_weighted=req.rebalance_weighted,
        )

    @api.post("/api/actions/log")
    def log_action(req: LogActionRequest) -> Dict[str, Any]:
        assert_no_secret_material(req.notes, "notes")
        settings = store.get_settings()
        manual = store.get_manual_balances()
        cur_val = float(manual.get(req.sleeve_id, {}).get("amount_pkr") or 0.0)
        cur_bin_btc = float(manual.get(req.sleeve_id, {}).get("binance_btc_qty") or 0.0)
        new_bin_btc = req.binance_btc_qty if req.binance_btc_qty is not None else cur_bin_btc

        if req.action_type == "buy":
            store.upsert_manual_balance(req.sleeve_id, cur_val + req.amount_pkr, unit=req.unit, binance_btc_qty=new_bin_btc)
        elif req.action_type == "sell":
            store.upsert_manual_balance(req.sleeve_id, max(0.0, cur_val - req.amount_pkr), unit=req.unit, binance_btc_qty=new_bin_btc)
        elif req.action_type in ("reserve_set", "sleeve_set"):
            store.upsert_manual_balance(req.sleeve_id, req.amount_pkr, unit=req.unit, quantity=req.quantity or 0.0, binance_btc_qty=new_bin_btc)

        action_id = store.add_logged_action(
            req.action_type,
            req.sleeve_id,
            req.amount_pkr,
            symbol=req.symbol,
            quantity=req.quantity,
            notes=req.notes,
        )
        res: Dict[str, Any] = {"ok": True, "id": action_id}
        if req.action_type == "dividend":
            snap = read_portfolio_snapshot(store, settings)
            alloc = compute_allocation(settings, snap["sleeve_values_pkr"], snap["dip_reserve_pkr"])
            res["dividend_recommendation"] = compute_dividend_recycling(settings, req.amount_pkr, req.symbol or req.sleeve_id, alloc)
        return res

    @api.get("/api/dips")
    def get_dips() -> Dict[str, Any]:
        settings = store.get_settings()
        quotes = store.get_all_latest_quotes()
        histories = {s: store.get_history(s, max(120, settings.drawdown.lookback_days + 10)) for s in quotes}
        dips, _, _ = evaluate_drawdowns(settings, quotes, histories, store.get_alert_states(), market.recent_announcements)
        return {"drawdowns": dips, "lookback_days": settings.drawdown.lookback_days, "baseline_mode": settings.drawdown.baseline_mode}

    @api.post("/api/dips/refresh")
    def refresh_dips() -> Dict[str, Any]:
        res = run_market_and_alerts_cycle(store, market, with_news=False)
        return {"ok": True, "summary": res, **get_dips()}

    @api.get("/api/news")
    def get_news(category: Optional[str] = Query(None)) -> Dict[str, Any]:
        settings = store.get_settings()
        items = store.get_news_items(category=category, limit=60)
        snap = read_portfolio_snapshot(store, settings)
        alloc = compute_allocation(settings, snap["sleeve_values_pkr"], snap["dip_reserve_pkr"])
        quotes = store.get_all_latest_quotes()
        histories = {s: store.get_history(s, max(120, settings.drawdown.lookback_days + 10)) for s in quotes}
        dips, _, _ = evaluate_drawdowns(settings, quotes, histories, store.get_alert_states(), market.recent_announcements)
        brief = build_portfolio_news_brief(settings, items, alloc, dips)
        sec = store.read_env_secrets()
        brief = maybe_enhance_brief_with_llm(brief, items, settings, sec.get("PORTFOLIO_LLM_API_KEY", ""))
        return {"items": items, "brief": brief}

    @api.post("/api/news/refresh")
    def trigger_news_refresh() -> Dict[str, Any]:
        settings = store.get_settings()
        if not market.recent_announcements:
            with market._client() as client:
                market.refresh_psx(client, settings)
        refresh_all_news(store, settings, market.recent_announcements)
        return get_news()

    @api.get("/api/settings")
    def get_settings_api() -> Dict[str, Any]:
        return {"settings": store.get_settings().model_dump()}

    @api.put("/api/settings")
    def update_settings_api(req: SettingsUpdateRequest) -> Dict[str, Any]:
        if req.secrets:
            sec_updates: Dict[str, str] = {}
            if req.secrets.telegram_bot_token is not None and req.secrets.telegram_bot_token.strip():
                assert_no_secret_material(req.secrets.telegram_bot_token, "telegram_bot_token")
                sec_updates["TELEGRAM_BOT_TOKEN"] = req.secrets.telegram_bot_token.strip()
            if req.secrets.telegram_chat_id is not None and req.secrets.telegram_chat_id.strip():
                sec_updates["TELEGRAM_CHAT_ID"] = req.secrets.telegram_chat_id.strip()
            if req.secrets.llm_api_key is not None and req.secrets.llm_api_key.strip():
                assert_no_secret_material(req.secrets.llm_api_key, "llm_api_key")
                sec_updates["PORTFOLIO_LLM_API_KEY"] = req.secrets.llm_api_key.strip()
            if sec_updates:
                store.update_env_secrets(sec_updates)
        saved = store.save_settings(req.settings)
        return {"ok": True, "settings": saved.model_dump()}

    @api.post("/api/settings/reset")
    def reset_settings_api() -> Dict[str, Any]:
        saved = store.reset_settings()
        return {"ok": True, "settings": saved.model_dump()}

    @api.post("/api/telegram/test")
    def test_telegram_api() -> Dict[str, Any]:
        sec = store.read_env_secrets()
        if not sec.get("TELEGRAM_BOT_TOKEN") or not sec.get("TELEGRAM_CHAT_ID"):
            raise HTTPException(status_code=400, detail="Configure Telegram bot token and chat ID first.")
        ok = send_telegram_text(store, "Harrbor Portfolio Companion: Test notification verified.", urgent=True)
        if not ok:
            raise HTTPException(status_code=502, detail="Telegram delivery failed. Check bot token and chat ID.")
        return {"ok": True}

    @api.get("/api/monitor/health")
    def get_monitor_health() -> Dict[str, Any]:
        settings = store.get_settings()
        return {
            "health": evaluate_system_health(store, settings),
            "alert_history": store.get_alert_history(limit=30),
        }

    @api.post("/api/monitor/run")
    def run_monitor_now() -> Dict[str, Any]:
        res = run_market_and_alerts_cycle(store, market, with_news=True)
        return {"ok": True, "cycle": res, **get_monitor_health()}

    # --- Wealthfolio Custom Market Data Provider Endpoints ---

    @api.get("/api/market/latest/{symbol}")
    def market_latest(symbol: str) -> Dict[str, Any]:
        clean = symbol.strip().upper().replace("PSX:", "")
        q = store.get_latest_quote(clean)
        if not q:
            raise HTTPException(status_code=404, detail=f"Unknown or uncached symbol: {clean}")
        return {
            "symbol": clean,
            "price": q["price"],
            "currency": q["currency"],
            "timestamp": q["updated_at"],
            "source": q["source"],
        }

    @api.get("/api/market/history/{symbol}")
    def market_history(symbol: str, from_date: Optional[str] = Query(None, alias="from"), to_date: Optional[str] = Query(None, alias="to")) -> List[Dict[str, Any]]:
        clean = symbol.strip().upper().replace("PSX:", "")
        rows = store.get_history(clean, days=365)
        if from_date:
            rows = [r for r in rows if r["date"] >= from_date[:10]]
        if to_date:
            rows = [r for r in rows if r["date"] <= to_date[:10]]
        return [{"date": r["date"], "close": r["close"]} for r in rows]

    return api


app = create_app()
