//! Dip alerts: a message when something falls a set percentage below its recent
//! high.
//!
//! The high counts from the day alerts were switched on for that item, and at
//! most a year back. So something that fell long ago does not raise an alert on
//! the first day. Each level is told once; a new high starts over.

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};

use chrono::{DateTime, Duration, NaiveDate, Utc};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::{Deserialize, Serialize};

use super::{features, gold, psx};
use crate::assets::{custom_provider_code, Asset, AssetServiceTrait, InstrumentType, QuoteMode};
use crate::errors::Result;
use crate::quotes::QuoteServiceTrait;
use crate::settings::SettingsServiceTrait;

const SETTINGS_KEY: &str = "harrbor_dip_settings";
/// Written by the background check only, so it never undoes a settings change.
const STATE_KEY: &str = "harrbor_dip_state";

const WINDOW_DAYS: i64 = 365;
/// Prices older than this say nothing about today.
const STALE_DAYS: i64 = 7;
const KEEP_ALERTS: usize = 100;
/// A stock that halves overnight was split, not sold off.
const SPLIT_RATIO: Decimal = dec!(0.55);

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Group {
    Stocks,
    Crypto,
    Gold,
}

/// Percentages below the recent high, for each group.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct DipSettings {
    pub levels: BTreeMap<Group, Vec<u8>>,
    /// Items without alerts.
    pub muted: BTreeSet<String>,
}

impl Default for DipSettings {
    fn default() -> Self {
        Self {
            levels: BTreeMap::from([
                (Group::Stocks, vec![10, 20]),
                (Group::Crypto, vec![15, 30]),
                (Group::Gold, vec![10, 20]),
            ]),
            muted: BTreeSet::new(),
        }
    }
}

impl DipSettings {
    /// Sorted, without repeats, between 1 and 90, and at most four a group. A
    /// group without levels has no alerts.
    fn tidy(mut self) -> Self {
        for (group, levels) in Self::default().levels {
            self.levels.entry(group).or_insert(levels);
        }
        for levels in self.levels.values_mut() {
            levels.retain(|level| (1..=90).contains(level));
            levels.sort_unstable();
            levels.dedup();
            levels.truncate(4);
        }
        self
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DipAlert {
    pub id: String,
    pub asset_id: String,
    pub name: String,
    pub level: u8,
    pub price: Decimal,
    pub high: Decimal,
    pub high_date: NaiveDate,
    pub currency: String,
    pub at: DateTime<Utc>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct DipState {
    /// The day each item was first watched.
    since: BTreeMap<String, NaiveDate>,
    /// Newest first.
    alerts: Vec<DipAlert>,
    checked_at: Option<DateTime<Utc>>,
}

/// An item and how far it is below its recent high, for the settings page.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Watched {
    pub asset_id: String,
    pub name: String,
    pub group: Group,
    pub muted: bool,
    pub currency: String,
    pub price: Option<Decimal>,
    pub high: Option<Decimal>,
    pub high_date: Option<NaiveDate>,
    /// Percent below the high, one decimal.
    pub drop: Option<Decimal>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DipOverview {
    pub settings: DipSettings,
    pub watched: Vec<Watched>,
    pub alerts: Vec<DipAlert>,
    pub checked_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct Position {
    price: Decimal,
    high: Decimal,
    high_date: NaiveDate,
}

impl Position {
    fn drop(&self) -> Decimal {
        (self.high - self.price) / self.high * dec!(100)
    }
}

/// Where the price stands against its high since `since`. `closes` is oldest
/// first. Nothing when the prices are missing or old.
fn position(
    closes: &[(NaiveDate, Decimal)],
    since: NaiveDate,
    today: NaiveDate,
    group: Group,
) -> Option<Position> {
    let start = since.max(today - Duration::days(WINDOW_DAYS));
    let (last_day, price) = *closes.last()?;
    if price <= Decimal::ZERO || (today - last_day).num_days() > STALE_DAYS {
        return None;
    }
    let mut high: Option<(NaiveDate, Decimal)> = None;
    let mut before: Option<Decimal> = None;
    for &(day, close) in closes {
        let split = group == Group::Stocks && before.is_some_and(|b| close < b * SPLIT_RATIO);
        before = Some(close);
        // The last price before the start counts as the price on that day.
        if split || day <= start || high.is_none_or(|(_, h)| close >= h) {
            high = Some((day.max(start), close));
        }
    }
    let (high_date, high) = high?;
    Some(Position {
        price,
        high,
        high_date,
    })
}

/// The level to tell, if there is a new one.
fn new_level(now: &Position, levels: &[u8], last: Option<&DipAlert>) -> Option<u8> {
    let level = levels
        .iter()
        .copied()
        .filter(|level| now.drop() >= Decimal::from(*level))
        .max()?;
    let told = last.is_some_and(|last| {
        // The same fall: there was no new high since.
        now.high <= last.high && level <= last.level
    });
    (!told).then_some(level)
}

fn group_of(asset: &Asset) -> Option<Group> {
    if !asset.is_active || asset.quote_mode != QuoteMode::Market {
        return None;
    }
    if custom_provider_code(asset).as_deref() == Some(gold::PROVIDER_CODE) {
        return Some(Group::Gold);
    }
    match asset.instrument_type {
        Some(InstrumentType::Equity) => Some(Group::Stocks),
        Some(InstrumentType::Crypto) => Some(Group::Crypto),
        Some(InstrumentType::Metal) => Some(Group::Gold),
        _ => None,
    }
}

/// The same position from prices without bonus shares and dividends, where
/// there are any.
async fn without_bonus(asset: &Asset, since: NaiveDate, today: NaiveDate) -> Option<Position> {
    if custom_provider_code(asset).as_deref() != Some(psx::PROVIDER_CODE) {
        return None;
    }
    let days = psx::adjusted_closes(asset.instrument_symbol.as_deref()?).await?;
    position(&days, since, today, Group::Stocks)
}

fn name_of(asset: &Asset) -> String {
    [&asset.name, &asset.display_code, &asset.instrument_symbol]
        .into_iter()
        .flatten()
        .find(|name| !name.trim().is_empty())
        .cloned()
        .unwrap_or_else(|| "Unnamed".to_string())
}

/// The services a check reads from.
pub struct DipCheck<'a> {
    pub settings: &'a dyn SettingsServiceTrait,
    pub assets: &'a (dyn AssetServiceTrait + Send + Sync),
    pub quotes: &'a (dyn QuoteServiceTrait + Send + Sync),
}

struct Item {
    asset: Asset,
    group: Group,
    position: Option<Position>,
}

impl DipCheck<'_> {
    fn items(&self, since: &BTreeMap<String, NaiveDate>, today: NaiveDate) -> Result<Vec<Item>> {
        let assets: Vec<(Asset, Group)> = self
            .assets
            .get_assets()?
            .into_iter()
            .filter_map(|asset| group_of(&asset).map(|group| (asset, group)))
            .collect();
        let ids: HashSet<String> = assets.iter().map(|(asset, _)| asset.id.clone()).collect();
        let mut closes: HashMap<String, Vec<(NaiveDate, Decimal)>> = HashMap::new();
        if !ids.is_empty() {
            let from = today - Duration::days(WINDOW_DAYS + STALE_DAYS);
            for quote in self.quotes.get_quotes_in_range(&ids, from, today)? {
                closes
                    .entry(quote.asset_id.clone())
                    .or_default()
                    .push((quote.timestamp.date_naive(), quote.close));
            }
        }
        Ok(assets
            .into_iter()
            .map(|(asset, group)| {
                let mut days = closes.remove(&asset.id).unwrap_or_default();
                days.sort_by_key(|(day, _)| *day);
                let since = since.get(&asset.id).copied().unwrap_or(today);
                Item {
                    position: position(&days, since, today, group),
                    asset,
                    group,
                }
            })
            .collect())
    }

    pub fn overview(&self, today: NaiveDate) -> Result<DipOverview> {
        let settings = get_settings(self.settings)?;
        let state: DipState = super::load(self.settings, STATE_KEY)?;
        let mut watched: Vec<Watched> = self
            .items(&state.since, today)?
            .into_iter()
            .map(|item| Watched {
                name: name_of(&item.asset),
                group: item.group,
                muted: settings.muted.contains(&item.asset.id),
                currency: item.asset.quote_ccy.clone(),
                price: item.position.as_ref().map(|p| p.price),
                high: item.position.as_ref().map(|p| p.high),
                high_date: item.position.as_ref().map(|p| p.high_date),
                drop: item.position.as_ref().map(|p| p.drop().round_dp(1)),
                asset_id: item.asset.id,
            })
            .collect();
        watched.sort_by(|a, b| (a.group, &a.name).cmp(&(b.group, &b.name)));
        Ok(DipOverview {
            settings,
            watched,
            alerts: state.alerts,
            checked_at: state.checked_at,
        })
    }

    /// Looks at every item once and returns the new alerts. Uses saved prices
    /// only, so it costs nothing at the price sources.
    pub async fn run(&self, now: DateTime<Utc>) -> Result<Vec<DipAlert>> {
        if !features::is_running(self.settings, features::DIP_ALERTS) {
            return Ok(vec![]);
        }
        let today = now.date_naive();
        let settings = get_settings(self.settings)?;
        let mut state: DipState = super::load(self.settings, STATE_KEY)?;
        let mut fresh = Vec::new();
        for item in self.items(&state.since, today)? {
            let id = item.asset.id.clone();
            state.since.entry(id.clone()).or_insert(today);
            let Some(position) = item.position else {
                continue;
            };
            if settings.muted.contains(&id) {
                continue;
            }
            let levels = settings.levels.get(&item.group).map_or(&[][..], |l| l);
            let last = state.alerts.iter().find(|alert| alert.asset_id == id);
            let mut found = new_level(&position, levels, last);
            if found.is_some() {
                // Looks like a dip. Bonus shares lower a price too, so look again
                // at prices without them before saying so.
                if let Some(checked) = without_bonus(&item.asset, state.since[&id], today).await {
                    found = new_level(&checked, levels, last);
                }
            }
            if let Some(level) = found {
                fresh.push(DipAlert {
                    id: format!("{}-{id}-{level}", now.timestamp()),
                    name: name_of(&item.asset),
                    asset_id: id,
                    level,
                    price: position.price,
                    high: position.high,
                    high_date: position.high_date,
                    currency: item.asset.quote_ccy,
                    at: now,
                });
            }
        }
        state.alerts.splice(0..0, fresh.iter().cloned());
        state.alerts.truncate(KEEP_ALERTS);
        state.checked_at = Some(now);
        super::save(self.settings, STATE_KEY, &state).await?;
        Ok(fresh)
    }
}

pub fn get_settings(settings: &dyn SettingsServiceTrait) -> Result<DipSettings> {
    Ok(super::load::<DipSettings>(settings, SETTINGS_KEY)?.tidy())
}

pub async fn set_settings(
    settings: &dyn SettingsServiceTrait,
    value: DipSettings,
) -> Result<DipSettings> {
    let value = value.tidy();
    super::save(settings, SETTINGS_KEY, &value).await?;
    Ok(value)
}

/// Newest first. Empty while the feature is off.
pub fn alerts(settings: &dyn SettingsServiceTrait) -> Result<Vec<DipAlert>> {
    if !features::is_running(settings, features::DIP_ALERTS) {
        return Ok(vec![]);
    }
    Ok(super::load::<DipState>(settings, STATE_KEY)?.alerts)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn day(n: i64) -> NaiveDate {
        NaiveDate::from_ymd_opt(2026, 1, 1).unwrap() + Duration::days(n)
    }

    fn closes(prices: &[i64]) -> Vec<(NaiveDate, Decimal)> {
        prices
            .iter()
            .enumerate()
            .map(|(i, p)| (day(i as i64), Decimal::from(*p)))
            .collect()
    }

    fn at(prices: &[i64], since: i64, group: Group) -> Option<Position> {
        let last = prices.len() as i64 - 1;
        position(&closes(prices), day(since), day(last), group)
    }

    fn told(level: u8, high: i64) -> DipAlert {
        DipAlert {
            id: String::new(),
            asset_id: String::new(),
            name: String::new(),
            level,
            price: dec!(1),
            high: Decimal::from(high),
            high_date: day(0),
            currency: String::new(),
            at: Utc::now(),
        }
    }

    #[test]
    fn a_fall_before_alerts_were_on_does_not_count() {
        let p = at(&[200, 100, 95], 1, Group::Crypto).unwrap();
        assert_eq!((p.high, p.high_date), (dec!(100), day(1)));
        assert_eq!(p.drop(), dec!(5));
        assert_eq!(new_level(&p, &[10, 20], None), None);
        // On a day without a price, the last one before it is the start.
        let p = position(&closes(&[200, 100]), day(3), day(3), Group::Crypto).unwrap();
        assert_eq!((p.high, p.high_date), (dec!(100), day(3)));
    }

    #[test]
    fn tells_each_level_once_and_starts_over_after_a_new_high() {
        let levels = [10, 20];
        let p = at(&[100, 90], 0, Group::Gold).unwrap();
        assert_eq!(
            new_level(&p, &levels, None),
            Some(10),
            "exactly at the level"
        );
        assert_eq!(new_level(&p, &levels, Some(&told(10, 100))), None);
        let p = at(&[100, 90, 95, 79], 0, Group::Gold).unwrap();
        assert_eq!(new_level(&p, &levels, Some(&told(10, 100))), Some(20));
        assert_eq!(new_level(&p, &levels, None), Some(20), "only the deepest");
        let p = at(&[100, 79, 89], 0, Group::Gold).unwrap();
        assert_eq!(
            new_level(&p, &levels, Some(&told(20, 100))),
            None,
            "on the way up"
        );
        let p = at(&[100, 79, 110, 98], 0, Group::Gold).unwrap();
        assert_eq!(new_level(&p, &levels, Some(&told(20, 100))), Some(10));
        assert_eq!(new_level(&p, &[], None), None, "a group without levels");
    }

    #[test]
    fn a_split_is_not_a_dip() {
        let p = at(&[1000, 1010, 101, 100], 0, Group::Stocks).unwrap();
        assert_eq!(p.high, dec!(101));
        let p = at(&[1000, 400], 0, Group::Crypto).unwrap();
        assert_eq!(p.drop(), dec!(60), "crypto really can do this");
    }

    #[test]
    fn old_or_missing_prices_say_nothing() {
        assert_eq!(position(&[], day(0), day(0), Group::Gold), None);
        assert_eq!(
            position(&closes(&[100, 50]), day(0), day(9), Group::Gold),
            None
        );
        assert!(position(&closes(&[100, 50]), day(0), day(8), Group::Gold).is_some());
        assert_eq!(at(&[100, 0], 0, Group::Gold), None);
    }

    #[test]
    fn a_high_older_than_a_year_is_forgotten() {
        let mut prices = vec![100i64; 400];
        prices[0] = 500;
        let p = at(&prices, 0, Group::Gold).unwrap();
        assert_eq!(p.high, dec!(100));
    }

    #[test]
    fn settings_are_tidied() {
        let settings = DipSettings {
            levels: BTreeMap::from([
                (Group::Stocks, vec![20, 0, 10, 20, 95]),
                (Group::Crypto, vec![]),
            ]),
            ..Default::default()
        }
        .tidy();
        assert_eq!(settings.levels[&Group::Stocks], [10, 20]);
        assert!(
            settings.levels[&Group::Crypto].is_empty(),
            "switched off on purpose"
        );
        assert_eq!(settings.levels[&Group::Gold], [10, 20], "filled in");
        let json = serde_json::to_string(&settings).unwrap();
        assert!(json.contains(r#""stocks":[10,20]"#), "{json}");
        assert_eq!(
            serde_json::from_str::<DipSettings>(&json).unwrap(),
            settings
        );
    }
}
