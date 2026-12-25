//! Features Harrbor adds to this private copy of the app. They are not part of
//! the official Wealthfolio.
//!
//! Every feature has a switch. Switching one off stops its work and hides its
//! controls, and never deletes what it saved.

pub mod dips;
pub mod features;
pub mod gold;
pub mod live_prices;
pub mod psx;

use serde::{de::DeserializeOwned, Serialize};

use crate::errors::Result;
use crate::settings::SettingsServiceTrait;

/// Reads a saved value; anything missing or unreadable is the default.
pub(crate) fn load<T: DeserializeOwned + Default>(
    settings: &dyn SettingsServiceTrait,
    key: &str,
) -> Result<T> {
    Ok(settings
        .get_setting_value(key)?
        .and_then(|value| serde_json::from_str(&value).ok())
        .unwrap_or_default())
}

pub(crate) async fn save<T: Serialize>(
    settings: &dyn SettingsServiceTrait,
    key: &str,
    value: &T,
) -> Result<()> {
    let value = serde_json::to_string(value)
        .map_err(|e| crate::Error::Unexpected(format!("Could not save {key}: {e}")))?;
    settings.set_setting_value(key, &value).await
}
