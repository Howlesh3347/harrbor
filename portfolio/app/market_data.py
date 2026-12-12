"""Resilient market data adapters, parsers, sanity guards, and Gold/PKR conversion.

Primary + fallback sources verified against live VPS endpoints:
- PSX stocks: dps.psx.com.pk/company/{SYM} (live + 52w + announcements) -> stockanalysis history JSON (fallback) -> cache
- PSX indices (KSE100): dps.psx.com.pk/indices -> psxterminal.com/api/klines/KSE100/1d
- Bitcoin: Binance REST -> CoinGecko -> Kraken
- Gold (XAU/USD) & USD/PKR: gold-api.com + open.er-api.com -> Yahoo Finance GC=F + PKR=X
"""

from __future__ import annotations

import math
import re
import time
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

import httpx
from bs4 import BeautifulSoup

from .db import PortfolioDB, utc_now_iso
from .settings_model import PortfolioSettings

TROY_OUNCE_GRAMS = 31.1034768
COINGECKO_IDS = {
    "BTC": "bitcoin", "ETH": "ethereum", "SOL": "solana", "BNB": "binancecoin",
    "XRP": "ripple", "ADA": "cardano", "DOGE": "dogecoin", "LINK": "chainlink",
    "AVAX": "avalanche-2", "TON": "the-open-network", "SUI": "sui", "LTC": "litecoin",
    "DOT": "polkadot", "POL": "polygon-ecosystem-token", "MATIC": "matic-network",
    "UNI": "uniswap", "ATOM": "cosmos", "NEAR": "near", "TRX": "tron", "ARB": "arbitrum",
}
HTTP_HEADERS = {
    "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
    "Accept": "application/json, text/html, */*; q=0.8",
}


class SanityError(ValueError):
    """Raised when an upstream price fails sanity checks (zero/NaN/glitch spike)."""


def _to_float(val: Any) -> Optional[float]:
    if val is None:
        return None
    if isinstance(val, (int, float)):
        f = float(val)
        return f if math.isfinite(f) else None
    s = re.sub(r"[^0-9.\-]", "", str(val).replace("Rs.", "").replace(",", "").strip())
    if not s or s in ("-", "."):
        return None
    try:
        f = float(s)
        return f if math.isfinite(f) else None
    except ValueError:
        return None


def validate_quote(
    price: Optional[float],
    prev_price: Optional[float],
    asset_class: str,
) -> float:
    """Reject <=0, NaN, inf, or impossible single-tick parser glitches."""
    if price is None or not isinstance(price, (int, float)) or not math.isfinite(price) or price <= 0:
        raise SanityError(f"Invalid non-positive price: {price!r}")
    if prev_price and prev_price > 0:
        pct_move = abs(price - prev_price) / prev_price * 100.0
        max_jump = {
            "psx": 30.0,     # PSX daily circuit breakers are ~7.5%-10%; >30% in one poll is a glitch unless split/override
            "index": 35.0,
            "gold": 40.0,
            "fx": 35.0,
            "btc": 60.0,
        }.get(asset_class, 50.0)
        if pct_move > max_jump:
            raise SanityError(
                f"Sanity jump rejected for {asset_class}: {prev_price} -> {price} ({pct_move:.1f}% > {max_jump:.0f}%)"
            )
    return float(price)


def xau_usd_to_pkr_per_gram(
    xau_usd: float,
    usd_pkr: float,
    sarafa_premium_pct: float = 0.0,
) -> float:
    base_gram = (float(xau_usd) * float(usd_pkr)) / TROY_OUNCE_GRAMS
    return round(base_gram * (1.0 + float(sarafa_premium_pct) / 100.0), 2)


def gram_to_tola(pkr_per_gram: float, grams_per_tola: float = 11.6638) -> float:
    return round(float(pkr_per_gram) * float(grams_per_tola), 2)


# --- Pure Parsers (independently contract-tested with fixtures) ---

def parse_psx_company_html(html: str, symbol: str) -> Dict[str, Any]:
    soup = BeautifulSoup(html, "html.parser")
    close_el = soup.select_one(".quote__close")
    price = _to_float(close_el.get_text(" ", strip=True) if close_el else None)
    if price is None or price <= 0:
        raise ValueError(f"Could not find quote__close for {symbol}")

    change_pct = None
    pct_el = soup.select_one(".change__percent")
    if pct_el:
        change_pct = _to_float(pct_el.get_text(" ", strip=True))

    stats: Dict[str, str] = {}
    for item in soup.select(".stats_item"):
        lbl = item.select_one(".stats_label")
        val = item.select_one(".stats_value")
        if lbl and val:
            stats[lbl.get_text(" ", strip=True).upper()] = val.get_text(" ", strip=True)

    high_52w = None
    low_52w = None
    for k, v in stats.items():
        if "52-WEEK" in k or "52 WEEK" in k:
            nums = [_to_float(p) for p in re.split(r"[—\-–to]+", v)]
            nums = [n for n in nums if n and n > 0]
            if len(nums) >= 2:
                low_52w, high_52w = min(nums), max(nums)
            break

    # Extract official company announcements table rows cleanly
    announcements: List[Dict[str, str]] = []
    for tr in soup.select("table tr"):
        tds = tr.find_all("td")
        if len(tds) >= 2:
            date_txt = tds[0].get_text(" ", strip=True)
            title_txt = tds[1].get_text(" ", strip=True)
            # Match PSX date formats like "Nov 17, 2026"
            if re.match(r"^[A-Z][a-z]{2}\s+\d{1,2},\s+\d{4}$", date_txt) and len(title_txt) > 8:
                doc_url = ""
                if len(tds) >= 3:
                    a = tds[2].find("a", href=True)
                    if a:
                        href = a["href"].strip()
                        doc_url = href if href.startswith("http") else ("https://dps.psx.com.pk" + href)
                announcements.append(
                    {
                        "symbol": symbol.upper(),
                        "date_raw": date_txt,
                        "published_at": _parse_psx_date(date_txt),
                        "title": title_txt,
                        "url": doc_url or f"https://dps.psx.com.pk/company/{symbol.upper()}",
                    }
                )

    return {
        "symbol": symbol.upper(),
        "price": price,
        "currency": "PKR",
        "high_52w": high_52w,
        "low_52w": low_52w,
        "change_pct": change_pct,
        "announcements": announcements,
    }


def _parse_psx_date(date_raw: str) -> str:
    try:
        dt = datetime.strptime(date_raw.strip(), "%b %d, %Y").replace(tzinfo=timezone.utc)
        return dt.isoformat()
    except ValueError:
        return utc_now_iso()


def parse_psx_indices_html(html: str) -> Dict[str, Dict[str, Any]]:
    soup = BeautifulSoup(html, "html.parser")
    out: Dict[str, Dict[str, Any]] = {}
    for tr in soup.select("table tr"):
        tds = tr.find_all("td")
        if len(tds) < 4:
            continue
        code = tds[0].get_text(" ", strip=True).upper()
        if not re.match(r"^[A-Z0-9]{3,16}$", code):
            continue
        vals = [_to_float(td.get_text(" ", strip=True)) for td in tds[1:]]
        # Typical columns on /indices: [HIGH, LOW, CURRENT, CHANGE, %CHANGE]
        if len(vals) >= 3 and vals[2] and vals[2] > 0:
            out[code] = {
                "symbol": code,
                "high": vals[0],
                "low": vals[1],
                "price": vals[2],
                "change_pct": vals[4] if len(vals) >= 5 else None,
                "currency": "PTS",
            }
    if not out:
        raise ValueError("No PSX indices parsed from HTML")
    return out


def parse_stockanalysis_history(payload: Any) -> List[Dict[str, Any]]:
    rows = payload.get("data") if isinstance(payload, dict) else None
    if not isinstance(rows, list) or not rows:
        raise ValueError("Invalid StockAnalysis history payload")
    out: List[Dict[str, Any]] = []
    for item in rows:
        if not isinstance(item, (list, tuple)) or len(item) < 2:
            continue
        ts_ms = float(item[0])
        close = _to_float(item[1])
        if close and close > 0:
            dt = datetime.fromtimestamp(ts_ms / 1000.0, tz=timezone.utc).strftime("%Y-%m-%d")
            out.append({"date": dt, "close": close})
    if not out:
        raise ValueError("No valid StockAnalysis history rows")
    return out


def parse_psxterminal_klines(payload: Any) -> List[Dict[str, Any]]:
    rows = payload.get("data") if isinstance(payload, dict) else None
    if not isinstance(rows, list) or not rows:
        raise ValueError("Invalid PSX Terminal klines payload")
    out: List[Dict[str, Any]] = []
    for r in rows:
        close = _to_float(r.get("close")) if isinstance(r, dict) else None
        ts_ms = r.get("timestamp") if isinstance(r, dict) else None
        if close and close > 0 and ts_ms:
            dt = datetime.fromtimestamp(float(ts_ms) / 1000.0, tz=timezone.utc).strftime("%Y-%m-%d")
            out.append(
                {
                    "date": dt,
                    "open": _to_float(r.get("open")),
                    "high": _to_float(r.get("high")),
                    "low": _to_float(r.get("low")),
                    "close": close,
                    "volume": _to_float(r.get("volume")),
                }
            )
    if not out:
        raise ValueError("No valid PSX Terminal klines")
    return out


def parse_binance_ticker(payload: Any) -> float:
    p = _to_float(payload.get("price") if isinstance(payload, dict) else None)
    if not p or p <= 0:
        raise ValueError("Invalid Binance ticker payload")
    return p


def parse_binance_klines(payload: Any) -> List[Dict[str, Any]]:
    if not isinstance(payload, list) or not payload:
        raise ValueError("Invalid Binance klines payload")
    out: List[Dict[str, Any]] = []
    for row in payload:
        if not isinstance(row, list) or len(row) < 6:
            continue
        ts_ms = float(row[0])
        close = _to_float(row[4])
        if close and close > 0:
            out.append(
                {
                    "date": datetime.fromtimestamp(ts_ms / 1000.0, tz=timezone.utc).strftime("%Y-%m-%d"),
                    "open": _to_float(row[1]),
                    "high": _to_float(row[2]),
                    "low": _to_float(row[3]),
                    "close": close,
                    "volume": _to_float(row[5]),
                }
            )
    if not out:
        raise ValueError("Empty Binance klines")
    return out


def parse_coingecko_price(payload: Any, coin_id: str = "bitcoin") -> float:
    p = _to_float((payload or {}).get(coin_id, {}).get("usd") if isinstance(payload, dict) else None)
    if not p or p <= 0:
        raise ValueError(f"Invalid CoinGecko payload for {coin_id}")
    return p


def parse_kraken_btc(payload: Any) -> float:
    res = (payload or {}).get("result") if isinstance(payload, dict) else None
    if not isinstance(res, dict) or not res:
        raise ValueError("Invalid Kraken payload")
    pair = next(iter(res.values()))
    p = _to_float((pair or {}).get("c", [None])[0])
    if not p or p <= 0:
        raise ValueError("Invalid Kraken BTC price")
    return p


def parse_gold_api(payload: Any) -> float:
    p = _to_float(payload.get("price") if isinstance(payload, dict) else None)
    if not p or p <= 0:
        raise ValueError("Invalid Gold API payload")
    return p


def parse_er_api_pkr(payload: Any) -> float:
    rates = (payload or {}).get("rates") if isinstance(payload, dict) else None
    p = _to_float((rates or {}).get("PKR"))
    if not p or p <= 0:
        raise ValueError("Invalid ER-API USD/PKR payload")
    return p


def parse_yahoo_chart(payload: Any) -> Tuple[Optional[float], List[Dict[str, Any]]]:
    res_list = ((payload or {}).get("chart") or {}).get("result") if isinstance(payload, dict) else None
    if not isinstance(res_list, list) or not res_list:
        raise ValueError("Invalid Yahoo chart payload")
    res = res_list[0]
    meta_price = _to_float((res.get("meta") or {}).get("regularMarketPrice"))
    timestamps = res.get("timestamp") or []
    quote = ((res.get("indicators") or {}).get("quote") or [{}])[0]
    closes = quote.get("close") or []
    highs = quote.get("high") or []
    lows = quote.get("low") or []
    hist: List[Dict[str, Any]] = []
    for i, ts in enumerate(timestamps):
        if i >= len(closes):
            break
        c = _to_float(closes[i])
        if c and c > 0:
            hist.append(
                {
                    "date": datetime.fromtimestamp(float(ts), tz=timezone.utc).strftime("%Y-%m-%d"),
                    "close": c,
                    "high": _to_float(highs[i]) if i < len(highs) else None,
                    "low": _to_float(lows[i]) if i < len(lows) else None,
                }
            )
    if meta_price is None and hist:
        meta_price = hist[-1]["close"]
    if not meta_price or meta_price <= 0:
        raise ValueError("No valid price in Yahoo chart")
    return meta_price, hist


# --- Live Market Service ---

class MarketDataService:
    def __init__(self, db: PortfolioDB, timeout_s: float = 12.0) -> None:
        self.db = db
        self.timeout_s = timeout_s
        self.recent_announcements: List[Dict[str, Any]] = []

    def _client(self) -> httpx.Client:
        return httpx.Client(headers=HTTP_HEADERS, timeout=self.timeout_s, follow_redirects=True)

    def _safe_store_quote(
        self,
        symbol: str,
        asset_class: str,
        price: float,
        currency: str,
        source: str,
        provider_key: str,
        latency_ms: int,
        high_52w: Optional[float] = None,
        low_52w: Optional[float] = None,
        change_pct: Optional[float] = None,
    ) -> float:
        prev = self.db.get_latest_quote(symbol)
        prev_price = prev["price"] if prev else None
        checked = validate_quote(price, prev_price, asset_class)
        self.db.upsert_latest_quote(
            symbol=symbol,
            asset_class=asset_class,
            price=checked,
            currency=currency,
            source=source,
            high_52w=high_52w,
            low_52w=low_52w,
            change_pct=change_pct,
            is_stale=False,
        )
        # Also record today's point locally so independent rolling history grows over time
        today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
        self.db.upsert_history_points(symbol, asset_class, [{"date": today, "close": checked}], source)
        self.db.record_provider_success(provider_key, source, latency_ms)
        return checked

    def refresh_fx_and_gold(self, client: httpx.Client, settings: PortfolioSettings) -> Tuple[Optional[float], Optional[float]]:
        usd_pkr: Optional[float] = None
        xau_usd: Optional[float] = None

        # 1) USD/PKR
        t0 = time.monotonic()
        try:
            r = client.get("https://open.er-api.com/v6/latest/USD")
            r.raise_for_status()
            rate = parse_er_api_pkr(r.json())
            usd_pkr = self._safe_store_quote("USD-PKR", "fx", rate, "PKR", "open.er-api", "fx_pkr", int((time.monotonic() - t0) * 1000))
        except Exception as e1:
            try:
                r2 = client.get("https://query1.finance.yahoo.com/v8/finance/chart/PKR=X?range=6mo&interval=1d")
                r2.raise_for_status()
                rate, fx_hist = parse_yahoo_chart(r2.json())
                usd_pkr = self._safe_store_quote("USD-PKR", "fx", rate, "PKR", "yahoo-fallback", "fx_pkr", int((time.monotonic() - t0) * 1000))
                self.db.upsert_history_points("USD-PKR", "fx", fx_hist, "yahoo")
            except Exception as e2:
                self.db.record_provider_failure("fx_pkr", f"{e1}; fallback: {e2}")
                self.db.mark_quote_stale("USD-PKR")
                cached = self.db.get_latest_quote("USD-PKR")
                usd_pkr = cached["price"] if cached else None

        # Ensure FX 6mo history is populated when empty
        fx_hist_map: Dict[str, float] = {h["date"]: h["close"] for h in self.db.get_history("USD-PKR", 180)}
        if len(fx_hist_map) < 30:
            try:
                r = client.get("https://query1.finance.yahoo.com/v8/finance/chart/PKR=X?range=6mo&interval=1d")
                if r.status_code == 200:
                    _, fx_hist = parse_yahoo_chart(r.json())
                    self.db.upsert_history_points("USD-PKR", "fx", fx_hist, "yahoo")
                    fx_hist_map = {h["date"]: h["close"] for h in self.db.get_history("USD-PKR", 180)}
            except Exception:
                pass

        # 2) XAU/USD Gold
        t0 = time.monotonic()
        gold_hist: List[Dict[str, Any]] = []
        try:
            r = client.get("https://api.gold-api.com/price/XAU")
            r.raise_for_status()
            spot = parse_gold_api(r.json())
            xau_usd = self._safe_store_quote("XAU-USD", "gold", spot, "USD", "gold-api", "gold_xau", int((time.monotonic() - t0) * 1000))
        except Exception as e1:
            try:
                r2 = client.get("https://query1.finance.yahoo.com/v8/finance/chart/GC=F?range=6mo&interval=1d")
                r2.raise_for_status()
                spot, gold_hist = parse_yahoo_chart(r2.json())
                xau_usd = self._safe_store_quote("XAU-USD", "gold", spot, "USD", "yahoo-fallback", "gold_xau", int((time.monotonic() - t0) * 1000))
            except Exception as e2:
                self.db.record_provider_failure("gold_xau", f"{e1}; fallback: {e2}")
                self.db.mark_quote_stale("XAU-USD")
                cached = self.db.get_latest_quote("XAU-USD")
                xau_usd = cached["price"] if cached else None

        if len(self.db.get_history("GOLD-TOLA-PKR", 180)) < 30 and not gold_hist:
            try:
                r = client.get("https://query1.finance.yahoo.com/v8/finance/chart/GC=F?range=6mo&interval=1d")
                if r.status_code == 200:
                    _, gold_hist = parse_yahoo_chart(r.json())
            except Exception:
                pass

        if gold_hist and fx_hist_map:
            last_fx = usd_pkr or sorted(fx_hist_map.items())[-1][1]
            gram_rows, tola_rows = [], []
            prem = settings.gold_config.sarafa_premium_pct
            gpt = settings.gold_config.grams_per_tola
            for pt in gold_hist:
                fx = fx_hist_map.get(pt["date"], last_fx)
                if fx and fx > 0:
                    g = xau_usd_to_pkr_per_gram(pt["close"], fx, prem)
                    t = gram_to_tola(g, gpt)
                    gram_rows.append({"date": pt["date"], "close": g})
                    tola_rows.append({"date": pt["date"], "close": t})
            self.db.upsert_history_points("GOLD-GRAM-PKR", "gold", gram_rows, "yahoo-derived")
            self.db.upsert_history_points("GOLD-TOLA-PKR", "gold", tola_rows, "yahoo-derived")

        if xau_usd and usd_pkr:
            pkr_gram = xau_usd_to_pkr_per_gram(xau_usd, usd_pkr, settings.gold_config.sarafa_premium_pct)
            pkr_tola = gram_to_tola(pkr_gram, settings.gold_config.grams_per_tola)
            self.db.upsert_latest_quote("GOLD-GRAM-PKR", "gold", pkr_gram, "PKR", "derived")
            self.db.upsert_latest_quote("GOLD-TOLA-PKR", "gold", pkr_tola, "PKR", "derived")
            today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
            self.db.upsert_history_points("GOLD-GRAM-PKR", "gold", [{"date": today, "close": pkr_gram}], "derived")
            self.db.upsert_history_points("GOLD-TOLA-PKR", "gold", [{"date": today, "close": pkr_tola}], "derived")

        return usd_pkr, xau_usd

    def refresh_crypto(self, client: httpx.Client, settings: PortfolioSettings, usd_pkr: Optional[float]) -> Dict[str, Optional[float]]:
        coins = list(dict.fromkeys([c.upper() for c in (settings.watchlist.crypto_tickers or ["BTC"])]))
        if "BTC" not in coins:
            coins.insert(0, "BTC")
        prices: Dict[str, Optional[float]] = {}
        ok_count = 0
        last_err = ""
        t0 = time.monotonic()

        for sym in coins:
            q_key = f"{sym}-USD"
            p_key = f"{sym}-PKR"
            coin_usd: Optional[float] = None
            try:
                r = client.get(f"https://api.binance.com/api/v3/ticker/price?symbol={sym}USDT")
                r.raise_for_status()
                price = parse_binance_ticker(r.json())
                coin_usd = self._safe_store_quote(q_key, "btc", price, "USD", "binance", "btc", int((time.monotonic() - t0) * 1000))
                if len(self.db.get_history(q_key, 120)) < 60:
                    rk = client.get(f"https://api.binance.com/api/v3/klines?symbol={sym}USDT&interval=1d&limit=120")
                    if rk.status_code == 200:
                        self.db.upsert_history_points(q_key, "btc", parse_binance_klines(rk.json()), "binance")
                ok_count += 1
            except Exception as e1:
                cg_id = COINGECKO_IDS.get(sym, sym.lower())
                try:
                    r2 = client.get(f"https://api.coingecko.com/api/v3/simple/price?ids={cg_id}&vs_currencies=usd")
                    r2.raise_for_status()
                    price = parse_coingecko_price(r2.json(), cg_id)
                    coin_usd = self._safe_store_quote(q_key, "btc", price, "USD", "coingecko-fallback", "btc", int((time.monotonic() - t0) * 1000))
                    ok_count += 1
                except Exception as e2:
                    if sym == "BTC":
                        try:
                            r3 = client.get("https://api.kraken.com/0/public/Ticker?pair=XBTUSD")
                            r3.raise_for_status()
                            price = parse_kraken_btc(r3.json())
                            coin_usd = self._safe_store_quote(q_key, "btc", price, "USD", "kraken-fallback", "btc", int((time.monotonic() - t0) * 1000))
                            ok_count += 1
                        except Exception as e3:
                            last_err = f"{sym}: binance={e1}; cg={e2}; kraken={e3}"
                    else:
                        last_err = f"{sym}: binance={e1}; cg={e2}"
                    if coin_usd is None:
                        self.db.mark_quote_stale(q_key)
                        cached = self.db.get_latest_quote(q_key)
                        coin_usd = cached["price"] if cached else None

            if coin_usd and usd_pkr:
                self.db.upsert_latest_quote(p_key, "btc", round(coin_usd * usd_pkr, 2), "PKR", "derived")
            prices[sym] = coin_usd

        if ok_count == 0 and last_err:
            self.db.record_provider_failure("btc", last_err)
        return prices

    def refresh_btc(self, client: httpx.Client, usd_pkr: Optional[float]) -> Optional[float]:
        return self.refresh_crypto(client, self.db.get_settings(), usd_pkr).get("BTC")

    def refresh_psx(self, client: httpx.Client, settings: PortfolioSettings) -> List[Dict[str, Any]]:
        announcements_collected: List[Dict[str, Any]] = []

        # 1) Indices (KSE100 etc.)
        t0 = time.monotonic()
        try:
            r = client.get("https://dps.psx.com.pk/indices")
            r.raise_for_status()
            idx_map = parse_psx_indices_html(r.text)
            lat = int((time.monotonic() - t0) * 1000)
            for code in settings.watchlist.benchmarks:
                info = idx_map.get(code.upper())
                if info:
                    self._safe_store_quote(
                        info["symbol"], "index", info["price"], "PTS", "dps.psx", "psx_indices", lat, change_pct=info.get("change_pct")
                    )
                if len(self.db.get_history(code, 120)) < 30:
                    try:
                        rk = client.get(f"https://psxterminal.com/api/klines/{code.upper()}/1d?limit=120")
                        if rk.status_code == 200:
                            pts = parse_psxterminal_klines(rk.json())
                            self.db.upsert_history_points(code, "index", pts, "psxterminal")
                    except Exception:
                        pass
        except Exception as e:
            self.db.record_provider_failure("psx_indices", str(e))
            for code in settings.watchlist.benchmarks:
                self.db.mark_quote_stale(code)

        # 2) Individual PSX Tickers
        all_tickers = list(dict.fromkeys([t.upper() for t in settings.watchlist.psx_tickers]))
        for s in settings.sleeves:
            if s.asset_class == "psx":
                for t in s.tickers:
                    tu = t.upper()
                    if tu not in all_tickers:
                        all_tickers.append(tu)

        ok_count = 0
        last_err = ""
        t_psx = time.monotonic()
        for sym in all_tickers:
            hist_rows: List[Dict[str, Any]] = []
            # Fetch/refresh history from StockAnalysis when sparse or stale
            existing_hist = self.db.get_history(sym, 120)
            if len(existing_hist) < 60:
                try:
                    rh = client.get(f"https://stockanalysis.com/api/symbol/a/PSX-{sym}/history?type=chart")
                    if rh.status_code == 200:
                        hist_rows = parse_stockanalysis_history(rh.json())
                        self.db.upsert_history_points(sym, "psx", hist_rows[-180:], "stockanalysis")
                except Exception:
                    pass

            try:
                rp = client.get(f"https://dps.psx.com.pk/company/{sym}")
                rp.raise_for_status()
                parsed = parse_psx_company_html(rp.text, sym)
                self._safe_store_quote(
                    sym,
                    "psx",
                    parsed["price"],
                    "PKR",
                    "dps.psx",
                    "psx_stocks",
                    int((time.monotonic() - t_psx) * 1000),
                    high_52w=parsed.get("high_52w"),
                    low_52w=parsed.get("low_52w"),
                    change_pct=parsed.get("change_pct"),
                )
                announcements_collected.extend(parsed.get("announcements") or [])
                ok_count += 1
            except Exception as e1:
                last_err = f"{sym}: {e1}"
                # Fallback to latest StockAnalysis close if available
                try:
                    if not hist_rows:
                        rh = client.get(f"https://stockanalysis.com/api/symbol/a/PSX-{sym}/history?type=chart")
                        rh.raise_for_status()
                        hist_rows = parse_stockanalysis_history(rh.json())
                        self.db.upsert_history_points(sym, "psx", hist_rows[-180:], "stockanalysis")
                    latest_pt = hist_rows[-1]
                    self._safe_store_quote(
                        sym, "psx", latest_pt["close"], "PKR", "stockanalysis-fallback", "psx_stocks", int((time.monotonic() - t_psx) * 1000)
                    )
                    ok_count += 1
                except Exception as e2:
                    last_err = f"{sym}: {e1}; fallback={e2}"
                    self.db.mark_quote_stale(sym)

        if all_tickers and ok_count == 0:
            self.db.record_provider_failure("psx_stocks", last_err or "All PSX tickers failed")
        elif last_err and ok_count < len(all_tickers):
            self.db.record_provider_success("psx_stocks", f"dps.psx-partial({ok_count}/{len(all_tickers)})", int((time.monotonic() - t_psx) * 1000))

        self.recent_announcements = announcements_collected
        return announcements_collected

    def refresh_all(self, settings: Optional[PortfolioSettings] = None) -> Dict[str, Any]:
        cfg = settings or self.db.get_settings()
        with self._client() as client:
            usd_pkr, xau_usd = self.refresh_fx_and_gold(client, cfg)
            crypto_map = self.refresh_crypto(client, cfg, usd_pkr)
            btc_usd = crypto_map.get("BTC")
            announcements = self.refresh_psx(client, cfg)
        return {
            "usd_pkr": usd_pkr,
            "xau_usd": xau_usd,
            "btc_usd": btc_usd,
            "announcements_count": len(announcements),
            "quotes": self.db.get_all_latest_quotes(),
        }
