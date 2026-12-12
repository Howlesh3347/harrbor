"""Validated portfolio strategy, alert, watchlist, and integration settings.

All parameters default to the Pakistan 35/25/20/20 allocation + 80/20 monthly rule,
and remain editable through the web UI with strict validation (weights summing to 100%,
sane drawdown tiers, and zero-custody checks refusing private keys or seed phrases).
"""

from __future__ import annotations

import re
from typing import Any, Dict, List, Literal, Optional
from pydantic import BaseModel, Field, field_validator, model_validator


_PRIVATE_KEY_PATTERNS = (
    re.compile(r"\b(?:xprv|yprv|zprv|tprv)[A-Za-z0-9]{15,}\b"),
    re.compile(r"\b[5KL][1-9A-HJ-NP-Za-km-z]{50,51}\b"),  # WIF key
)
_PUBLIC_BTC_ADDRESS = re.compile(
    r"^(?:[13][a-km-zA-HJ-NP-Z1-9]{25,39}|bc1[ac-hj-np-z02-9]{25,87}|[xyz]pub[1-9A-HJ-NP-Za-km-z]{40,120})$"
)


def assert_no_secret_material(value: str, field_name: str = "value") -> str:
    """Reject strings resembling crypto seed phrases or private keys (Zero-Custody rule)."""
    cleaned = (value or "").strip()
    if not cleaned:
        return cleaned
    words = [w for w in re.split(r"\s+", cleaned) if w]
    if len(words) >= 12 and all(re.match(r"^[a-z]{3,10}$", w) for w in words):
        raise ValueError(f"{field_name}: mnemonic seed phrases are strictly forbidden (zero-custody rule)")
    for pat in _PRIVATE_KEY_PATTERNS:
        if pat.search(cleaned):
            raise ValueError(f"{field_name}: private keys (xprv/WIF) are strictly forbidden (zero-custody rule)")
    return cleaned


class SleeveConfig(BaseModel):
    id: str = Field(..., min_length=1, max_length=40, pattern=r"^[a-z0-9_]+$")
    name: str = Field(..., min_length=1, max_length=80)
    asset_class: Literal["psx", "gold", "btc", "cash", "other"] = "psx"
    target_pct: float = Field(..., ge=0.0, le=100.0)
    wealthfolio_accounts: List[str] = Field(default_factory=list)
    tickers: List[str] = Field(default_factory=list)
    note: str = ""

    @field_validator("tickers", mode="before")
    @classmethod
    def _clean_tickers(cls, v: Any) -> List[str]:
        if not v:
            return []
        return [str(x).strip().upper() for x in v if str(x).strip()]


class DipReserveConfig(BaseModel):
    warn_pct: float = Field(10.0, ge=1.0, le=50.0)
    cap_pct: float = Field(15.0, ge=1.0, le=60.0)
    wealthfolio_accounts: List[str] = Field(default_factory=lambda: ["Dip Reserve", "Islamic Cash", "Money Market"])

    @model_validator(mode="after")
    def _check_bounds(self) -> "DipReserveConfig":
        if self.cap_pct < self.warn_pct:
            raise ValueError("dip_reserve.cap_pct must be greater than or equal to warn_pct")
        return self


class TierRule(BaseModel):
    enabled: bool = True
    tier1_pct: float = Field(..., gt=0.0, lt=90.0)
    tier1_deploy_pct: float = Field(50.0, gt=0.0, le=100.0)
    tier2_pct: float = Field(..., gt=0.0, lt=95.0)
    tier2_deploy_pct: float = Field(100.0, gt=0.0, le=100.0)

    @model_validator(mode="after")
    def _check_tiers(self) -> "TierRule":
        if self.tier2_pct <= self.tier1_pct:
            raise ValueError("tier2_pct must be strictly greater than tier1_pct")
        return self


class TickerDrawdownOverride(BaseModel):
    tier1_pct: Optional[float] = Field(None, gt=0.0, lt=90.0)
    tier2_pct: Optional[float] = Field(None, gt=0.0, lt=95.0)

    @model_validator(mode="after")
    def _check_override(self) -> "TickerDrawdownOverride":
        if self.tier1_pct is not None and self.tier2_pct is not None and self.tier2_pct <= self.tier1_pct:
            raise ValueError("override tier2_pct must be strictly greater than tier1_pct")
        return self


class DrawdownConfig(BaseModel):
    lookback_days: int = Field(90, ge=14, le=365)
    baseline_mode: Literal["rolling_high", "52w_high"] = "rolling_high"
    recovery_reset_buffer_pct: float = Field(3.0, ge=0.5, le=20.0)
    cooldown_hours: int = Field(24, ge=1, le=720)
    psx: TierRule = Field(default_factory=lambda: TierRule(enabled=True, tier1_pct=10.0, tier1_deploy_pct=50.0, tier2_pct=20.0, tier2_deploy_pct=100.0))
    btc: TierRule = Field(default_factory=lambda: TierRule(enabled=True, tier1_pct=15.0, tier1_deploy_pct=50.0, tier2_pct=30.0, tier2_deploy_pct=100.0))
    gold: TierRule = Field(default_factory=lambda: TierRule(enabled=False, tier1_pct=10.0, tier1_deploy_pct=50.0, tier2_pct=20.0, tier2_deploy_pct=100.0))
    ticker_overrides: Dict[str, TickerDrawdownOverride] = Field(default_factory=dict)


class RebalanceConfig(BaseModel):
    drift_band_pct: float = Field(5.0, ge=0.5, le=25.0)
    review_months: List[int] = Field(default_factory=lambda: [6, 12])
    dividend_recycle_mode: Literal["most_underweight", "proportional_underweight"] = "most_underweight"

    @field_validator("review_months")
    @classmethod
    def _check_months(cls, v: List[int]) -> List[int]:
        cleaned = sorted(set(int(m) for m in v))
        for m in cleaned:
            if m < 1 or m > 12:
                raise ValueError("review_months values must be between 1 and 12")
        return cleaned


class GoldConfig(BaseModel):
    display_unit: Literal["tola", "gram"] = "tola"
    grams_per_tola: float = Field(11.6638, gt=5.0, le=20.0)
    sarafa_premium_pct: float = Field(0.0, ge=-15.0, le=35.0)


class BtcConfig(BaseModel):
    binance_withdraw_threshold_usd: float = Field(400.0, ge=25.0, le=50000.0)
    binance_account_names: List[str] = Field(default_factory=lambda: ["Bitcoin - Binance", "Binance"])
    cold_account_names: List[str] = Field(default_factory=lambda: ["Bitcoin - Tangem", "Tangem"])
    readonly_addresses: List[str] = Field(default_factory=list)

    @field_validator("readonly_addresses")
    @classmethod
    def _validate_public_addresses(cls, v: List[str]) -> List[str]:
        out: List[str] = []
        for raw in v:
            addr = assert_no_secret_material(str(raw), "readonly_addresses")
            if not addr:
                continue
            if not _PUBLIC_BTC_ADDRESS.match(addr):
                raise ValueError(f"Invalid read-only Bitcoin public address/xpub: {addr[:16]}...")
            out.append(addr)
        return out


class WatchlistConfig(BaseModel):
    psx_tickers: List[str] = Field(default_factory=lambda: ["MEBL", "LUCK", "OGDC", "EFERT", "HUBC"])
    benchmarks: List[str] = Field(default_factory=lambda: ["KSE100"])
    crypto_tickers: List[str] = Field(default_factory=lambda: ["BTC"])

    @field_validator("crypto_tickers", mode="before")
    @classmethod
    def _clean_crypto(cls, v: Any) -> List[str]:
        if not v:
            return ["BTC"]
        seen = []
        for item in v:
            s = re.sub(r"[-/](USD|USDT)$", "", str(item).strip().upper())
            if s and re.match(r"^[A-Z0-9]{2,12}$", s) and s not in seen:
                seen.append(s)
        return seen or ["BTC"]

    @field_validator("psx_tickers", "benchmarks", mode="before")
    @classmethod
    def _upper_clean(cls, v: Any) -> List[str]:
        if not v:
            return []
        seen = []
        for item in v:
            s = str(item).strip().upper()
            if s and s not in seen:
                seen.append(s)
        return seen


class ScheduleConfig(BaseModel):
    timezone: str = "Asia/Karachi"
    payday_day: int = Field(1, ge=1, le=28)
    payday_hour: int = Field(10, ge=0, le=23)
    psx_check_hour: int = Field(16, ge=0, le=23)
    psx_check_minute: int = Field(30, ge=0, le=59)
    crypto_check_hours: int = Field(4, ge=1, le=24)
    health_failure_threshold: int = Field(3, ge=1, le=20)
    stale_psx_hours: int = Field(72, ge=6, le=240)
    stale_crypto_hours: int = Field(6, ge=1, le=72)


class TelegramConfig(BaseModel):
    enabled: bool = False
    bot_token_configured: bool = False
    bot_token_masked: str = ""
    chat_id_masked: str = ""
    quiet_start_hour: int = Field(23, ge=0, le=23)
    quiet_end_hour: int = Field(7, ge=0, le=23)
    notify_dips: bool = True
    notify_drift: bool = True
    notify_reserve_cap: bool = True
    notify_btc_withdraw: bool = True
    notify_payday: bool = True
    notify_health: bool = True


class NewsConfig(BaseModel):
    enabled: bool = True
    refresh_minutes: int = Field(60, ge=15, le=1440)
    llm_enabled: bool = False
    llm_provider: Literal["none", "openai_compatible", "gemini"] = "none"
    llm_base_url: str = ""
    llm_model: str = ""
    llm_key_configured: bool = False


def default_sleeves() -> List[SleeveConfig]:
    return [
        SleeveConfig(
            id="psx_dividend",
            name="PSX Dividend Core",
            asset_class="psx",
            target_pct=35.0,
            wealthfolio_accounts=["PSX Dividend Core", "PSX Dividend"],
            tickers=["MEBL", "EFERT", "OGDC", "HUBC"],
            note="Commercial banks, fertilizer, oil & gas exploration dividend payers",
        ),
        SleeveConfig(
            id="psx_growth",
            name="PSX Growth & Exporters",
            asset_class="psx",
            target_pct=25.0,
            wealthfolio_accounts=["PSX Growth & Exporters", "PSX Growth"],
            tickers=["LUCK"],
            note="IT exporters, cement, pharma, consumer growth & PSX ETFs",
        ),
        SleeveConfig(
            id="gold",
            name="Gold",
            asset_class="gold",
            target_pct=20.0,
            wealthfolio_accounts=["Gold", "Gold (Physical / PMEX)"],
            tickers=["GOLD-TOLA-PKR"],
            note="24K physical bars/coins, PMEX, or gold fund units",
        ),
        SleeveConfig(
            id="btc",
            name="Bitcoin",
            asset_class="btc",
            target_pct=20.0,
            wealthfolio_accounts=["Bitcoin - Tangem", "Bitcoin - Binance", "Bitcoin", "Tangem"],
            tickers=["BTC-USD"],
            note="Spot BTC held offline in Tangem + Binance accumulation sleeve",
        ),
    ]


class PortfolioSettings(BaseModel):
    base_currency: str = Field("PKR", min_length=3, max_length=6)
    monthly_budget_pkr: float = Field(100000.0, ge=0.0)
    dca_pct: float = Field(80.0, ge=0.0, le=100.0)
    dip_reserve_pct: float = Field(20.0, ge=0.0, le=100.0)
    sleeves: List[SleeveConfig] = Field(default_factory=default_sleeves)
    dip_reserve: DipReserveConfig = Field(default_factory=DipReserveConfig)
    drawdown: DrawdownConfig = Field(default_factory=DrawdownConfig)
    rebalance: RebalanceConfig = Field(default_factory=RebalanceConfig)
    gold_config: GoldConfig = Field(default_factory=GoldConfig)
    btc_config: BtcConfig = Field(default_factory=BtcConfig)
    watchlist: WatchlistConfig = Field(default_factory=WatchlistConfig)
    schedule: ScheduleConfig = Field(default_factory=ScheduleConfig)
    telegram: TelegramConfig = Field(default_factory=TelegramConfig)
    news: NewsConfig = Field(default_factory=NewsConfig)

    @model_validator(mode="after")
    def _validate_sums(self) -> "PortfolioSettings":
        monthly_sum = round(self.dca_pct + self.dip_reserve_pct, 4)
        if abs(monthly_sum - 100.0) > 0.01:
            raise ValueError(f"dca_pct ({self.dca_pct}%) + dip_reserve_pct ({self.dip_reserve_pct}%) must sum to 100%")
        if not self.sleeves:
            raise ValueError("At least one portfolio sleeve is required")
        ids = [s.id for s in self.sleeves]
        if len(ids) != len(set(ids)):
            raise ValueError("Sleeve IDs must be unique")
        sleeve_sum = round(sum(s.target_pct for s in self.sleeves), 4)
        if abs(sleeve_sum - 100.0) > 0.01:
            raise ValueError(f"Sleeve target percentages must sum to 100% (currently {sleeve_sum}%)")
        return self


def mask_secret(val: str) -> str:
    s = (val or "").strip()
    if not s:
        return ""
    if len(s) <= 4:
        return "••••"
    return "••••" + s[-4:]
