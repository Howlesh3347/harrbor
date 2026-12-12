"""Live PSX Announcements + Pakistan/Gold/Bitcoin News & Summary/Suggestion Engine."""

from __future__ import annotations

import re
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from typing import Any, Dict, List, Optional

import httpx

from .db import PortfolioDB, utc_now_iso
from .market_data import HTTP_HEADERS
from .settings_model import PortfolioSettings

RSS_SOURCES = [
    ("Business Recorder", "https://www.brecorder.com/feeds/latest-news", "Pakistan Markets"),
    ("Dawn Business", "https://www.dawn.com/feeds/business", "Pakistan Markets"),
    (
        "Google News PSX",
        "https://news.google.com/rss/search?q=PSX+OR+KSE-100+Pakistan&hl=en-PK&gl=PK&ceid=PK:en",
        "Pakistan Markets",
    ),
    (
        "Google News Gold/PKR",
        "https://news.google.com/rss/search?q=gold+price+tola+Pakistan+OR+SBP+policy+rate&hl=en-PK&gl=PK&ceid=PK:en",
        "Gold & FX",
    ),
    ("Cointelegraph", "https://cointelegraph.com/rss", "Bitcoin"),
]

_POS_WORDS = ("dividend", "profit", "surge", "rally", "growth", "cut rate", "rate cut", "approval", "record high", "etf inflow", "upgraded", "bonus")
_CAUT_WORDS = ("loss", "decline", "drop", "slump", "fall", "inflation", "imf", "tax", "halt", "suspend", "crackdown", "downgrade", "crash", "selling")


def _clean_html(text: str) -> str:
    txt = re.sub(r"<[^>]+>", " ", text or "")
    return re.sub(r"\s+", " ", txt).strip()


def _parse_pubdate(raw: str) -> str:
    if not raw:
        return utc_now_iso()
    try:
        dt = parsedate_to_datetime(raw)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc).replace(microsecond=0).isoformat()
    except Exception:
        return utc_now_iso()


def classify_news_item(
    title: str,
    summary: str,
    default_category: str,
    tracked_tickers: List[str],
    symbol_hint: str = "",
) -> Dict[str, Any]:
    blob = f"{title} {summary}".upper()
    matched_sym = symbol_hint.upper()
    if not matched_sym:
        for t in tracked_tickers:
            if re.search(rf"\b{re.escape(t.upper())}\b", blob):
                matched_sym = t.upper()
                break
        if not matched_sym and any(k in blob for k in ("KSE-100", "KSE100", "PSX")):
            matched_sym = "KSE100"
        elif not matched_sym and any(k in blob for k in ("BITCOIN", "BTC")):
            matched_sym = "BTC-USD"
        elif not matched_sym and any(k in blob for k in ("ETHEREUM", "ETH")):
            matched_sym = "ETH-USD"
        elif not matched_sym and any(k in blob for k in ("SOLANA", "SOL")):
            matched_sym = "SOL-USD"
        elif not matched_sym and any(k in blob for k in ("RIPPLE", "XRP", "BINANCE COIN", "BNB", "CARDANO", "ADA")):
            matched_sym = "CRYPTO"
        elif not matched_sym and any(k in blob for k in ("GOLD", "TOLA", "XAU", "BULLION")):
            matched_sym = "GOLD"

    low = f"{title} {summary}".lower()
    category = default_category
    if "dividend" in low or "book closure" in low or "payout" in low:
        category = "PSX Announcements" if symbol_hint else category
    elif symbol_hint:
        category = "PSX Announcements"
    elif any(k in low for k in ("gold", "tola", "sarafa", "bullion", "rupee", "sbp", "interest rate", "policy rate")):
        category = "Gold & FX" if "gold" in low or "tola" in low else default_category
    elif any(k in low for k in ("bitcoin", "btc", "crypto", "etf")):
        category = "Bitcoin"

    pos_hits = sum(1 for w in _POS_WORDS if w in low)
    caut_hits = sum(1 for w in _CAUT_WORDS if w in low)
    sentiment = "Positive" if pos_hits > caut_hits else ("Caution" if caut_hits > pos_hits else "Neutral")
    if "dividend" in low or "financial results" in low or "material information" in low:
        sentiment = "Actionable"
    score = pos_hits - caut_hits + (2 if matched_sym in tracked_tickers else 0) + (2 if symbol_hint else 0)
    return {"symbol": matched_sym, "category": category, "sentiment": sentiment, "impact_score": score}


def parse_rss_xml(xml_text: str, source_name: str, default_category: str, tracked_tickers: List[str]) -> List[Dict[str, Any]]:
    root = ET.fromstring(xml_text)
    items: List[Dict[str, Any]] = []
    for item in root.findall(".//item")[:20]:
        title = _clean_html(item.findtext("title") or "")
        link = (item.findtext("link") or "").strip()
        desc = _clean_html(item.findtext("description") or "")[:240]
        pub = _parse_pubdate(item.findtext("pubDate") or "")
        if not title:
            continue
        # Relevance filter for broad Business Recorder / Dawn feeds so we surface market/PSX/FX/Gold/macro items
        if source_name in ("Business Recorder", "Dawn Business"):
            blob = f"{title} {desc}".lower()
            keywords = ["psx", "kse", "stock", "share", "dividend", "sbp", "policy rate", "gold", "rupee", "dollar", "imf", "inflation", "bitcoin", "bank", "cement", "fertilizer", "oil", "gas", "market"] + [t.lower() for t in tracked_tickers]
            if not any(k in blob for k in keywords):
                continue
        meta = classify_news_item(title, desc, default_category, tracked_tickers)
        items.append(
            {
                "source": source_name,
                "symbol": meta["symbol"],
                "category": meta["category"],
                "title": title,
                "url": link,
                "published_at": pub,
                "sentiment": meta["sentiment"],
                "impact_score": meta["impact_score"],
                "summary": desc,
            }
        )
    return items


def build_portfolio_news_brief(
    settings: PortfolioSettings,
    news_items: List[Dict[str, Any]],
    allocation: Dict[str, Any],
    drawdown_rows: List[Dict[str, Any]],
) -> Dict[str, Any]:
    """Generate deterministic, portfolio-aware news brief & rule-based suggestions."""
    tracked = set(t.upper() for t in settings.watchlist.psx_tickers + settings.watchlist.benchmarks)
    psx_actions = [n for n in news_items if n.get("category") == "PSX Announcements"]
    div_notices = [n for n in psx_actions if "dividend" in (n.get("title") or "").lower() or "payout" in (n.get("title") or "").lower()]
    active_dips = [d for d in drawdown_rows if d.get("active_tier", 0) > 0]
    most_uw = allocation.get("most_underweight_sleeve")

    bullets: List[str] = []
    suggestions: List[Dict[str, Any]] = []

    if div_notices:
        top_syms = ", ".join(dict.fromkeys(d.get("symbol", "") for d in div_notices[:4] if d.get("symbol")))
        uw_name = most_uw["name"] if most_uw else "your most underweight sleeve"
        bullets.append(f"Official PSX dividend/payout filings spotted for: {top_syms}.")
        suggestions.append(
            {
                "severity": "action",
                "title": f"Dividend Filing Alert ({top_syms})",
                "detail": f"When cash credits arrive, use Dividend mode in Action Planner to route proceeds into {uw_name}.",
            }
        )
    elif psx_actions:
        bullets.append(f"Tracking {len(psx_actions)} official PSX company notices across {', '.join(sorted(tracked))}.")

    if active_dips:
        dip_txt = ", ".join(f"{d['symbol']} (-{d['drawdown_pct']:.1f}%)" for d in active_dips[:4])
        caut_headlines = [n for n in news_items if n.get("sentiment") == "Caution"][:2]
        headline_note = f" Headline context: \"{caut_headlines[0]['title'][:90]}\"." if caut_headlines else ""
        bullets.append(f"Active dip triggers alongside market news: {dip_txt}.{headline_note}")
        suggestions.append(
            {
                "severity": "high",
                "title": f"Review Dip Deployment ({dip_txt})",
                "detail": "Cross-check whether the drop comes from broad macro sentiment (valid dip-reserve deployment) or an ex-dividend/company-specific filing below.",
            }
        )

    macro_items = [n for n in news_items if any(k in (n.get("title") or "").lower() for k in ("sbp", "policy rate", "interest rate", "imf", "rupee"))]
    if macro_items:
        bullets.append(f"Macro / SBP watch: \"{macro_items[0]['title'][:110]}\".")

    btc_items = [n for n in news_items if n.get("category") == "Bitcoin"]
    if btc_items:
        bullets.append(f"Bitcoin feed: \"{btc_items[0]['title'][:110]}\".")

    if not bullets:
        bullets.append("No urgent portfolio-specific announcements detected in the latest refresh.")

    if not suggestions and most_uw and allocation.get("invested_total_pkr", 0) > 0:
        suggestions.append(
            {
                "severity": "info",
                "title": f"Steady DCA Focus: {most_uw['name']}",
                "detail": f"Currently the furthest below target ({most_uw['drift_pct']:+.1f} pp). Stick to scheduled monthly allocation.",
            }
        )

    return {
        "generated_at": utc_now_iso(),
        "mode": "llm_enhanced" if settings.news.llm_enabled and settings.news.llm_key_configured else "deterministic",
        "headline": f"Monitoring {len(news_items)} market items across PSX notices, Pakistan macro, Gold/FX, and Bitcoin",
        "bullets": bullets,
        "suggestions": suggestions,
        "disclaimer": "Rule-based brief from public PSX filings and news RSS feeds — verify before executing trades.",
    }


def maybe_enhance_brief_with_llm(brief: Dict[str, Any], news_items: List[Dict[str, Any]], settings: PortfolioSettings, api_key: str) -> Dict[str, Any]:
    """Optional user-configured LLM prose polish; strictly falls back to deterministic brief on error."""
    if not (settings.news.llm_enabled and api_key and settings.news.llm_provider != "none"):
        return brief
    top_titles = "\n".join(f"- [{n.get('category')}] {n.get('symbol')}: {n.get('title')}" for n in news_items[:12])
    prompt = (
        "Summarize these portfolio-relevant financial headlines in 3 crisp, non-advisory bullet points "
        "covering PSX, macro/PKR, Gold, and Bitcoin:\n" + top_titles
    )
    try:
        with httpx.Client(timeout=15.0) as client:
            if settings.news.llm_provider == "openai_compatible":
                base = (settings.news.llm_base_url or "https://api.openai.com/v1").rstrip("/")
                model = settings.news.llm_model or "gpt-4o-mini"
                r = client.post(
                    f"{base}/chat/completions",
                    headers={"Authorization": f"Bearer {api_key}"},
                    json={"model": model, "messages": [{"role": "user", "content": prompt}], "max_tokens": 220},
                )
                r.raise_for_status()
                txt = r.json()["choices"][0]["message"]["content"].strip()
                brief["ai_summary"] = txt
            elif settings.news.llm_provider == "gemini":
                model = settings.news.llm_model or "gemini-2.5-flash"
                r = client.post(
                    f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={api_key}",
                    json={"contents": [{"parts": [{"text": prompt}]}]},
                )
                r.raise_for_status()
                txt = r.json()["candidates"][0]["content"]["parts"][0]["text"].strip()
                brief["ai_summary"] = txt
    except Exception:
        brief["mode"] = "deterministic_fallback"
    return brief


def refresh_all_news(db: PortfolioDB, settings: PortfolioSettings, psx_announcements: Optional[List[Dict[str, Any]]] = None) -> List[Dict[str, Any]]:
    tracked = list(dict.fromkeys([t.upper() for t in settings.watchlist.psx_tickers + settings.watchlist.benchmarks]))
    collected: List[Dict[str, Any]] = []

    for ann in psx_announcements or []:
        meta = classify_news_item(ann.get("title", ""), "", "PSX Announcements", tracked, symbol_hint=ann.get("symbol", ""))
        collected.append(
            {
                "source": "PSX DPS Official",
                "symbol": ann.get("symbol", "").upper(),
                "category": "PSX Announcements",
                "title": ann.get("title", ""),
                "url": ann.get("url", ""),
                "published_at": ann.get("published_at", utc_now_iso()),
                "sentiment": meta["sentiment"],
                "impact_score": meta["impact_score"],
                "summary": f"Official exchange filing ({ann.get('date_raw', '')})",
            }
        )

    ok_feeds = 0
    last_err = ""
    with httpx.Client(headers=HTTP_HEADERS, timeout=12.0, follow_redirects=True) as client:
        for src_name, url, default_cat in RSS_SOURCES:
            try:
                r = client.get(url)
                r.raise_for_status()
                collected.extend(parse_rss_xml(r.text, src_name, default_cat, tracked))
                ok_feeds += 1
            except Exception as e:
                last_err = f"{src_name}: {e}"

    if ok_feeds > 0:
        db.record_provider_success("news_rss", f"{ok_feeds}/{len(RSS_SOURCES)} feeds", 0)
    else:
        db.record_provider_failure("news_rss", last_err or "All RSS feeds failed")

    db.upsert_news_items(collected)
    return db.get_news_items(limit=60)
