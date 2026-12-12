"""Comprehensive regression, parser-contract, sanity-guard & API tests for Harrbor Portfolio Companion."""

from __future__ import annotations

import json
import math
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Dict

import pytest
from fastapi.testclient import TestClient

from app.db import PortfolioDB
from app.engine import (
    compute_allocation,
    compute_deposit_plan,
    compute_dividend_recycling,
    evaluate_drawdowns,
)
from app.main import create_app
from app.market_data import (
    SanityError,
    gram_to_tola,
    parse_binance_klines,
    parse_binance_ticker,
    parse_coingecko_price,
    parse_er_api_pkr,
    parse_gold_api,
    parse_kraken_btc,
    parse_psx_company_html,
    parse_psx_indices_html,
    parse_psxterminal_klines,
    parse_stockanalysis_history,
    parse_yahoo_chart,
    validate_quote,
    xau_usd_to_pkr_per_gram,
)
from app.news import build_portfolio_news_brief, parse_rss_xml
from app.settings_model import PortfolioSettings, assert_no_secret_material
from app.watchdog import evaluate_system_health


def _make_history(peak: float, current: float, days: int = 90) -> list[dict[str, Any]]:
    now = datetime.now(timezone.utc)
    pts = []
    for i in range(days - 1, 0, -1):
        d = (now - timedelta(days=i)).strftime("%Y-%m-%d")
        val = peak if i == 30 else round(peak * 0.94, 2)
        pts.append({"date": d, "close": val})
    pts.append({"date": now.strftime("%Y-%m-%d"), "close": current})
    return pts


def test_default_and_custom_80_20_deposit_split(tmp_path: Path) -> None:
    db = PortfolioDB(str(tmp_path))
    settings = db.get_settings()
    alloc = compute_allocation(
        settings,
        {"psx_dividend": 350000, "psx_growth": 250000, "gold": 200000, "btc": 200000},
        dip_reserve_pkr=50000,
    )
    plan = compute_deposit_plan(settings, 100000, "monthly", alloc, [], 0.0, 50000.0, 278.0)
    by_id = {a["sleeve_id"]: a["amount_pkr"] for a in plan["allocations"]}
    assert by_id == {"psx_dividend": 28000.0, "psx_growth": 20000.0, "gold": 16000.0, "btc": 16000.0}
    assert plan["dip_reserve_add_pkr"] == 20000.0
    assert sum(by_id.values()) + plan["dip_reserve_add_pkr"] == 100000.0

    # Custom user targets + odd PKR input must still conserve exact sum
    custom = settings.model_copy(deep=True)
    custom.dca_pct = 75.0
    custom.dip_reserve_pct = 25.0
    custom.sleeves[0].target_pct = 40.0
    custom.sleeves[1].target_pct = 30.0
    custom.sleeves[2].target_pct = 15.0
    custom.sleeves[3].target_pct = 15.0
    saved = db.save_settings(custom)
    plan2 = compute_deposit_plan(saved, 100003, "monthly", alloc, [], 0.0, 50000.0, 278.0)
    total2 = sum(a["amount_pkr"] for a in plan2["allocations"]) + plan2["dip_reserve_add_pkr"]
    assert total2 == 100003.0

    # Invalid totals (!= 100%) must fail validation cleanly
    bad = custom.model_dump()
    bad["sleeves"][0]["target_pct"] = 50.0
    with pytest.raises(ValueError):
        PortfolioSettings.model_validate(bad)


def test_rebalance_weighted_and_dividend_recycling(tmp_path: Path) -> None:
    db = PortfolioDB(str(tmp_path))
    settings = db.get_settings()
    # Gold severely underweight (0% vs 20% target)
    alloc = compute_allocation(
        settings,
        {"psx_dividend": 450000, "psx_growth": 350000, "gold": 0, "btc": 200000},
        dip_reserve_pkr=50000,
    )
    assert alloc["most_underweight_sleeve"]["id"] == "gold"

    std = compute_deposit_plan(settings, 100000, "monthly", alloc, [], 0.0, 50000.0, 278.0, rebalance_weighted=False)
    reb = compute_deposit_plan(settings, 100000, "monthly", alloc, [], 0.0, 50000.0, 278.0, rebalance_weighted=True)
    std_gold = next(a["amount_pkr"] for a in std["allocations"] if a["sleeve_id"] == "gold")
    reb_gold = next(a["amount_pkr"] for a in reb["allocations"] if a["sleeve_id"] == "gold")
    assert reb_gold > std_gold
    assert sum(a["amount_pkr"] for a in reb["allocations"]) + reb["dip_reserve_add_pkr"] == 100000.0

    rec = compute_dividend_recycling(settings, 25000, "MEBL", alloc)
    assert rec["recommended_sleeve_id"] == "gold"
    assert sum(a["amount_pkr"] for a in rec["plan"]["allocations"]) == 25000.0


def test_drift_reserve_cap_and_june_dec_review(tmp_path: Path) -> None:
    db = PortfolioDB(str(tmp_path))
    settings = db.get_settings()
    alloc = compute_allocation(
        settings,
        {"psx_dividend": 420000, "psx_growth": 250000, "gold": 200000, "btc": 130000},  # +7pp / -7pp drift
        dip_reserve_pkr=220000,  # 220k / 1220k = 18.03% > 15% cap
    )
    drifted_ids = {d["sleeve_id"] for d in alloc["drift_alerts"]}
    assert drifted_ids == {"psx_dividend", "btc"}
    assert alloc["dip_reserve_status"] == "cap_exceeded"
    assert alloc["dip_reserve_excess_pkr"] > 0

    june = datetime(2026, 6, 15, 10, 0, tzinfo=timezone.utc)
    plan_june = compute_deposit_plan(settings, 100000, "monthly", alloc, [], 0.01, 50000.0, 278.0, now=june)
    kinds = {w["kind"] for w in plan_june["warnings"]}
    assert "reserve_cap" in kinds
    assert "btc_withdraw" in kinds  # 0.01 * 50000 = $500 >= $400 threshold
    assert "rebalance_review" in kinds
    assert "drift" in kinds


def test_drawdown_tiers_cooldown_escalation_recovery_and_exdiv() -> None:
    settings = PortfolioSettings()
    settings.drawdown.ticker_overrides["MEBL"] = {"tier1_pct": 12.0, "tier2_pct": 22.0}
    now = datetime.now(timezone.utc)
    recent_ann = [{"symbol": "LUCK", "title": "CREDIT OF INTERIM CASH DIVIDEND", "published_at": (now - timedelta(days=2)).isoformat()}]

    quotes = {
        "KSE100": {"price": 880.0, "currency": "PTS", "high_52w": 1000.0},
        "MEBL": {"price": 890.0, "currency": "PKR", "high_52w": 1000.0},  # -11% < override 12%
        "LUCK": {"price": 780.0, "currency": "PKR", "high_52w": 1000.0},  # -22% Tier 2
        "BTC-USD": {"price": 80000.0, "currency": "USD", "high_52w": 100000.0},  # -20% Tier 1 BTC
        "GOLD-TOLA-PKR": {"price": 300000.0, "currency": "PKR", "high_52w": 380000.0},
    }
    histories = {
        "KSE100": _make_history(1000.0, 880.0),
        "MEBL": _make_history(1000.0, 890.0),
        "LUCK": _make_history(1000.0, 780.0),
        "BTC-USD": _make_history(100000.0, 80000.0),
        "GOLD-TOLA-PKR": _make_history(380000.0, 300000.0),
    }

    rows, alerts, states = evaluate_drawdowns(settings, quotes, histories, {}, recent_ann, now=now)
    by_sym = {r["symbol"]: r for r in rows}
    assert by_sym["KSE100"]["active_tier"] == 1
    assert by_sym["MEBL"]["active_tier"] == 0  # custom override 12%
    assert by_sym["LUCK"]["active_tier"] == 2
    assert "DIVIDEND" in by_sym["LUCK"]["ex_dividend_note"]
    assert by_sym["BTC-USD"]["active_tier"] == 1
    assert by_sym["GOLD-TOLA-PKR"]["enabled"] is False
    assert {a["symbol"] for a in alerts} == {"KSE100", "LUCK", "BTC-USD"}

    # Cooldown deduplication: re-running same prices does NOT re-fire
    state_map = {f"{s['symbol']}:{s['alert_type']}": s for s in states}
    _, alerts2, states2 = evaluate_drawdowns(settings, quotes, histories, state_map, recent_ann, now=now + timedelta(hours=2))
    assert alerts2 == []

    # Escalation KSE100 from Tier 1 -> Tier 2 fires immediately
    quotes["KSE100"]["price"] = 790.0
    histories["KSE100"][-1]["close"] = 790.0
    _, alerts3, states3 = evaluate_drawdowns(
        settings, quotes, histories, {f"{s['symbol']}:{s['alert_type']}": s for s in states2}, recent_ann, now=now + timedelta(hours=3)
    )
    assert len(alerts3) == 1 and alerts3[0]["symbol"] == "KSE100" and alerts3[0]["tier"] == 2

    # Recovery within 3% buffer resets state_tier -> 0
    quotes["KSE100"]["price"] = 985.0
    histories["KSE100"][-1]["close"] = 985.0
    rows4, alerts4, _ = evaluate_drawdowns(
        settings, quotes, histories, {f"{s['symbol']}:{s['alert_type']}": s for s in states3}, recent_ann, now=now + timedelta(days=5)
    )
    assert alerts4 == []
    assert next(r for r in rows4 if r["symbol"] == "KSE100")["state_tier"] == 0


def test_gold_sarafa_math_and_sanity_guards(tmp_path: Path) -> None:
    gram = xau_usd_to_pkr_per_gram(3731.42, 277.0, sarafa_premium_pct=2.0)
    tola = gram_to_tola(gram, 11.6638)
    expected_g = round((3731.42 * 277.0 / 31.1034768) * 1.02, 2)
    assert gram == expected_g
    assert tola == round(expected_g * 11.6638, 2)

    assert validate_quote(540.0, 535.0, "psx") == 540.0
    for bad in (0.0, -5.0, math.nan, math.inf):
        with pytest.raises(SanityError):
            validate_quote(bad, 535.0, "psx")
    with pytest.raises(SanityError):
        validate_quote(80.0, 540.0, "psx")  # -85% scraper glitch rejected

    # Watchdog consecutive failures -> high health alert -> recovery alert
    db = PortfolioDB(str(tmp_path))
    settings = db.get_settings()
    settings.schedule.health_failure_threshold = 2
    db.record_provider_failure("psx_stocks", "timeout")
    h1 = evaluate_system_health(db, settings)
    assert h1["new_alerts"] == []
    db.record_provider_failure("psx_stocks", "timeout again")
    h2 = evaluate_system_health(db, settings)
    assert len(h2["new_alerts"]) == 1 and h2["new_alerts"][0]["severity"] == "high"
    db.record_provider_success("psx_stocks", "dps.psx", 120)
    h3 = evaluate_system_health(db, settings)
    assert len(h3["new_alerts"]) == 1 and "Recovered" in h3["new_alerts"][0]["title"]


def test_zero_custody_and_secret_masking(tmp_path: Path) -> None:
    with pytest.raises(ValueError):
        assert_no_secret_material("abandon ability able about above absent absorb abstract absurd abuse access accident", "test")
    with pytest.raises(ValueError):
        assert_no_secret_material("xprv9s21ZrQH143K3QTDL4LXw2F7HEK3wJUD2nW2nRk4666x1234567890", "test")
    with pytest.raises(ValueError):
        assert_no_secret_material("5HueCGU8rMjxEXxiPuD5BDku4MkFqeZyd4dZ1jvhTVqvbTLvyTJ", "test")

    db = PortfolioDB(str(tmp_path))
    db.update_env_secrets({"TELEGRAM_BOT_TOKEN": "123456:ABCDefGhIjKlMnOpQrStUvWxYz", "TELEGRAM_CHAT_ID": "99887766"})
    s = db.get_settings()
    assert s.telegram.bot_token_configured is True
    assert s.telegram.bot_token_masked == "••••WxYz"
    assert s.telegram.chat_id_masked == "••••7766"
    assert "ABCDefGh" not in json.dumps(s.model_dump())


def test_parser_contracts_and_broken_fixtures() -> None:
    company_html = """
    <html><body>
      <div class="quote__close">Rs.539.54</div>
      <div class="change__percent">(-0.25%)</div>
      <div class="stats_item"><div class="stats_label">52-WEEK RANGE ^</div><div class="stats_value">410.00 — 605.00</div></div>
      <table><tr><td>Nov 17, 2026</td><td>INTERIM CASH DIVIDEND OF MEEZAN BANK</td><td><a href="/download/doc/123.pdf">PDF</a></td></tr></table>
    </body></html>
    """
    c = parse_psx_company_html(company_html, "mebl")
    assert c["price"] == 539.54
    assert c["low_52w"] == 410.0 and c["high_52w"] == 605.0
    assert len(c["announcements"]) == 1 and c["announcements"][0]["url"].endswith("/123.pdf")

    idx_html = "<table><tr><td>KSE100</td><td>170,756.10</td><td>169,849.22</td><td>170,407.69</td><td>-153.08</td><td>-0.09%</td></tr></table>"
    idx = parse_psx_indices_html(idx_html)
    assert idx["KSE100"]["price"] == 170407.69

    assert len(parse_stockanalysis_history({"data": [[1796688000000, 539.5]]})) == 1
    assert len(parse_psxterminal_klines({"data": [{"timestamp": 1796688000000, "close": 170407.69}]})) == 1
    assert parse_binance_ticker({"price": "47718.25"}) == 47718.25
    assert len(parse_binance_klines([[1796688000000, "47000", "48000", "46500", "47500", "100"]])) == 1
    assert parse_coingecko_price({"bitcoin": {"usd": 47680}}) == 47680.0
    assert parse_kraken_btc({"result": {"XXBTZUSD": {"c": ["47710.0", "1"]}}}) == 47710.0
    assert parse_gold_api({"price": 3731.42}) == 3731.42
    assert parse_er_api_pkr({"rates": {"PKR": 277.06}}) == 277.06
    yp, yh = parse_yahoo_chart({"chart": {"result": [{"meta": {"regularMarketPrice": 3725.0}, "timestamp": [1796688000], "indicators": {"quote": [{"close": [3725.0]}]}}]}})
    assert yp == 3725.0 and len(yh) == 1

    rss = "<rss><channel><item><title>PSX KSE-100 climbs on bank dividend</title><link>https://example.com/1</link><pubDate>Sat, 12 Dec 2026 10:00:00 GMT</pubDate></item></channel></rss>"
    n = parse_rss_xml(rss, "Business Recorder", "Pakistan Markets", ["MEBL"])
    assert len(n) == 1 and n[0]["symbol"] == "KSE100"

    # Mutated / broken payloads must raise clean parse errors instead of returning 0
    for fn, bad_arg in [
        (lambda x: parse_psx_company_html(x, "MEBL"), "<html><body>broken</body></html>"),
        (parse_psx_indices_html, "<html></html>"),
        (parse_binance_ticker, {}),
        (parse_coingecko_price, {"bitcoin": {"usd": 0}}),
    ]:
        with pytest.raises(ValueError):
            fn(bad_arg)


def test_fastapi_routes_and_custom_provider(tmp_path: Path) -> None:
    db = PortfolioDB(str(tmp_path))
    db.upsert_latest_quote("MEBL", "psx", 539.54, "PKR", "dps.psx")
    db.upsert_history_points("KSE100", "index", [{"date": "2026-12-10", "close": 170000.0}], "psxterminal")
    app = create_app(db=db, enable_scheduler=False)
    client = TestClient(app)

    assert client.get("/health").status_code == 200
    ov = client.get("/api/overview").json()
    assert ov["allocation"]["net_worth_pkr"] == 0.0

    r_log = client.post("/api/actions/log", json={"action_type": "buy", "sleeve_id": "psx_dividend", "amount_pkr": 50000, "symbol": "MEBL"})
    assert r_log.status_code == 200

    plan = client.post("/api/plan", json={"amount_pkr": 100000, "mode": "monthly"}).json()
    assert plan["invest_pool_pkr"] == 80000.0 and plan["dip_reserve_add_pkr"] == 20000.0

    q = client.get("/api/market/latest/PSX:MEBL").json()
    assert q["symbol"] == "MEBL" and q["price"] == 539.54
    h = client.get("/api/market/history/KSE100").json()
    assert h == [{"date": "2026-12-10", "close": 170000.0}]

    news_res = client.get("/api/news").json()
    assert "brief" in news_res and "items" in news_res


def test_multi_crypto_watchlist_and_drawdown(tmp_path: Path) -> None:
    db = PortfolioDB(str(tmp_path))
    s = db.get_settings()
    s.watchlist.crypto_tickers = ["BTC", "ETH-USD", "sol", "BTC"]
    saved = db.save_settings(s)
    assert saved.watchlist.crypto_tickers == ["BTC", "ETH", "SOL"]

    db.upsert_latest_quote("ETH-USD", "btc", 2100.0, "USD", "binance")
    db.upsert_latest_quote("ETH-PKR", "btc", 580000.0, "PKR", "derived")
    db.upsert_history_points("ETH-USD", "btc", _make_history(3000.0, 2100.0), "binance")

    quotes = db.get_all_latest_quotes()
    histories = {"ETH-USD": db.get_history("ETH-USD", 120)}
    rows, alerts, _ = evaluate_drawdowns(saved, quotes, histories, {}, [])
    eth_row = next(r for r in rows if r["symbol"] == "ETH-USD")
    assert eth_row["active_tier"] == 2  # -30% drop triggers Tier 2
    assert any(a["symbol"] == "ETH-USD" for a in alerts)

    app = create_app(db=db, enable_scheduler=False)
    client = TestClient(app)
    r_eth = client.get("/api/market/latest/ETH-USD")
    assert r_eth.status_code == 200 and r_eth.json()["price"] == 2100.0
