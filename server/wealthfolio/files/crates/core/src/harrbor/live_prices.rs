//! How often prices are refreshed. The app itself does it every six hours.

use serde::{Deserialize, Serialize};

use super::features;
use crate::errors::Result;
use crate::settings::SettingsServiceTrait;

const KEY: &str = "harrbor_live_prices";
/// Shorter than this risks being refused by the free price sources.
pub const MIN_MINUTES: u32 = 5;
pub const MAX_MINUTES: u32 = 360;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct LivePrices {
    pub minutes: u32,
}

impl Default for LivePrices {
    fn default() -> Self {
        Self { minutes: 15 }
    }
}

impl LivePrices {
    fn within_limits(self) -> Self {
        Self {
            minutes: self.minutes.clamp(MIN_MINUTES, MAX_MINUTES),
        }
    }
}

pub fn get(settings: &dyn SettingsServiceTrait) -> Result<LivePrices> {
    Ok(super::load::<LivePrices>(settings, KEY)?.within_limits())
}

pub async fn set(settings: &dyn SettingsServiceTrait, value: LivePrices) -> Result<LivePrices> {
    let value = value.within_limits();
    super::save(settings, KEY, &value).await?;
    Ok(value)
}

/// Minutes between refreshes, or `None` while the feature is off.
pub fn interval(settings: &dyn SettingsServiceTrait) -> Option<u32> {
    features::is_running(settings, features::LIVE_PRICES)
        .then(|| get(settings).unwrap_or_default().minutes)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stays_within_limits() {
        for (asked, used) in [(0, 5), (5, 5), (15, 15), (100_000, 360)] {
            assert_eq!(LivePrices { minutes: asked }.within_limits().minutes, used);
        }
    }
}
