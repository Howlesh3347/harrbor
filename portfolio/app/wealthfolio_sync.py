"""Read-only synchronization from Wealthfolio SQLite DB + manual balances + read-only BTC addresses."""

from __future__ import annotations

import json
import os
import sqlite3
from typing import Any, Dict, List, Optional, Tuple

import httpx

from .db import PortfolioDB
from .settings_model import PortfolioSettings


def find_wealthfolio_db(wealthfolio_dir: Optional[str] = None) -> Optional[str]:
    base = wealthfolio_dir or os.environ.get("WEALTHFOLIO_DATA_DIR", "/wealthfolio-data")
    if not os.path.isdir(base):
        return None
    direct = os.path.join(base, "wealthfolio.db")
    if os.path.isfile(direct):
        return direct
    profiles_json = os.path.join(base, "profiles.json")
    if os.path.isfile(profiles_json):
        try:
            data = json.load(open(profiles_json, "r", encoding="utf-8"))
            pid = data.get("defaultProfileId")
            if pid:
                candidate = os.path.join(base, "profiles", pid, "app.db")
                if os.path.isfile(candidate):
                    return candidate
            for p in data.get("profiles") or []:
                candidate = os.path.join(base, "profiles", p.get("id", ""), "app.db")
                if os.path.isfile(candidate):
                    return candidate
        except Exception:
            pass
    # Fallback scan
    profiles_dir = os.path.join(base, "profiles")
    if os.path.isdir(profiles_dir):
        for entry in sorted(os.listdir(profiles_dir)):
            cand = os.path.join(profiles_dir, entry, "app.db")
            if os.path.isfile(cand):
                return cand
    return None


def _match_account_to_target(account_name: str, account_group: str, settings: PortfolioSettings) -> Optional[str]:
    low_name = (account_name or "").strip().lower()
    low_grp = (account_group or "").strip().lower()
    for candidate in settings.dip_reserve.wealthfolio_accounts:
        c = candidate.strip().lower()
        if c and (c == low_name or c in low_name or c == low_grp):
            return "dip_reserve"
    for s in settings.sleeves:
        for candidate in s.wealthfolio_accounts:
            c = candidate.strip().lower()
            if c and (c == low_name or c in low_name or c == low_grp):
                return s.id
    # Heuristic match if user named accounts naturally
    if any(k in low_name for k in ("reserve", "money market", "islamic cash", "cash fund")):
        return "dip_reserve"
    if "dividend" in low_name:
        return "psx_dividend"
    if any(k in low_name for k in ("growth", "exporter", "etf")):
        return "psx_growth"
    if "gold" in low_name or "pmex" in low_name:
        return "gold"
    if any(k in low_name for k in ("btc", "bitcoin", "tangem", "binance")):
        return "btc"
    return None


def _convert_to_pkr(amount: float, currency: str, usd_pkr: Optional[float]) -> float:
    cur = (currency or "PKR").strip().upper()
    if cur == "PKR":
        return float(amount)
    if cur in ("USD", "USDT", "USDC") and usd_pkr and usd_pkr > 0:
        return float(amount) * float(usd_pkr)
    return float(amount)


def fetch_readonly_btc_addresses_sats(addresses: List[str], timeout_s: float = 8.0) -> Tuple[float, List[str]]:
    """Read-only balance check via public mempool.space API (addresses only, never private keys)."""
    total_btc = 0.0
    errors: List[str] = []
    if not addresses:
        return 0.0, errors
    with httpx.Client(timeout=timeout_s) as client:
        for addr in addresses:
            if addr.lower().startswith(("xpub", "ypub", "zpub")):
                continue  # xpub derivation kept out of minimal hot loop; single addresses supported live
            try:
                r = client.get(f"https://mempool.space/api/address/{addr}")
                r.raise_for_status()
                j = r.json()
                cs = j.get("chain_stats") or {}
                ms = j.get("mempool_stats") or {}
                sats = (cs.get("funded_txo_sum", 0) - cs.get("spent_txo_sum", 0)) + (
                    ms.get("funded_txo_sum", 0) - ms.get("spent_txo_sum", 0)
                )
                total_btc += max(0, sats) / 1e8
            except Exception as e:
                errors.append(f"{addr[:10]}...: {e}")
    return round(total_btc, 8), errors


def read_portfolio_snapshot(
    db: PortfolioDB,
    settings: PortfolioSettings,
    wealthfolio_dir: Optional[str] = None,
) -> Dict[str, Any]:
    """Combine Wealthfolio accounts/holdings + manual sleeve balances into current PKR values."""
    quotes = db.get_all_latest_quotes()
    usd_pkr = quotes.get("USD-PKR", {}).get("price") or 278.0
    btc_usd = quotes.get("BTC-USD", {}).get("price") or 0.0
    btc_pkr = quotes.get("BTC-PKR", {}).get("price") or (btc_usd * usd_pkr if btc_usd else 0.0)
    gold_tola_pkr = quotes.get("GOLD-TOLA-PKR", {}).get("price") or 0.0
    gold_gram_pkr = quotes.get("GOLD-GRAM-PKR", {}).get("price") or 0.0

    sleeve_values: Dict[str, float] = {s.id: 0.0 for s in settings.sleeves}
    dip_reserve_pkr = 0.0
    binance_btc_qty = 0.0
    wf_accounts: List[Dict[str, Any]] = []
    recent_dividends: List[Dict[str, Any]] = []
    wf_db_path = find_wealthfolio_db(wealthfolio_dir)
    wf_connected = False

    if wf_db_path:
        try:
            con = sqlite3.connect(f"file:{wf_db_path}?mode=ro", uri=True, timeout=5)
            con.row_factory = sqlite3.Row
            wf_connected = True
            accounts = con.execute(
                "SELECT id, name, account_type, \"group\", currency, is_active, is_archived FROM accounts WHERE is_archived = 0"
            ).fetchall()

            # Latest valuation per account
            val_rows = con.execute(
                """
                SELECT d.account_id, d.valuation_date, d.total_value, d.total_value_base,
                       d.account_currency, d.base_currency
                FROM daily_account_valuation d
                INNER JOIN (
                    SELECT account_id, MAX(valuation_date) AS max_d
                    FROM daily_account_valuation
                    GROUP BY account_id
                ) m ON d.account_id = m.account_id AND d.valuation_date = m.max_d
                """
            ).fetchall()
            val_by_acc = {r["account_id"]: dict(r) for r in val_rows}

            # Fallback/latest cash + positions from activities if valuation table is empty
            for acc in accounts:
                aid = acc["id"]
                aname = acc["name"]
                agrp = acc["group"] or ""
                acur = acc["currency"] or "PKR"
                mapped = _match_account_to_target(aname, agrp, settings)
                val_info = val_by_acc.get(aid)
                val_pkr = 0.0
                if val_info:
                    base_cur = val_info.get("base_currency") or acur
                    raw_val = val_info.get("total_value_base") or val_info.get("total_value") or 0.0
                    val_pkr = _convert_to_pkr(float(raw_val), base_cur, usd_pkr)
                else:
                    # Compute rough sum from net activities if no daily valuation calculated yet
                    act_rows = con.execute(
                        "SELECT activity_type, asset_id, quantity, unit_price, amount, currency FROM activities WHERE account_id = ?",
                        (aid,),
                    ).fetchall()
                    net_cash = 0.0
                    qty_by_asset: Dict[str, float] = {}
                    for a in act_rows:
                        at = (a["activity_type"] or "").upper()
                        amt = float(a["amount"] or 0.0)
                        q = float(a["quantity"] or 0.0)
                        sym = (a["asset_id"] or "").upper()
                        if at in ("DEPOSIT", "TRANSFER_IN", "DIVIDEND", "INTEREST"):
                            net_cash += amt
                        elif at in ("WITHDRAWAL", "TRANSFER_OUT", "FEE", "TAX"):
                            net_cash -= amt
                        elif at == "BUY":
                            qty_by_asset[sym] = qty_by_asset.get(sym, 0.0) + q
                            net_cash -= amt
                        elif at == "SELL":
                            qty_by_asset[sym] = qty_by_asset.get(sym, 0.0) - q
                            net_cash += amt
                    pos_pkr = 0.0
                    for sym, q in qty_by_asset.items():
                        if q <= 0:
                            continue
                        clean_sym = sym.split(":")[-1]
                        if clean_sym in ("BTC", "BTC-USD", "BTCUSDT") and btc_pkr > 0:
                            pos_pkr += q * btc_pkr
                            if any(b.lower() in aname.lower() for b in settings.btc_config.binance_account_names):
                                binance_btc_qty += q
                        elif clean_sym in quotes:
                            qp = quotes[clean_sym]
                            pos_pkr += _convert_to_pkr(q * float(qp["price"]), qp["currency"], usd_pkr)
                    val_pkr = max(0.0, pos_pkr + _convert_to_pkr(max(0.0, net_cash), acur, usd_pkr))

                if mapped == "dip_reserve":
                    dip_reserve_pkr += val_pkr
                elif mapped and mapped in sleeve_values:
                    sleeve_values[mapped] += val_pkr

                wf_accounts.append(
                    {
                        "id": aid,
                        "name": aname,
                        "currency": acur,
                        "mapped_sleeve": mapped or "unmapped",
                        "value_pkr": round(val_pkr, 2),
                    }
                )

            div_rows = con.execute(
                """
                SELECT account_id, asset_id, activity_date, amount, currency, notes
                FROM activities
                WHERE UPPER(activity_type) = 'DIVIDEND'
                ORDER BY activity_date DESC
                LIMIT 15
                """
            ).fetchall()
            for d in div_rows:
                recent_dividends.append(
                    {
                        "ticker": (d["asset_id"] or "").split(":")[-1],
                        "date": str(d["activity_date"])[:10],
                        "amount_pkr": round(_convert_to_pkr(float(d["amount"] or 0.0), d["currency"], usd_pkr), 2),
                        "notes": d["notes"] or "",
                    }
                )
            con.close()
        except sqlite3.Error:
            wf_connected = False

    # Merge manual balances (for sleeves/reserve not yet tracked in Wealthfolio or user-updated here)
    manual = db.get_manual_balances()
    for s in settings.sleeves:
        if s.id in manual and sleeve_values.get(s.id, 0.0) <= 0:
            mb = manual[s.id]
            amt = float(mb.get("amount_pkr") or 0.0)
            qty = float(mb.get("quantity") or 0.0)
            unit = (mb.get("unit") or "PKR").upper()
            if qty > 0:
                if unit == "BTC" and btc_pkr > 0:
                    amt = qty * btc_pkr
                elif unit == "TOLA" and gold_tola_pkr > 0:
                    amt = qty * gold_tola_pkr
                elif unit == "GRAM" and gold_gram_pkr > 0:
                    amt = qty * gold_gram_pkr
            sleeve_values[s.id] += amt
            if s.asset_class == "btc" and float(mb.get("binance_btc_qty") or 0.0) > 0:
                binance_btc_qty += float(mb["binance_btc_qty"])

    if "dip_reserve" in manual and dip_reserve_pkr <= 0:
        dip_reserve_pkr += float(manual["dip_reserve"].get("amount_pkr") or 0.0)

    return {
        "wealthfolio_connected": wf_connected,
        "wealthfolio_db_path": wf_db_path or "",
        "wealthfolio_accounts": wf_accounts,
        "sleeve_values_pkr": sleeve_values,
        "dip_reserve_pkr": round(dip_reserve_pkr, 2),
        "binance_btc_qty": round(binance_btc_qty, 8),
        "recent_dividends": recent_dividends,
    }
