//! Pakistan Stock Exchange prices and company search, from PSX Lens.
//!
//! Data by PSX Lens (psxlens.com), CC BY 4.0. No key is needed. Prices are
//! delayed. Prices use the app's own custom price sources; only the search is
//! ours, because the app's search does not know Pakistani companies.

use std::time::Duration;

use chrono::NaiveDate;
use rust_decimal::Decimal;
use serde::Deserialize;

use crate::custom_provider::{CustomProviderRepository, NewCustomProviderSource};
use crate::quotes::SymbolSearchResult;

/// Code of the price source.
pub const PROVIDER_CODE: &str = "psx-lens";
pub const PROVIDER_NAME: &str = "PSX Lens";
/// The exchange's international code.
const MIC: &str = "XKAR";
const API: &str = "https://api.psxlens.com/v1";
/// Prices written in Karachi's time zone.
const TIME_ZONE: &str = "Asia/Karachi";

/// The two rows the app keeps for a price source.
pub fn sources() -> Vec<NewCustomProviderSource> {
    let shared = NewCustomProviderSource {
        format: "json".to_string(),
        date_format: Some("%Y-%m-%d".to_string()),
        date_timezone: Some(TIME_ZONE.to_string()),
        ..Default::default()
    };
    let field = |name: &str| Some(format!("$.data[*].{name}"));
    vec![
        NewCustomProviderSource {
            kind: "latest".to_string(),
            url: format!("{API}/quotes/{{SYMBOL}}"),
            price_path: "$.price".to_string(),
            date_path: Some("$.last_traded".to_string()),
            ..shared.clone()
        },
        NewCustomProviderSource {
            kind: "historical".to_string(),
            // Without a limit it answers with the last 30 days only.
            url: format!("{API}/prices/{{SYMBOL}}?date_from={{FROM}}&date_to={{TO}}&limit=5000"),
            price_path: "$.data[*].close".to_string(),
            date_path: field("date"),
            open_path: field("open"),
            high_path: field("high"),
            low_path: field("low"),
            volume_path: field("volume"),
            ..shared
        },
    ]
}

async fn get<T: serde::de::DeserializeOwned>(path: &str, query: &[(&str, &str)]) -> Option<T> {
    let url = reqwest::Url::parse_with_params(&format!("{API}/{path}"), query).ok()?;
    let answer = wealthfolio_http::client()
        .get(url)
        .timeout(Duration::from_secs(5))
        .send()
        .await
        .ok()?;
    if !answer.status().is_success() {
        return None;
    }
    answer.json().await.ok()
}

#[derive(Deserialize)]
struct Found {
    data: Vec<Company>,
}

#[derive(Deserialize)]
struct Company {
    symbol: String,
    name: String,
    #[serde(default)]
    sector: Option<String>,
}

fn is_fund(sector: Option<&str>) -> bool {
    sector.is_some_and(|sector| sector.eq_ignore_ascii_case("EXCHANGE TRADED FUNDS"))
}

/// A company as the app's own search shows it. Picking it uses this source.
fn result(company: Company, query: &str) -> SymbolSearchResult {
    let provider = format!("CUSTOM:{PROVIDER_CODE}");
    // Above other exchanges when the symbol is exactly what was typed.
    let exact = company.symbol.eq_ignore_ascii_case(query);
    SymbolSearchResult {
        symbol: company.symbol.clone(),
        canonical_symbol: Some(company.symbol.clone()),
        canonical_exchange_mic: Some(MIC.to_string()),
        provider_id: Some(provider.clone()),
        provider_symbol: Some(company.symbol),
        short_name: company.name.clone(),
        long_name: company.name,
        exchange: "PSX".to_string(),
        exchange_mic: Some(MIC.to_string()),
        exchange_name: Some("PSX".to_string()),
        quote_type: if is_fund(company.sector.as_deref()) {
            "ETF"
        } else {
            "EQUITY"
        }
        .to_string(),
        type_display: String::new(),
        currency: Some("PKR".to_string()),
        currency_source: Some("provider".to_string()),
        data_source: Some(provider),
        quote_mode: Some("MARKET".to_string()),
        is_existing: false,
        existing_asset_id: None,
        exact_match: false,
        index: String::new(),
        score: if exact { 1_000_000.0 } else { 30_000.0 },
    }
}

/// The settings of an item whose search result came from a custom price source.
/// The app writes them this way itself, except for a result picked in its search.
pub fn custom_source_config(provider: &str) -> Option<serde_json::Value> {
    let code = provider.strip_prefix("CUSTOM:")?;
    Some(serde_json::json!({
        "preferred_provider": "CUSTOM_SCRAPER",
        "custom_provider_code": code,
    }))
}

/// Pakistani companies for the app's search. Empty while the feature is off, or
/// when PSX Lens does not answer, so the rest of the search is never held up.
pub async fn search(
    providers: Option<&dyn CustomProviderRepository>,
    query: &str,
) -> Vec<SymbolSearchResult> {
    let query = query.trim();
    let is_on = providers
        .and_then(|repo| repo.get_all().ok())
        .is_some_and(|all| all.iter().any(|p| p.id == PROVIDER_CODE && p.enabled));
    if !is_on || !(2..=60).contains(&query.chars().count()) {
        return vec![];
    }
    let found: Option<Found> = get("search", &[("q", query), ("limit", "8")]).await;
    found
        .map(|found| found.data)
        .unwrap_or_default()
        .into_iter()
        .map(|company| result(company, query))
        .collect()
}

#[derive(Deserialize)]
struct Bars {
    data: Vec<Bar>,
}

#[derive(Deserialize)]
struct Bar {
    date: NaiveDate,
    adjusted_close: Option<Decimal>,
}

/// Daily prices with bonus shares, rights and dividends taken out, oldest first.
/// A bonus issue lowers the price without anybody losing money.
pub async fn adjusted_closes(symbol: &str) -> Option<Vec<(NaiveDate, Decimal)>> {
    // Only plain symbols, as it becomes part of the address.
    if symbol.is_empty() || !symbol.chars().all(|c| c.is_ascii_alphanumeric()) {
        return None;
    }
    let bars: Bars = get(&format!("prices/{symbol}"), &[("limit", "300")]).await?;
    let mut days: Vec<_> = bars
        .data
        .into_iter()
        .filter_map(|bar| bar.adjusted_close.map(|close| (bar.date, close)))
        .collect();
    days.sort_by_key(|(day, _)| *day);
    (!days.is_empty()).then_some(days)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_company_becomes_a_search_result_of_this_source() {
        let found: Found = serde_json::from_str(
            r#"{"query":"mebl","count":2,"data":[
                {"symbol":"MEBL","name":"Meezan Bank Limited","sector":"COMMERCIAL BANKS","price":538.82},
                {"symbol":"MZNPETF","name":"Meezan Pakistan ETF","sector":"EXCHANGE TRADED FUNDS","price":null}]}"#,
        )
        .unwrap();
        let [bank, fund]: [SymbolSearchResult; 2] = found
            .data
            .into_iter()
            .map(|c| result(c, "mebl"))
            .collect::<Vec<_>>()
            .try_into()
            .unwrap();
        assert_eq!(bank.provider_id.as_deref(), Some("CUSTOM:psx-lens"));
        assert_eq!(bank.exchange_mic.as_deref(), Some("XKAR"));
        assert_eq!(bank.currency.as_deref(), Some("PKR"));
        assert!(bank.score > fund.score, "the exact symbol comes first");
        assert_eq!(
            (bank.quote_type.as_str(), fund.quote_type.as_str()),
            ("EQUITY", "ETF")
        );
    }

    #[test]
    fn a_picked_result_keeps_its_source() {
        let config = custom_source_config("CUSTOM:psx-lens").unwrap();
        assert_eq!(config["preferred_provider"], "CUSTOM_SCRAPER");
        assert_eq!(config["custom_provider_code"], "psx-lens");
        assert!(custom_source_config("YAHOO").is_none());
    }

    #[test]
    fn reads_adjusted_prices() {
        let bars: Bars = serde_json::from_str(
            r#"{"data":[{"date":"2026-12-22","close":100,"adjusted_close":83.33},
                        {"date":"2026-12-23","close":84.5,"adjusted_close":null}]}"#,
        )
        .unwrap();
        assert_eq!(
            bars.data[0].adjusted_close,
            Some(rust_decimal_macros::dec!(83.33))
        );
        assert_eq!(bars.data[1].adjusted_close, None);
    }

    #[tokio::test]
    async fn stays_silent_without_its_source() {
        assert!(search(None, "MEBL").await.is_empty());
        assert!(adjusted_closes("../me").await.is_none());
    }

    #[test]
    fn asks_for_the_whole_range() {
        let [latest, history]: [NewCustomProviderSource; 2] = sources().try_into().unwrap();
        assert!(latest.url.ends_with("/quotes/{SYMBOL}"));
        assert!(history.url.contains("{FROM}") && history.url.contains("limit="));
    }
}
