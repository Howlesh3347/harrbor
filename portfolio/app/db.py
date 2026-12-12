"""SQLite storage, atomic migrations, market cache, alert state, and .env secret management."""

from __future__ import annotations

import json
import os
import sqlite3
import stat
from contextlib import contextmanager
from datetime import datetime, timezone
from typing import Any, Dict, Iterable, List, Optional

from .settings_model import PortfolioSettings, mask_secret


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()


def default_data_dir() -> str:
    return os.environ.get("PORTFOLIO_DATA_DIR", "/data")


class PortfolioDB:
    def __init__(self, data_dir: Optional[str] = None) -> None:
        self.data_dir = data_dir or default_data_dir()
        os.makedirs(self.data_dir, exist_ok=True)
        self.db_path = os.path.join(self.data_dir, "portfolio.db")
        self.env_path = os.path.join(self.data_dir, ".env")
        self._init_schema()

    @contextmanager
    def connect(self) -> Iterable[sqlite3.Connection]:
        con = sqlite3.connect(self.db_path, timeout=30)
        con.row_factory = sqlite3.Row
        con.execute("PRAGMA journal_mode=WAL")
        con.execute("PRAGMA busy_timeout=30000")
        try:
            yield con
            con.commit()
        finally:
            con.close()

    def _init_schema(self) -> None:
        with self.connect() as con:
            con.executescript(
                """
                CREATE TABLE IF NOT EXISTS settings (
                    key TEXT PRIMARY KEY,
                    value_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS latest_quotes (
                    symbol TEXT PRIMARY KEY,
                    asset_class TEXT NOT NULL,
                    price REAL NOT NULL,
                    currency TEXT NOT NULL,
                    high_52w REAL,
                    low_52w REAL,
                    change_pct REAL,
                    source TEXT NOT NULL,
                    is_stale INTEGER NOT NULL DEFAULT 0,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS price_history (
                    symbol TEXT NOT NULL,
                    asset_class TEXT NOT NULL,
                    date TEXT NOT NULL,
                    open REAL,
                    high REAL,
                    low REAL,
                    close REAL NOT NULL,
                    volume REAL,
                    source TEXT NOT NULL,
                    fetched_at TEXT NOT NULL,
                    PRIMARY KEY (symbol, date)
                );

                CREATE INDEX IF NOT EXISTS idx_price_history_sym_date
                ON price_history (symbol, date DESC);

                CREATE TABLE IF NOT EXISTS alert_state (
                    symbol TEXT NOT NULL,
                    alert_type TEXT NOT NULL,
                    current_tier INTEGER NOT NULL DEFAULT 0,
                    peak_price REAL,
                    last_price REAL,
                    last_fired_at TEXT,
                    recovered_at TEXT,
                    metadata_json TEXT NOT NULL DEFAULT '{}',
                    PRIMARY KEY (symbol, alert_type)
                );

                CREATE TABLE IF NOT EXISTS alert_history (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    alert_type TEXT NOT NULL,
                    severity TEXT NOT NULL,
                    symbol TEXT NOT NULL,
                    title TEXT NOT NULL,
                    message TEXT NOT NULL,
                    delivered_telegram INTEGER NOT NULL DEFAULT 0,
                    created_at TEXT NOT NULL
                );

                CREATE INDEX IF NOT EXISTS idx_alert_history_created
                ON alert_history (created_at DESC);

                CREATE TABLE IF NOT EXISTS provider_health (
                    provider TEXT PRIMARY KEY,
                    status TEXT NOT NULL,
                    active_source TEXT NOT NULL,
                    last_success_at TEXT,
                    last_error TEXT NOT NULL DEFAULT '',
                    consecutive_failures INTEGER NOT NULL DEFAULT 0,
                    latency_ms INTEGER NOT NULL DEFAULT 0,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS news_items (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    source TEXT NOT NULL,
                    symbol TEXT NOT NULL DEFAULT '',
                    category TEXT NOT NULL,
                    title TEXT NOT NULL,
                    url TEXT NOT NULL DEFAULT '',
                    published_at TEXT NOT NULL,
                    sentiment TEXT NOT NULL DEFAULT 'Neutral',
                    impact_score INTEGER NOT NULL DEFAULT 0,
                    summary TEXT NOT NULL DEFAULT '',
                    fetched_at TEXT NOT NULL,
                    UNIQUE (source, url, title)
                );

                CREATE INDEX IF NOT EXISTS idx_news_published
                ON news_items (published_at DESC, fetched_at DESC);

                CREATE TABLE IF NOT EXISTS manual_balances (
                    sleeve_id TEXT PRIMARY KEY,
                    label TEXT NOT NULL DEFAULT '',
                    amount_pkr REAL NOT NULL DEFAULT 0.0,
                    quantity REAL NOT NULL DEFAULT 0.0,
                    unit TEXT NOT NULL DEFAULT 'PKR',
                    binance_btc_qty REAL NOT NULL DEFAULT 0.0,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS logged_actions (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    action_type TEXT NOT NULL,
                    sleeve_id TEXT NOT NULL,
                    symbol TEXT NOT NULL DEFAULT '',
                    amount_pkr REAL NOT NULL,
                    quantity REAL,
                    price REAL,
                    notes TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL
                );
                """
            )

    # --- Settings & Runtime Secrets ---

    def read_env_secrets(self) -> Dict[str, str]:
        secrets = {
            "TELEGRAM_BOT_TOKEN": os.environ.get("TELEGRAM_BOT_TOKEN", "").strip(),
            "TELEGRAM_CHAT_ID": os.environ.get("TELEGRAM_CHAT_ID", "").strip(),
            "PORTFOLIO_LLM_API_KEY": os.environ.get("PORTFOLIO_LLM_API_KEY", "").strip(),
        }
        if os.path.isfile(self.env_path):
            try:
                with open(self.env_path, "r", encoding="utf-8") as f:
                    for raw in f:
                        line = raw.strip()
                        if not line or line.startswith("#") or "=" not in line:
                            continue
                        k, v = line.split("=", 1)
                        k = k.strip()
                        v = v.strip().strip('"').strip("'")
                        if k in secrets and v:
                            secrets[k] = v
            except OSError:
                pass
        return secrets

    def update_env_secrets(self, updates: Dict[str, str]) -> None:
        allowed = ("TELEGRAM_BOT_TOKEN", "TELEGRAM_CHAT_ID", "PORTFOLIO_LLM_API_KEY")
        current = self.read_env_secrets()
        for k in allowed:
            if k in updates and updates[k] is not None:
                current[k] = str(updates[k]).strip()
                os.environ[k] = current[k]
        lines = ["# Harrbor Portfolio Companion runtime secrets (chmod 600; never commit)"]
        for k in allowed:
            lines.append(f"{k}={current.get(k, '')}")
        tmp_path = self.env_path + ".tmp"
        with open(tmp_path, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        os.chmod(tmp_path, stat.S_IRUSR | stat.S_IWUSR)
        os.replace(tmp_path, self.env_path)

    def get_settings(self) -> PortfolioSettings:
        with self.connect() as con:
            row = con.execute("SELECT value_json FROM settings WHERE key = 'strategy'").fetchone()
        if row:
            try:
                raw = json.loads(row["value_json"])
                settings = PortfolioSettings.model_validate(raw)
            except Exception:
                settings = PortfolioSettings()
        else:
            settings = PortfolioSettings()
            self.save_settings(settings)

        sec = self.read_env_secrets()
        tok = sec.get("TELEGRAM_BOT_TOKEN", "")
        cid = sec.get("TELEGRAM_CHAT_ID", "")
        llm_key = sec.get("PORTFOLIO_LLM_API_KEY", "")
        settings.telegram.bot_token_configured = bool(tok)
        settings.telegram.bot_token_masked = mask_secret(tok)
        settings.telegram.chat_id_masked = mask_secret(cid)
        settings.news.llm_key_configured = bool(llm_key)
        return settings

    def save_settings(self, settings: PortfolioSettings) -> PortfolioSettings:
        payload = settings.model_dump()
        # Never persist masked flags as authoritative secrets in settings JSON
        if "telegram" in payload:
            payload["telegram"]["bot_token_configured"] = False
            payload["telegram"]["bot_token_masked"] = ""
            payload["telegram"]["chat_id_masked"] = ""
        if "news" in payload:
            payload["news"]["llm_key_configured"] = False
        now = utc_now_iso()
        with self.connect() as con:
            con.execute(
                "INSERT INTO settings (key, value_json, updated_at) VALUES ('strategy', ?, ?) "
                "ON CONFLICT(key) DO UPDATE SET value_json=excluded.value_json, updated_at=excluded.updated_at",
                (json.dumps(payload), now),
            )
        return self.get_settings()

    def reset_settings(self) -> PortfolioSettings:
        return self.save_settings(PortfolioSettings())

    # --- Market Data Persistence ---

    def upsert_latest_quote(
        self,
        symbol: str,
        asset_class: str,
        price: float,
        currency: str,
        source: str,
        high_52w: Optional[float] = None,
        low_52w: Optional[float] = None,
        change_pct: Optional[float] = None,
        is_stale: bool = False,
        updated_at: Optional[str] = None,
    ) -> None:
        now = updated_at or utc_now_iso()
        with self.connect() as con:
            con.execute(
                """
                INSERT INTO latest_quotes
                    (symbol, asset_class, price, currency, high_52w, low_52w, change_pct, source, is_stale, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(symbol) DO UPDATE SET
                    asset_class=excluded.asset_class,
                    price=excluded.price,
                    currency=excluded.currency,
                    high_52w=COALESCE(excluded.high_52w, latest_quotes.high_52w),
                    low_52w=COALESCE(excluded.low_52w, latest_quotes.low_52w),
                    change_pct=COALESCE(excluded.change_pct, latest_quotes.change_pct),
                    source=excluded.source,
                    is_stale=excluded.is_stale,
                    updated_at=excluded.updated_at
                """,
                (symbol.upper(), asset_class, float(price), currency.upper(), high_52w, low_52w, change_pct, source, 1 if is_stale else 0, now),
            )

    def mark_quote_stale(self, symbol: str) -> None:
        with self.connect() as con:
            con.execute("UPDATE latest_quotes SET is_stale = 1 WHERE symbol = ?", (symbol.upper(),))

    def get_latest_quote(self, symbol: str) -> Optional[Dict[str, Any]]:
        with self.connect() as con:
            row = con.execute("SELECT * FROM latest_quotes WHERE symbol = ?", (symbol.upper(),)).fetchone()
        return dict(row) if row else None

    def get_all_latest_quotes(self) -> Dict[str, Dict[str, Any]]:
        with self.connect() as con:
            rows = con.execute("SELECT * FROM latest_quotes ORDER BY symbol").fetchall()
        return {r["symbol"]: dict(r) for r in rows}

    def upsert_history_points(self, symbol: str, asset_class: str, rows: List[Dict[str, Any]], source: str) -> int:
        if not rows:
            return 0
        now = utc_now_iso()
        sym = symbol.upper()
        with self.connect() as con:
            con.executemany(
                """
                INSERT INTO price_history
                    (symbol, asset_class, date, open, high, low, close, volume, source, fetched_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(symbol, date) DO UPDATE SET
                    open=COALESCE(excluded.open, price_history.open),
                    high=COALESCE(excluded.high, price_history.high),
                    low=COALESCE(excluded.low, price_history.low),
                    close=excluded.close,
                    volume=COALESCE(excluded.volume, price_history.volume),
                    source=excluded.source,
                    fetched_at=excluded.fetched_at
                """,
                [
                    (
                        sym,
                        asset_class,
                        str(r["date"])[:10],
                        r.get("open"),
                        r.get("high"),
                        r.get("low"),
                        float(r["close"]),
                        r.get("volume"),
                        source,
                        now,
                    )
                    for r in rows
                    if r.get("close") is not None and float(r["close"]) > 0
                ],
            )
        return len(rows)

    def get_history(self, symbol: str, days: int = 120) -> List[Dict[str, Any]]:
        with self.connect() as con:
            rows = con.execute(
                """
                SELECT date, open, high, low, close, volume, source
                FROM price_history
                WHERE symbol = ?
                ORDER BY date DESC
                LIMIT ?
                """,
                (symbol.upper(), int(days)),
            ).fetchall()
        out = [dict(r) for r in rows]
        out.reverse()
        return out

    # --- Alert State & History ---

    def get_alert_states(self) -> Dict[str, Dict[str, Any]]:
        with self.connect() as con:
            rows = con.execute("SELECT * FROM alert_state").fetchall()
        res: Dict[str, Dict[str, Any]] = {}
        for r in rows:
            d = dict(r)
            res[f"{d['symbol']}:{d['alert_type']}"] = d
        return res

    def upsert_alert_state(
        self,
        symbol: str,
        alert_type: str,
        current_tier: int,
        peak_price: Optional[float],
        last_price: Optional[float],
        last_fired_at: Optional[str],
        recovered_at: Optional[str] = None,
        metadata: Optional[Dict[str, Any]] = None,
    ) -> None:
        with self.connect() as con:
            con.execute(
                """
                INSERT INTO alert_state
                    (symbol, alert_type, current_tier, peak_price, last_price, last_fired_at, recovered_at, metadata_json)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(symbol, alert_type) DO UPDATE SET
                    current_tier=excluded.current_tier,
                    peak_price=excluded.peak_price,
                    last_price=excluded.last_price,
                    last_fired_at=excluded.last_fired_at,
                    recovered_at=excluded.recovered_at,
                    metadata_json=excluded.metadata_json
                """,
                (
                    symbol.upper(),
                    alert_type,
                    int(current_tier),
                    peak_price,
                    last_price,
                    last_fired_at,
                    recovered_at,
                    json.dumps(metadata or {}),
                ),
            )

    def add_alert_event(
        self,
        alert_type: str,
        severity: str,
        symbol: str,
        title: str,
        message: str,
        delivered_telegram: bool = False,
    ) -> int:
        now = utc_now_iso()
        with self.connect() as con:
            cur = con.execute(
                """
                INSERT INTO alert_history
                    (alert_type, severity, symbol, title, message, delivered_telegram, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (alert_type, severity, symbol.upper(), title, message, 1 if delivered_telegram else 0, now),
            )
            return int(cur.lastrowid)

    def get_alert_history(self, limit: int = 50) -> List[Dict[str, Any]]:
        with self.connect() as con:
            rows = con.execute("SELECT * FROM alert_history ORDER BY id DESC LIMIT ?", (int(limit),)).fetchall()
        return [dict(r) for r in rows]

    # --- Provider Health ---

    def record_provider_success(self, provider: str, active_source: str, latency_ms: int) -> None:
        now = utc_now_iso()
        status = "degraded" if "fallback" in active_source.lower() or "cache" in active_source.lower() else "ok"
        with self.connect() as con:
            con.execute(
                """
                INSERT INTO provider_health
                    (provider, status, active_source, last_success_at, last_error, consecutive_failures, latency_ms, updated_at)
                VALUES (?, ?, ?, ?, '', 0, ?, ?)
                ON CONFLICT(provider) DO UPDATE SET
                    status=excluded.status,
                    active_source=excluded.active_source,
                    last_success_at=excluded.last_success_at,
                    last_error='',
                    consecutive_failures=0,
                    latency_ms=excluded.latency_ms,
                    updated_at=excluded.updated_at
                """,
                (provider, status, active_source, now, int(latency_ms), now),
            )

    def record_provider_failure(self, provider: str, error_msg: str) -> int:
        now = utc_now_iso()
        with self.connect() as con:
            row = con.execute("SELECT consecutive_failures, active_source, last_success_at FROM provider_health WHERE provider = ?", (provider,)).fetchone()
            fails = (int(row["consecutive_failures"]) if row else 0) + 1
            active = row["active_source"] if row else "none"
            con.execute(
                """
                INSERT INTO provider_health
                    (provider, status, active_source, last_success_at, last_error, consecutive_failures, latency_ms, updated_at)
                VALUES (?, 'error', ?, ?, ?, ?, 0, ?)
                ON CONFLICT(provider) DO UPDATE SET
                    status='error',
                    last_error=excluded.last_error,
                    consecutive_failures=excluded.consecutive_failures,
                    updated_at=excluded.updated_at
                """,
                (provider, active, row["last_success_at"] if row else None, str(error_msg)[:300], fails, now),
            )
            return fails

    def get_provider_health(self) -> List[Dict[str, Any]]:
        with self.connect() as con:
            rows = con.execute("SELECT * FROM provider_health ORDER BY provider").fetchall()
        return [dict(r) for r in rows]

    # --- News ---

    def upsert_news_items(self, items: List[Dict[str, Any]]) -> int:
        if not items:
            return 0
        now = utc_now_iso()
        with self.connect() as con:
            con.executemany(
                """
                INSERT INTO news_items
                    (source, symbol, category, title, url, published_at, sentiment, impact_score, summary, fetched_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(source, url, title) DO UPDATE SET
                    category=excluded.category,
                    sentiment=excluded.sentiment,
                    impact_score=excluded.impact_score,
                    summary=excluded.summary,
                    fetched_at=excluded.fetched_at
                """,
                [
                    (
                        it.get("source", ""),
                        it.get("symbol", ""),
                        it.get("category", "Market News"),
                        it.get("title", "")[:300],
                        it.get("url", ""),
                        it.get("published_at", now),
                        it.get("sentiment", "Neutral"),
                        int(it.get("impact_score", 0)),
                        it.get("summary", ""),
                        now,
                    )
                    for it in items
                    if it.get("title")
                ],
            )
        return len(items)

    def get_news_items(self, category: Optional[str] = None, limit: int = 60) -> List[Dict[str, Any]]:
        with self.connect() as con:
            if category and category.lower() != "all":
                rows = con.execute(
                    "SELECT * FROM news_items WHERE category = ? ORDER BY published_at DESC, id DESC LIMIT ?",
                    (category, int(limit)),
                ).fetchall()
            else:
                rows = con.execute(
                    "SELECT * FROM news_items ORDER BY published_at DESC, id DESC LIMIT ?",
                    (int(limit),),
                ).fetchall()
        return [dict(r) for r in rows]

    # --- Manual Balances & Logged Actions ---

    def get_manual_balances(self) -> Dict[str, Dict[str, Any]]:
        with self.connect() as con:
            rows = con.execute("SELECT * FROM manual_balances").fetchall()
        return {r["sleeve_id"]: dict(r) for r in rows}

    def upsert_manual_balance(
        self,
        sleeve_id: str,
        amount_pkr: float,
        label: str = "",
        quantity: float = 0.0,
        unit: str = "PKR",
        binance_btc_qty: float = 0.0,
    ) -> None:
        now = utc_now_iso()
        with self.connect() as con:
            con.execute(
                """
                INSERT INTO manual_balances (sleeve_id, label, amount_pkr, quantity, unit, binance_btc_qty, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(sleeve_id) DO UPDATE SET
                    label=COALESCE(NULLIF(excluded.label, ''), manual_balances.label),
                    amount_pkr=excluded.amount_pkr,
                    quantity=excluded.quantity,
                    unit=excluded.unit,
                    binance_btc_qty=excluded.binance_btc_qty,
                    updated_at=excluded.updated_at
                """,
                (sleeve_id, label, float(amount_pkr), float(quantity), unit, float(binance_btc_qty), now),
            )

    def add_logged_action(
        self,
        action_type: str,
        sleeve_id: str,
        amount_pkr: float,
        symbol: str = "",
        quantity: Optional[float] = None,
        price: Optional[float] = None,
        notes: str = "",
    ) -> int:
        now = utc_now_iso()
        with self.connect() as con:
            cur = con.execute(
                """
                INSERT INTO logged_actions (action_type, sleeve_id, symbol, amount_pkr, quantity, price, notes, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (action_type, sleeve_id, symbol.upper(), float(amount_pkr), quantity, price, notes[:300], now),
            )
            return int(cur.lastrowid)

    def get_logged_actions(self, limit: int = 30) -> List[Dict[str, Any]]:
        with self.connect() as con:
            rows = con.execute("SELECT * FROM logged_actions ORDER BY id DESC LIMIT ?", (int(limit),)).fetchall()
        return [dict(r) for r in rows]
