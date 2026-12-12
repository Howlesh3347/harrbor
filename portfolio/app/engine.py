"""Deterministic Portfolio Strategy, Action Planner, Drawdown, Drift & Dividend Engine."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional, Tuple

from .settings_model import PortfolioSettings, TierRule

PKT_TZ = timezone(timedelta(hours=5))


def _round_preserve_sum(weights: List[float], total: float) -> List[float]:
    """Allocate whole-PKR rounded integer amounts whose sum matches round(total) exactly."""
    target_int = int(round(total))
    if target_int <= 0 or not weights:
        return [0.0 for _ in weights]
    w_sum = sum(max(0.0, w) for w in weights)
    if w_sum <= 0:
        return [0.0 for _ in weights]
    raw = [target_int * max(0.0, w) / w_sum for w in weights]
    floors = [int(x) for x in raw]
    rem = target_int - sum(floors)
    order = sorted(range(len(raw)), key=lambda i: raw[i] - floors[i], reverse=True)
    for idx in order[:rem]:
        floors[idx] += 1
    return [float(x) for x in floors]


def compute_allocation(
    settings: PortfolioSettings,
    sleeve_values_pkr: Dict[str, float],
    dip_reserve_pkr: float,
) -> Dict[str, Any]:
    invested_total = sum(max(0.0, float(sleeve_values_pkr.get(s.id, 0.0))) for s in settings.sleeves)
    reserve_val = max(0.0, float(dip_reserve_pkr))
    net_worth = invested_total + reserve_val
    band = settings.rebalance.drift_band_pct

    sleeves_out: List[Dict[str, Any]] = []
    drift_alerts: List[Dict[str, Any]] = []

    for s in settings.sleeves:
        val = max(0.0, float(sleeve_values_pkr.get(s.id, 0.0)))
        actual_pct = round((val / invested_total) * 100.0, 2) if invested_total > 0 else 0.0
        drift_pct = round(actual_pct - s.target_pct, 2) if invested_total > 0 else round(-s.target_pct, 2)
        target_value_pkr = round(invested_total * (s.target_pct / 100.0), 2)
        gap_pkr = round(target_value_pkr - val, 2)
        drifted = invested_total > 0 and abs(drift_pct) > band
        status = "on_target"
        if drifted:
            status = "overweight" if drift_pct > 0 else "underweight"
            drift_alerts.append(
                {
                    "sleeve_id": s.id,
                    "sleeve_name": s.name,
                    "actual_pct": actual_pct,
                    "target_pct": s.target_pct,
                    "drift_pct": drift_pct,
                    "direction": status,
                }
            )
        sleeves_out.append(
            {
                "id": s.id,
                "name": s.name,
                "asset_class": s.asset_class,
                "value_pkr": round(val, 2),
                "target_pct": s.target_pct,
                "actual_pct": actual_pct,
                "drift_pct": drift_pct,
                "gap_pkr": gap_pkr,
                "drifted": drifted,
                "status": status,
            }
        )

    most_underweight = min(sleeves_out, key=lambda item: item["drift_pct"]) if sleeves_out else None
    most_overweight = max(sleeves_out, key=lambda item: item["drift_pct"]) if sleeves_out else None

    reserve_share_pct = round((reserve_val / net_worth) * 100.0, 2) if net_worth > 0 else 0.0
    warn_pct = settings.dip_reserve.warn_pct
    cap_pct = settings.dip_reserve.cap_pct
    reserve_status = "ok"
    excess_reserve_pkr = 0.0
    if net_worth > 0:
        cap_value_pkr = net_worth * (cap_pct / 100.0)
        if reserve_share_pct >= cap_pct:
            reserve_status = "cap_exceeded"
            excess_reserve_pkr = round(max(0.0, reserve_val - cap_value_pkr), 2)
        elif reserve_share_pct >= warn_pct:
            reserve_status = "warning"

    return {
        "invested_total_pkr": round(invested_total, 2),
        "dip_reserve_pkr": round(reserve_val, 2),
        "net_worth_pkr": round(net_worth, 2),
        "dip_reserve_share_pct": reserve_share_pct,
        "dip_reserve_warn_pct": warn_pct,
        "dip_reserve_cap_pct": cap_pct,
        "dip_reserve_status": reserve_status,
        "dip_reserve_excess_pkr": excess_reserve_pkr,
        "sleeves": sleeves_out,
        "drift_alerts": drift_alerts,
        "most_underweight_sleeve": most_underweight,
        "most_overweight_sleeve": most_overweight,
    }


def _tier_rule_for_asset(settings: PortfolioSettings, symbol: str, asset_class: str) -> Tuple[TierRule, bool]:
    base = settings.drawdown.btc if asset_class == "btc" else (settings.drawdown.gold if asset_class == "gold" else settings.drawdown.psx)
    rule = base.model_copy()
    ov = settings.drawdown.ticker_overrides.get(symbol.upper())
    if ov:
        t1 = ov.get("tier1_pct") if isinstance(ov, dict) else ov.tier1_pct
        t2 = ov.get("tier2_pct") if isinstance(ov, dict) else ov.tier2_pct
        if t1 is not None:
            rule.tier1_pct = float(t1)
        if t2 is not None:
            rule.tier2_pct = float(t2)
        rule.enabled = True
    return rule, rule.enabled


def evaluate_drawdowns(
    settings: PortfolioSettings,
    quotes: Dict[str, Dict[str, Any]],
    histories: Dict[str, List[Dict[str, Any]]],
    alert_states: Dict[str, Dict[str, Any]],
    recent_announcements: Optional[List[Dict[str, Any]]] = None,
    now: Optional[datetime] = None,
) -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]], List[Dict[str, Any]]]:
    """Evaluate rolling drawdown tiers across watchlist & benchmarks.

    Returns (drawdown_rows, new_alerts, updated_states).
    """
    ts_now = now or datetime.now(timezone.utc)
    lookback = settings.drawdown.lookback_days
    cutoff_date = (ts_now - timedelta(days=lookback)).strftime("%Y-%m-%d")
    rec_buf = settings.drawdown.recovery_reset_buffer_pct
    cooldown = timedelta(hours=settings.drawdown.cooldown_hours)

    # Index recent dividend/payout notices in past 14 days to warn against ex-div false alarm confusion
    ann_cutoff = (ts_now - timedelta(days=14)).isoformat()
    div_notes_by_sym: Dict[str, str] = {}
    for ann in recent_announcements or []:
        title = ann.get("title", "")
        if any(k in title.lower() for k in ("dividend", "book closure", "payout", "bonus")):
            if (ann.get("published_at") or "") >= ann_cutoff:
                div_notes_by_sym[ann.get("symbol", "").upper()] = title

    tracked: List[Tuple[str, str]] = []
    for sym in settings.watchlist.benchmarks:
        tracked.append((sym.upper(), "psx"))
    for sym in settings.watchlist.psx_tickers:
        if sym.upper() not in [x[0] for x in tracked]:
            tracked.append((sym.upper(), "psx"))
    cryptos = list(dict.fromkeys([c.upper() for c in (settings.watchlist.crypto_tickers or ["BTC"])]))
    if "BTC" not in cryptos:
        cryptos.insert(0, "BTC")
    for csym in cryptos:
        tracked.append((f"{csym}-USD", "btc"))
    gold_sym = "GOLD-TOLA-PKR" if settings.gold_config.display_unit == "tola" else "GOLD-GRAM-PKR"
    tracked.append((gold_sym, "gold"))

    rows: List[Dict[str, Any]] = []
    new_alerts: List[Dict[str, Any]] = []
    next_states: List[Dict[str, Any]] = []

    for sym, aclass in tracked:
        q = quotes.get(sym)
        if not q or not q.get("price"):
            continue
        cur_price = float(q["price"])
        hist = histories.get(sym, [])
        window_pts = [float(p["close"]) for p in hist if p.get("date", "") >= cutoff_date and p.get("close")]
        if not window_pts:
            window_pts = [float(p["close"]) for p in hist[-lookback:] if p.get("close")]
        rolling_high = max(window_pts + [cur_price]) if window_pts else cur_price
        high_52w = float(q["high_52w"]) if q.get("high_52w") else (max([float(p["close"]) for p in hist] + [rolling_high]) if hist else rolling_high)

        baseline = high_52w if settings.drawdown.baseline_mode == "52w_high" else rolling_high
        drawdown_pct = round(max(0.0, ((baseline - cur_price) / baseline) * 100.0), 2) if baseline > 0 else 0.0

        rule, enabled = _tier_rule_for_asset(settings, sym, aclass)
        state_key = f"{sym}:drawdown"
        prev_st = alert_states.get(state_key, {})
        prev_tier = int(prev_st.get("current_tier") or 0)
        last_fired_str = prev_st.get("last_fired_at")
        last_fired_dt = None
        if last_fired_str:
            try:
                last_fired_dt = datetime.fromisoformat(last_fired_str)
            except ValueError:
                last_fired_dt = None

        raw_tier = 0
        suggested_deploy_pct = 0.0
        if enabled:
            if drawdown_pct >= rule.tier2_pct:
                raw_tier = 2
                suggested_deploy_pct = rule.tier2_deploy_pct
            elif drawdown_pct >= rule.tier1_pct:
                raw_tier = 1
                suggested_deploy_pct = rule.tier1_deploy_pct

        ex_div_note = div_notes_by_sym.get(sym, "")
        status_label = "Normal"
        if not enabled:
            status_label = "Monitoring Off"
        elif raw_tier == 2:
            status_label = f"Tier 2 Dip (-{drawdown_pct:.1f}%)"
        elif raw_tier == 1:
            status_label = f"Tier 1 Dip (-{drawdown_pct:.1f}%)"

        # Deduplication & Recovery Reset Hysteresis
        new_tier = prev_tier
        fired_tier = 0
        recovered_at = prev_st.get("recovered_at")

        if enabled:
            if prev_tier > 0 and drawdown_pct <= rec_buf:
                # Price recovered sufficiently close to peak -> reset alert state
                new_tier = 0
                recovered_at = ts_now.replace(microsecond=0).isoformat()
            elif raw_tier > prev_tier:
                # Entered Tier 1 from 0, OR escalated from Tier 1 to Tier 2
                in_cooldown = bool(last_fired_dt and (ts_now - last_fired_dt) < cooldown and raw_tier == prev_tier)
                if not in_cooldown:
                    new_tier = raw_tier
                    fired_tier = raw_tier
                    recovered_at = None

        if fired_tier > 0:
            deploy_pct = rule.tier2_deploy_pct if fired_tier == 2 else rule.tier1_deploy_pct
            msg = (
                f"{sym} dropped {drawdown_pct:.1f}% from {lookback}-day high "
                f"({baseline:,.2f} -> {cur_price:,.2f} {q.get('currency', '')}). "
                f"Rule suggests deploying {deploy_pct:.0f}% of your Dip Reserve."
            )
            if ex_div_note:
                msg += f" Note: Recent corporate action ({ex_div_note[:80]})."
            new_alerts.append(
                {
                    "alert_type": "drawdown",
                    "severity": "high" if fired_tier == 2 else "medium",
                    "symbol": sym,
                    "tier": fired_tier,
                    "title": f"{sym} Tier {fired_tier} Dip Alert (-{drawdown_pct:.1f}%)",
                    "message": msg,
                }
            )
            last_fired_str = ts_now.replace(microsecond=0).isoformat()

        next_states.append(
            {
                "symbol": sym,
                "alert_type": "drawdown",
                "current_tier": new_tier,
                "peak_price": baseline,
                "last_price": cur_price,
                "last_fired_at": last_fired_str,
                "recovered_at": recovered_at,
                "metadata": {"drawdown_pct": drawdown_pct, "raw_tier": raw_tier},
            }
        )

        rows.append(
            {
                "symbol": sym,
                "asset_class": aclass,
                "currency": q.get("currency", "PKR"),
                "current_price": cur_price,
                "rolling_high": round(rolling_high, 2),
                "high_52w": round(high_52w, 2),
                "baseline_price": round(baseline, 2),
                "lookback_days": lookback,
                "drawdown_pct": drawdown_pct,
                "tier1_pct": rule.tier1_pct,
                "tier2_pct": rule.tier2_pct,
                "active_tier": raw_tier,
                "state_tier": new_tier,
                "suggested_deploy_pct": suggested_deploy_pct,
                "enabled": enabled,
                "is_stale": bool(q.get("is_stale")),
                "source": q.get("source", ""),
                "status_label": status_label,
                "ex_dividend_note": ex_div_note,
            }
        )

    return rows, new_alerts, next_states


def compute_deposit_plan(
    settings: PortfolioSettings,
    amount_pkr: float,
    mode: str,
    allocation: Dict[str, Any],
    drawdown_rows: List[Dict[str, Any]],
    binance_btc_qty: float,
    btc_usd_price: Optional[float],
    usd_pkr_price: Optional[float],
    rebalance_weighted: bool = False,
    now: Optional[datetime] = None,
) -> Dict[str, Any]:
    """Turn any input PKR amount into concrete instructions on where and what to deploy."""
    ts_now = (now or datetime.now(timezone.utc)).astimezone(PKT_TZ)
    amount = max(0.0, float(amount_pkr))
    mode_norm = mode if mode in ("monthly", "invest_only", "dividend") else "monthly"

    invest_pool = 0.0
    reserve_add = 0.0
    if mode_norm == "monthly":
        invest_pool = round(amount * (settings.dca_pct / 100.0), 2)
        reserve_add = round(amount - invest_pool, 2)
    else:
        invest_pool = round(amount, 2)
        reserve_add = 0.0

    sleeves = settings.sleeves
    alloc_by_id = {s["id"]: s for s in allocation.get("sleeves", [])}

    # Compute exact weights
    if mode_norm == "dividend":
        most_uw = allocation.get("most_underweight_sleeve")
        target_id = most_uw["id"] if most_uw else sleeves[0].id
        if settings.rebalance.dividend_recycle_mode == "proportional_underweight":
            weights = [max(0.0, -(alloc_by_id.get(s.id, {}).get("drift_pct", 0.0))) for s in sleeves]
            if sum(weights) <= 0:
                weights = [1.0 if s.id == target_id else 0.0 for s in sleeves]
        else:
            weights = [1.0 if s.id == target_id else 0.0 for s in sleeves]
    elif rebalance_weighted:
        # Tilt new money proportionally to positive PKR gaps, falling back to target % when balanced
        gaps = [max(0.0, float(alloc_by_id.get(s.id, {}).get("gap_pkr", 0.0))) for s in sleeves]
        if sum(gaps) > 0:
            # Blend target + gap (70% underweight gap, 30% base target) so all sleeves progress smoothly
            base_w = [s.target_pct for s in sleeves]
            gap_tot = sum(gaps)
            weights = [0.3 * b + 0.7 * (g / gap_tot * 100.0) for b, g in zip(base_w, gaps)]
        else:
            weights = [s.target_pct for s in sleeves]
    else:
        weights = [s.target_pct for s in sleeves]

    # Exact PKR rounding preserving exact sum
    if mode_norm == "monthly":
        # Preserve exact total (invest_pool + reserve_add == round(amount))
        pool_amounts = _round_preserve_sum(weights, invest_pool)
        reserve_amt = float(int(round(amount)) - int(sum(pool_amounts)))
    else:
        pool_amounts = _round_preserve_sum(weights, invest_pool)
        reserve_amt = 0.0

    allocations_out: List[Dict[str, Any]] = []
    btc_added_pkr = 0.0
    for s, amt in zip(sleeves, pool_amounts):
        if s.asset_class == "btc":
            btc_added_pkr += amt
        pct_of_input = round((amt / amount) * 100.0, 2) if amount > 0 else 0.0
        cur_info = alloc_by_id.get(s.id, {})
        allocations_out.append(
            {
                "sleeve_id": s.id,
                "name": s.name,
                "asset_class": s.asset_class,
                "amount_pkr": amt,
                "target_pct": s.target_pct,
                "pct_of_input": pct_of_input,
                "current_drift_pct": cur_info.get("drift_pct", 0.0),
                "tickers": s.tickers,
                "note": s.note,
            }
        )

    # Prioritized action steps
    actions: List[Dict[str, Any]] = []
    step_no = 1
    for item in allocations_out:
        if item["amount_pkr"] <= 0:
            continue
        hint = f" ({', '.join(item['tickers'][:4])})" if item["tickers"] else ""
        if item["asset_class"] == "gold":
            hint = f" (accumulate toward {settings.gold_config.display_unit} / PMEX)"
        elif item["asset_class"] == "btc":
            hint = " (accumulate on Binance, withdraw in batches to Tangem)"
        actions.append(
            {
                "step": step_no,
                "kind": "invest",
                "title": f"Deploy PKR {item['amount_pkr']:,.0f} into {item['name']}{hint}",
                "sleeve_id": item["sleeve_id"],
                "amount_pkr": item["amount_pkr"],
            }
        )
        step_no += 1

    if reserve_amt > 0:
        actions.append(
            {
                "step": step_no,
                "kind": "reserve",
                "title": f"Park PKR {reserve_amt:,.0f} into Dip Reserve (PKR Money Market / Islamic Cash Fund)",
                "sleeve_id": "dip_reserve",
                "amount_pkr": reserve_amt,
            }
        )
        step_no += 1

    warnings: List[Dict[str, Any]] = []

    # 1) Dip Reserve Ceiling warning
    projected_reserve = allocation.get("dip_reserve_pkr", 0.0) + reserve_amt
    projected_nw = allocation.get("net_worth_pkr", 0.0) + amount
    projected_res_pct = round((projected_reserve / projected_nw) * 100.0, 2) if projected_nw > 0 else 0.0
    most_uw = allocation.get("most_underweight_sleeve")
    if projected_nw > 0 and projected_res_pct >= settings.dip_reserve.cap_pct:
        cap_val = projected_nw * (settings.dip_reserve.cap_pct / 100.0)
        excess = round(max(0.0, projected_reserve - cap_val), 0)
        uw_name = most_uw["name"] if most_uw else sleeves[0].name
        warnings.append(
            {
                "kind": "reserve_cap",
                "severity": "high",
                "title": f"Dip Reserve Cap Exceeded ({projected_res_pct:.1f}% >= {settings.dip_reserve.cap_pct:.0f}%)",
                "detail": f"Sweep PKR {excess:,.0f} of excess cash into most underweight sleeve: {uw_name}.",
                "excess_pkr": excess,
                "target_sleeve": uw_name,
            }
        )
    elif projected_nw > 0 and projected_res_pct >= settings.dip_reserve.warn_pct:
        warnings.append(
            {
                "kind": "reserve_warn",
                "severity": "medium",
                "title": f"Dip Reserve Near Ceiling ({projected_res_pct:.1f}% of Net Worth)",
                "detail": f"Approaching {settings.dip_reserve.cap_pct:.0f}% cap. Monitor underweight sleeves.",
            }
        )

    # 2) Active Drawdown Opportunity overlay
    active_dips = [d for d in drawdown_rows if d.get("active_tier", 0) > 0]
    if active_dips and projected_reserve > 0:
        max_tier = max(d["active_tier"] for d in active_dips)
        psx_or_btc = active_dips[0]
        deploy_pct = max(d["suggested_deploy_pct"] for d in active_dips)
        deploy_pkr = round(projected_reserve * (deploy_pct / 100.0), 0)
        tickers_str = ", ".join(f"{d['symbol']} (-{d['drawdown_pct']:.1f}%)" for d in active_dips[:4])
        warnings.append(
            {
                "kind": "dip_opportunity",
                "severity": "high" if max_tier == 2 else "medium",
                "title": f"Active Tier {max_tier} Dip: {tickers_str}",
                "detail": f"You have PKR {projected_reserve:,.0f} in Dip Reserve. Strategy rule allows deploying {deploy_pct:.0f}% (PKR {deploy_pkr:,.0f}) into dipping assets.",
                "suggested_deploy_pkr": deploy_pkr,
            }
        )

    # 3) BTC Batch Withdrawal check
    current_binance_usd = 0.0
    if btc_usd_price and btc_usd_price > 0:
        current_binance_usd = float(binance_btc_qty) * float(btc_usd_price)
        if usd_pkr_price and usd_pkr_price > 0:
            added_usd = btc_added_pkr / float(usd_pkr_price)
        else:
            added_usd = 0.0
        projected_binance_usd = current_binance_usd + added_usd
        thresh = settings.btc_config.binance_withdraw_threshold_usd
        if projected_binance_usd >= thresh:
            warnings.append(
                {
                    "kind": "btc_withdraw",
                    "severity": "medium",
                    "title": f"BTC Batch Withdrawal Ready (~${projected_binance_usd:,.0f} >= ${thresh:,.0f})",
                    "detail": "Binance accumulation balance hits your cold-storage threshold. Withdraw batch to Tangem hardware wallet.",
                }
            )

    # 4) Semi-annual Rebalance Review Reminder (e.g. June & December)
    if ts_now.month in settings.rebalance.review_months:
        warnings.append(
            {
                "kind": "rebalance_review",
                "severity": "info",
                "title": f"Semi-Annual Rebalance Review ({ts_now.strftime('%B %Y')})",
                "detail": "Scheduled review month: inspect sleeve weights and consider Rebalance-Weighted mode.",
            }
        )

    # 5) Rebalancing drift callout
    for d in allocation.get("drift_alerts", []):
        warnings.append(
            {
                "kind": "drift",
                "severity": "medium",
                "title": f"{d['sleeve_name']} Drift ({d['drift_pct']:+.1f} pp)",
                "detail": f"Currently {d['actual_pct']:.1f}% vs target {d['target_pct']:.1f}% (band +/-{settings.rebalance.drift_band_pct:.1f}%).",
            }
        )

    return {
        "input_amount_pkr": round(amount, 2),
        "mode": mode_norm,
        "rebalance_weighted": rebalance_weighted,
        "invest_pool_pkr": round(sum(pool_amounts), 2),
        "dip_reserve_add_pkr": reserve_amt,
        "allocations": allocations_out,
        "actions": actions,
        "warnings": warnings,
    }


def compute_dividend_recycling(
    settings: PortfolioSettings,
    dividend_pkr: float,
    ticker: str,
    allocation: Dict[str, Any],
) -> Dict[str, Any]:
    plan = compute_deposit_plan(
        settings=settings,
        amount_pkr=dividend_pkr,
        mode="dividend",
        allocation=allocation,
        drawdown_rows=[],
        binance_btc_qty=0.0,
        btc_usd_price=None,
        usd_pkr_price=None,
    )
    target = next((a for a in plan["allocations"] if a["amount_pkr"] > 0), None)
    return {
        "ticker": ticker.upper(),
        "dividend_pkr": round(dividend_pkr, 2),
        "recommended_sleeve_id": target["sleeve_id"] if target else "",
        "recommended_sleeve_name": target["name"] if target else "",
        "plan": plan,
    }
