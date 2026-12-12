"""Telegram alert dispatcher and interactive command handler (Zero-Custody read-only + manual log)."""

from __future__ import annotations

import logging
from datetime import datetime, timedelta, timezone
from typing import Any, Callable, Dict, Optional

import httpx
from telegram import Update
from telegram.ext import Application, CommandHandler, ContextTypes

from .db import PortfolioDB
from .engine import compute_allocation, compute_deposit_plan, compute_dividend_recycling, evaluate_drawdowns
from .wealthfolio_sync import read_portfolio_snapshot

logger = logging.getLogger("portfolio.telegram")
PKT_TZ = timezone(timedelta(hours=5))


def _in_quiet_hours(start_h: int, end_h: int, now_pkt: Optional[datetime] = None) -> bool:
    h = (now_pkt or datetime.now(PKT_TZ)).hour
    if start_h == end_h:
        return False
    if start_h < end_h:
        return start_h <= h < end_h
    return h >= start_h or h < end_h


def send_telegram_text(db: PortfolioDB, text: str, urgent: bool = False) -> bool:
    sec = db.read_env_secrets()
    token = sec.get("TELEGRAM_BOT_TOKEN", "")
    chat_id = sec.get("TELEGRAM_CHAT_ID", "")
    if not token or not chat_id:
        return False
    settings = db.get_settings()
    if not urgent and _in_quiet_hours(settings.telegram.quiet_start_hour, settings.telegram.quiet_end_hour):
        return False
    try:
        with httpx.Client(timeout=10.0) as client:
            r = client.post(
                f"https://api.telegram.org/bot{token}/sendMessage",
                json={"chat_id": chat_id, "text": text, "disable_web_page_preview": True},
            )
            return r.status_code == 200 and bool(r.json().get("ok"))
    except Exception as e:
        logger.warning("Telegram send failed: %s", e)
        return False


def format_status_message(db: PortfolioDB) -> str:
    settings = db.get_settings()
    snap = read_portfolio_snapshot(db, settings)
    alloc = compute_allocation(settings, snap["sleeve_values_pkr"], snap["dip_reserve_pkr"])
    quotes = db.get_all_latest_quotes()
    histories = {sym: db.get_history(sym, 180) for sym in quotes}
    dips, _, _ = evaluate_drawdowns(settings, quotes, histories, db.get_alert_states(), [])
    active_dips = [d for d in dips if d["active_tier"] > 0]

    lines = [f"Harrbor Portfolio Status ({settings.base_currency})"]
    lines.append(f"Net Worth: PKR {alloc['net_worth_pkr']:,.0f} (Invested {alloc['invested_total_pkr']:,.0f})")
    lines.append(f"Dip Reserve: PKR {alloc['dip_reserve_pkr']:,.0f} ({alloc['dip_reserve_share_pct']:.1f}% | cap {alloc['dip_reserve_cap_pct']:.0f}%)")
    for s in alloc["sleeves"]:
        flag = " [!]" if s["drifted"] else ""
        lines.append(f"• {s['name']}: {s['actual_pct']:.1f}% / {s['target_pct']:.0f}% ({s['drift_pct']:+.1f}pp){flag}")
    if active_dips:
        lines.append("Active Dips: " + ", ".join(f"{d['symbol']} T{d['active_tier']} (-{d['drawdown_pct']:.1f}%)" for d in active_dips))
    else:
        lines.append("Active Dips: None")
    return "\n".join(lines)


class PortfolioTelegramBot:
    def __init__(self, db: PortfolioDB, refresh_cb: Callable[[], Dict[str, Any]]) -> None:
        self.db = db
        self.refresh_cb = refresh_cb
        self.app: Optional[Application] = None
        self.allowed_chat_id: str = ""

    def _authorized(self, update: Update) -> bool:
        if not update.effective_chat or not self.allowed_chat_id:
            return False
        return str(update.effective_chat.id) == str(self.allowed_chat_id)

    async def start(self) -> None:
        sec = self.db.read_env_secrets()
        settings = self.db.get_settings()
        token = sec.get("TELEGRAM_BOT_TOKEN", "")
        chat_id = sec.get("TELEGRAM_CHAT_ID", "")
        if not settings.telegram.enabled or not token or not chat_id:
            return
        self.allowed_chat_id = chat_id
        app = Application.builder().token(token).build()
        app.add_handler(CommandHandler("status", self.cmd_status))
        app.add_handler(CommandHandler("payday", self.cmd_payday))
        app.add_handler(CommandHandler("log_buy", self.cmd_log_buy))
        app.add_handler(CommandHandler("log_dividend", self.cmd_log_dividend))
        app.add_handler(CommandHandler("reserve", self.cmd_reserve))
        app.add_handler(CommandHandler("news", self.cmd_news))
        app.add_handler(CommandHandler("health", self.cmd_health))
        await app.initialize()
        await app.start()
        if app.updater:
            await app.updater.start_polling(drop_pending_updates=True)
        self.app = app
        logger.info("Telegram bot polling started")

    async def stop(self) -> None:
        if self.app:
            try:
                if self.app.updater:
                    await self.app.updater.stop()
                await self.app.stop()
                await self.app.shutdown()
            except Exception:
                pass
            self.app = None

    async def cmd_status(self, update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
        if not self._authorized(update) or not update.message:
            return
        await update.message.reply_text(format_status_message(self.db))

    async def cmd_payday(self, update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
        if not self._authorized(update) or not update.message:
            return
        settings = self.db.get_settings()
        amt = settings.monthly_budget_pkr
        if context.args:
            try:
                amt = float(context.args[0].replace(",", ""))
            except ValueError:
                await update.message.reply_text("Usage: /payday [amount_pkr]")
                return
        snap = read_portfolio_snapshot(self.db, settings)
        alloc = compute_allocation(settings, snap["sleeve_values_pkr"], snap["dip_reserve_pkr"])
        quotes = self.db.get_all_latest_quotes()
        histories = {s: self.db.get_history(s, 180) for s in quotes}
        dips, _, _ = evaluate_drawdowns(settings, quotes, histories, self.db.get_alert_states(), [])
        plan = compute_deposit_plan(
            settings,
            amt,
            "monthly",
            alloc,
            dips,
            snap["binance_btc_qty"],
            quotes.get("BTC-USD", {}).get("price"),
            quotes.get("USD-PKR", {}).get("price"),
        )
        lines = [f"Deposit Plan for PKR {amt:,.0f} ({settings.dca_pct:.0f}/{settings.dip_reserve_pct:.0f}):"]
        for a in plan["actions"]:
            lines.append(f"{a['step']}. {a['title']}")
        for w in plan["warnings"]:
            lines.append(f"! {w['title']}: {w['detail']}")
        await update.message.reply_text("\n".join(lines))

    async def cmd_log_buy(self, update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
        if not self._authorized(update) or not update.message:
            return
        if len(context.args) < 2:
            await update.message.reply_text("Usage: /log_buy <sleeve_id_or_ticker> <amount_pkr>")
            return
        target = context.args[0].strip()
        try:
            amt = float(context.args[1].replace(",", ""))
        except ValueError:
            await update.message.reply_text("Amount must be a number in PKR.")
            return
        settings = self.db.get_settings()
        sleeve = next((s for s in settings.sleeves if s.id == target.lower() or target.upper() in s.tickers), settings.sleeves[0])
        manual = self.db.get_manual_balances()
        cur = float(manual.get(sleeve.id, {}).get("amount_pkr") or 0.0)
        self.db.upsert_manual_balance(sleeve.id, cur + amt, label=sleeve.name)
        self.db.add_logged_action("buy", sleeve.id, amt, symbol=target.upper(), notes="Logged via Telegram")
        await update.message.reply_text(f"Logged PKR {amt:,.0f} into {sleeve.name}. New companion balance: PKR {cur + amt:,.0f}.")

    async def cmd_log_dividend(self, update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
        if not self._authorized(update) or not update.message:
            return
        if len(context.args) < 2:
            await update.message.reply_text("Usage: /log_dividend <ticker> <amount_pkr>")
            return
        ticker = context.args[0].strip().upper()
        try:
            amt = float(context.args[1].replace(",", ""))
        except ValueError:
            await update.message.reply_text("Amount must be a number in PKR.")
            return
        settings = self.db.get_settings()
        snap = read_portfolio_snapshot(self.db, settings)
        alloc = compute_allocation(settings, snap["sleeve_values_pkr"], snap["dip_reserve_pkr"])
        rec = compute_dividend_recycling(settings, amt, ticker, alloc)
        self.db.add_logged_action("dividend", rec["recommended_sleeve_id"], amt, symbol=ticker, notes="Dividend recycling suggestion")
        await update.message.reply_text(
            f"Dividend PKR {amt:,.0f} ({ticker}) logged.\nRoute into most underweight sleeve: {rec['recommended_sleeve_name']}."
        )

    async def cmd_reserve(self, update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
        if not self._authorized(update) or not update.message:
            return
        manual = self.db.get_manual_balances()
        if context.args:
            try:
                new_amt = float(context.args[0].replace(",", ""))
                self.db.upsert_manual_balance("dip_reserve", new_amt, label="Dip Reserve")
                await update.message.reply_text(f"Dip Reserve manual balance updated to PKR {new_amt:,.0f}.")
                return
            except ValueError:
                await update.message.reply_text("Usage: /reserve [new_amount_pkr]")
                return
        cur = float(manual.get("dip_reserve", {}).get("amount_pkr") or 0.0)
        await update.message.reply_text(f"Manual Dip Reserve balance: PKR {cur:,.0f}\nSend /reserve <amount> to set.")

    async def cmd_news(self, update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
        if not self._authorized(update) or not update.message:
            return
        items = self.db.get_news_items(limit=6)
        if not items:
            await update.message.reply_text("No cached news items yet.")
            return
        lines = ["Latest Market & PSX Headlines:"]
        for it in items[:6]:
            sym = f"[{it['symbol']}] " if it.get("symbol") else ""
            lines.append(f"• {sym}{it['title'][:100]}")
        await update.message.reply_text("\n".join(lines))

    async def cmd_health(self, update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
        if not self._authorized(update) or not update.message:
            return
        provs = self.db.get_provider_health()
        lines = ["Feed Health:"]
        for p in provs:
            lines.append(f"• {p['provider']}: {p['status']} ({p['active_source']}, fails={p['consecutive_failures']})")
        await update.message.reply_text("\n".join(lines))
