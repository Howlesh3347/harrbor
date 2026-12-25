//! Features Harrbor adds to this private copy: their switches, settings and the
//! background work. The rules are in `wealthfolio_core::harrbor`.

use std::sync::Arc;
use std::time::Duration;

use axum::{
    extract::Path,
    routing::{get, post, put},
    Extension, Json, Router,
};
use chrono::Utc;
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use tracing::{info, warn};
use wealthfolio_core::{
    assets::{AssetKind, InstrumentType, NewAsset, QuoteMode},
    custom_provider::{CustomProviderWithSources, NewCustomProvider, UpdateCustomProvider},
    errors::{Error, ValidationError},
    harrbor::{
        dips::{self, DipAlert, DipCheck, DipOverview, DipSettings},
        features::{self, FeatureStatus, OffEffect},
        gold,
        live_prices::{self, LivePrices},
        psx,
    },
    portfolio::coordinator::JobObserver,
    quotes::MarketSyncMode,
};

use crate::{api::shared, error::ApiResult, main_lib::AppState};

type State = Extension<Arc<AppState>>;

pub fn router<S: Clone + Send + Sync + 'static>() -> Router<S> {
    Router::new()
        .route("/harrbor/features", get(list_features))
        .route("/harrbor/features/{id}", put(switch_feature))
        .route("/harrbor/features/{id}/off-effect", get(off_effect))
        .route("/harrbor/live-prices", get(get_live).put(set_live))
        .route("/harrbor/gold", get(get_gold).put(set_gold))
        .route("/harrbor/gold/local-price", post(match_local_price))
        .route("/harrbor/dips", get(get_dips).put(set_dips))
        .route("/harrbor/alerts", get(get_alerts))
}

async fn list_features(Extension(state): State) -> ApiResult<Json<Vec<FeatureStatus>>> {
    Ok(Json(features::statuses(state.settings_service.as_ref())?))
}

#[derive(Deserialize)]
struct Switch {
    on: bool,
}

async fn switch_feature(
    Extension(state): State,
    Path(id): Path<String>,
    Json(payload): Json<Switch>,
) -> ApiResult<Json<Vec<FeatureStatus>>> {
    let settings = state.settings_service.as_ref();
    features::switch(settings, &id, payload.on).await?;
    // The gold price source follows its feature. Its items keep their last price.
    let runs = features::is_running(settings, features::GOLD_TOLA);
    if gold_source(&state)?.is_some_and(|source| source.enabled != runs) {
        update_gold_source(&state, Some(runs), None).await?;
    }
    keep_psx_source(&state).await?;
    Ok(Json(features::statuses(settings)?))
}

/// The PSX price source is there while its feature is on, and disabled when it
/// is off. Its items then keep their last price.
async fn keep_psx_source(state: &AppState) -> ApiResult<()> {
    let runs = features::is_running(state.settings_service.as_ref(), features::PSX_PRICES);
    let service = &state.custom_provider_service;
    let current = service
        .get_all()?
        .into_iter()
        .find(|p| p.id == psx::PROVIDER_CODE);
    match current {
        None if runs => {
            let source = NewCustomProvider {
                code: psx::PROVIDER_CODE.to_string(),
                name: psx::PROVIDER_NAME.to_string(),
                enabled: Some(true),
                description: Some(
                    "Pakistan Stock Exchange. Data by PSX Lens (psxlens.com)".to_string(),
                ),
                priority: None,
                use_as_fallback: Some(false),
                sources: psx::sources(),
            };
            service.create(source).await?;
        }
        Some(source) if source.enabled != runs => {
            let update = UpdateCustomProvider {
                name: None,
                description: None,
                enabled: Some(runs),
                priority: None,
                use_as_fallback: None,
                sources: None,
                public_only: false,
            };
            service.update(psx::PROVIDER_CODE, update).await?;
        }
        _ => {}
    }
    Ok(())
}

async fn off_effect(Extension(state): State, Path(id): Path<String>) -> ApiResult<Json<OffEffect>> {
    Ok(Json(features::off_effect(
        state.settings_service.as_ref(),
        &id,
    )?))
}

async fn get_live(Extension(state): State) -> ApiResult<Json<LivePrices>> {
    Ok(Json(live_prices::get(state.settings_service.as_ref())?))
}

async fn set_live(
    Extension(state): State,
    Json(payload): Json<LivePrices>,
) -> ApiResult<Json<LivePrices>> {
    Ok(Json(
        live_prices::set(state.settings_service.as_ref(), payload).await?,
    ))
}

// ── Gold ─────────────────────────────────────────────────────────────────────

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct GoldView {
    /// Percent on top of the world price.
    adjustment: Decimal,
    /// Not there until gold is added.
    asset_id: Option<String>,
    currency: Option<String>,
    /// Price of one tola, with the adjustment.
    price: Option<Decimal>,
    price_date: Option<chrono::NaiveDate>,
}

fn gold_source(state: &AppState) -> ApiResult<Option<CustomProviderWithSources>> {
    Ok(state
        .custom_provider_service
        .get_all()?
        .into_iter()
        .find(|provider| provider.id == gold::PROVIDER_CODE))
}

fn gold_factor(source: Option<&CustomProviderWithSources>) -> Decimal {
    source
        .and_then(|source| source.sources.first()?.factor)
        .and_then(|factor| Decimal::try_from(factor).ok())
        .unwrap_or(Decimal::ONE)
}

async fn update_gold_source(
    state: &AppState,
    enabled: Option<bool>,
    factor: Option<Decimal>,
) -> ApiResult<()> {
    let update = UpdateCustomProvider {
        name: None,
        description: None,
        enabled,
        priority: None,
        use_as_fallback: None,
        sources: factor.map(gold::sources),
        public_only: false,
    };
    state
        .custom_provider_service
        .update(gold::PROVIDER_CODE, update)
        .await?;
    Ok(())
}

fn view_gold(state: &AppState) -> ApiResult<GoldView> {
    let source = gold_source(state)?;
    let asset = state.asset_service.get_assets()?.into_iter().find(|asset| {
        asset.instrument_type == Some(InstrumentType::Metal)
            && asset.instrument_symbol.as_deref() == Some(gold::TOLA_SYMBOL)
    });
    let quote = asset
        .as_ref()
        .and_then(|asset| state.quote_service.get_latest_quote(&asset.id).ok());
    Ok(GoldView {
        adjustment: gold::adjustment_from_factor(gold_factor(source.as_ref())),
        asset_id: asset.as_ref().map(|asset| asset.id.clone()),
        currency: asset.map(|asset| asset.quote_ccy),
        price: quote.as_ref().map(|quote| quote.close),
        price_date: quote.map(|quote| quote.timestamp.date_naive()),
    })
}

async fn get_gold(Extension(state): State) -> ApiResult<Json<GoldView>> {
    Ok(Json(view_gold(&state)?))
}

/// Saves the adjustment, adds the price source and the item if they are not
/// there yet, and recalculates its prices.
async fn apply_gold(
    state: &Arc<AppState>,
    adjustment: Decimal,
    currency: &str,
) -> ApiResult<GoldView> {
    let factor = gold::factor_from_adjustment(adjustment);
    if gold_source(state)?.is_some() {
        update_gold_source(state, Some(true), Some(factor)).await?;
    } else {
        state
            .custom_provider_service
            .create(NewCustomProvider {
                code: gold::PROVIDER_CODE.to_string(),
                name: "Gold by the tola".to_string(),
                enabled: Some(true),
                description: Some(
                    "World gold price in your currency, with your local adjustment".to_string(),
                ),
                priority: None,
                use_as_fallback: Some(false),
                sources: gold::sources(factor),
            })
            .await?;
    }
    let asset_id = match view_gold(state)?.asset_id {
        Some(id) => id,
        None => {
            let asset = NewAsset {
                id: None,
                kind: AssetKind::Investment,
                name: Some("Gold (1 tola)".to_string()),
                display_code: Some(gold::TOLA_SYMBOL.to_string()),
                is_active: true,
                quote_mode: QuoteMode::Market,
                quote_ccy: currency.to_uppercase(),
                instrument_type: Some(InstrumentType::Metal),
                instrument_type_label: None,
                instrument_symbol: Some(gold::TOLA_SYMBOL.to_string()),
                instrument_exchange_mic: None,
                provider_config: Some(serde_json::json!({
                    "preferred_provider": "CUSTOM_SCRAPER",
                    "custom_provider_code": gold::PROVIDER_CODE,
                })),
                provider_id: None,
                provider_symbol: None,
                notes: None,
                metadata: None,
            };
            state.asset_service.create_asset(asset).await?.id
        }
    };
    // Every saved price is replaced, so a new adjustment does not look like a
    // jump, or a dip, on the day it was changed.
    sync(
        state,
        MarketSyncMode::BackfillHistory {
            asset_ids: Some(vec![asset_id]),
            days: 400,
        },
    )
    .await;
    view_gold(state)
}

#[derive(Deserialize)]
struct SetGold {
    adjustment: Decimal,
    /// Used when the item is added.
    currency: String,
}

async fn set_gold(
    Extension(state): State,
    Json(payload): Json<SetGold>,
) -> ApiResult<Json<GoldView>> {
    if payload.adjustment.abs() > gold::MAX_ADJUSTMENT {
        return Err(invalid("The adjustment must be between -50% and 50%"));
    }
    Ok(Json(
        apply_gold(&state, payload.adjustment, &payload.currency).await?,
    ))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct LocalPrice {
    local_price: Decimal,
}

/// Sets the adjustment so that one tola costs what a local shop says today.
async fn match_local_price(
    Extension(state): State,
    Json(payload): Json<LocalPrice>,
) -> ApiResult<Json<GoldView>> {
    let now = view_gold(&state)?;
    let factor = gold::factor_from_adjustment(now.adjustment);
    let (Some(price), Some(currency)) = (now.price, now.currency) else {
        return Err(invalid("There is no gold price to compare with yet"));
    };
    let adjustment = gold::adjustment_for_local_price(payload.local_price, price, factor)
        .ok_or_else(|| invalid("That is too far from the world price to be one tola"))?;
    Ok(Json(apply_gold(&state, adjustment, &currency).await?))
}

fn invalid(message: &str) -> crate::error::ApiError {
    Error::Validation(ValidationError::InvalidInput(message.to_string())).into()
}

// ── Dip alerts ───────────────────────────────────────────────────────────────

fn dip_check(state: &AppState) -> DipCheck<'_> {
    DipCheck {
        settings: state.settings_service.as_ref(),
        assets: state.asset_service.as_ref(),
        quotes: state.quote_service.as_ref(),
    }
}

async fn get_dips(Extension(state): State) -> ApiResult<Json<DipOverview>> {
    Ok(Json(dip_check(&state).overview(Utc::now().date_naive())?))
}

async fn set_dips(
    Extension(state): State,
    Json(payload): Json<DipSettings>,
) -> ApiResult<Json<DipOverview>> {
    dips::set_settings(state.settings_service.as_ref(), payload).await?;
    get_dips(Extension(state)).await
}

/// Newest first. Harrbor reads this to send phone and PC notifications.
async fn get_alerts(Extension(state): State) -> ApiResult<Json<Vec<DipAlert>>> {
    Ok(Json(dips::alerts(state.settings_service.as_ref())?))
}

// ── Background work ──────────────────────────────────────────────────────────

/// Tells open pages about new prices, without the progress and error messages
/// that a refresh asked for by hand shows.
struct Quiet(shared::ServerJobObserver);

#[async_trait::async_trait]
impl JobObserver for Quiet {
    async fn update_completed(&self) {
        self.0.update_completed().await;
    }
}

async fn sync(state: &Arc<AppState>, mode: MarketSyncMode) {
    let observer = Quiet(shared::ServerJobObserver::new(state));
    state
        .portfolio_coordinator
        .update_all(mode, &observer)
        .await;
}

/// Refreshes prices as often as the settings say, then looks for dips. With
/// both features off it only reads two settings a minute.
pub fn spawn_worker(state: Arc<AppState>) -> tokio::task::JoinHandle<()> {
    tokio::spawn(async move {
        let settings = state.settings_service.clone();
        if let Err(err) = keep_psx_source(&state).await {
            warn!("The PSX price source could not be set up: {err}");
        }
        let mut refreshed = tokio::time::Instant::now();
        let mut looked: Option<tokio::time::Instant> = None;
        loop {
            tokio::time::sleep(Duration::from_secs(60)).await;
            let mut look = looked.is_none_or(|at| at.elapsed() >= Duration::from_secs(300));
            if let Some(minutes) = live_prices::interval(settings.as_ref()) {
                if refreshed.elapsed() >= Duration::from_secs(u64::from(minutes) * 60) {
                    sync(&state, MarketSyncMode::Incremental { asset_ids: None }).await;
                    refreshed = tokio::time::Instant::now();
                    look = true;
                }
            }
            if look {
                looked = Some(tokio::time::Instant::now());
                match dip_check(&state).run(Utc::now()).await {
                    Ok(alerts) if !alerts.is_empty() => info!("{} new dip alert(s)", alerts.len()),
                    Ok(_) => {}
                    Err(err) => warn!("Dip check failed: {err}"),
                }
            }
        }
    })
}
