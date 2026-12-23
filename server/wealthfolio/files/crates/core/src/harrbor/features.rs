//! The switches, and what each feature relies on.

use std::collections::BTreeSet;

use serde::{Deserialize, Serialize};

use crate::errors::{Error, Result, ValidationError};
use crate::settings::SettingsServiceTrait;

const KEY: &str = "harrbor_features";

pub const LIVE_PRICES: &str = "live_prices";
pub const PSX_PRICES: &str = "psx_prices";
pub const GOLD_TOLA: &str = "gold_tola";
pub const DIP_ALERTS: &str = "dip_alerts";
pub const DEPOSIT_SPLIT: &str = "deposit_split";

/// A feature and its links to others.
pub struct Feature {
    pub id: &'static str,
    /// It cannot work without these.
    pub needs: &'static [&'static str],
    /// It loses a part without these, and the rest carries on.
    pub better_with: &'static [&'static str],
}

pub const FEATURES: &[Feature] = &[
    Feature {
        id: LIVE_PRICES,
        needs: &[],
        better_with: &[],
    },
    Feature {
        id: PSX_PRICES,
        needs: &[],
        better_with: &[LIVE_PRICES],
    },
    Feature {
        id: GOLD_TOLA,
        needs: &[],
        better_with: &[],
    },
    Feature {
        id: DIP_ALERTS,
        needs: &[],
        better_with: &[LIVE_PRICES, PSX_PRICES, GOLD_TOLA],
    },
    Feature {
        id: DEPOSIT_SPLIT,
        needs: &[],
        better_with: &[],
    },
];

/// Features whose change to the app's own code did not fit this version. Filled
/// in by the build, one per line; they are not offered.
const MISSING: &str = include_str!("missing.txt");

fn is_missing(id: &str) -> bool {
    MISSING.lines().any(|line| line.trim() == id)
}

/// What is switched off. Everything else is on, so a feature added later
/// starts on.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct Switches {
    pub off: BTreeSet<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FeatureStatus {
    pub id: &'static str,
    /// The switch itself.
    pub on: bool,
    /// On, but stopped until these are on again.
    pub paused_by: Vec<&'static str>,
    /// Working without these parts.
    pub without: Vec<&'static str>,
}

/// What switching a feature off does to the others.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OffEffect {
    pub stops: Vec<&'static str>,
    pub loses_a_part: Vec<&'static str>,
}

/// True when the switch is on and so is everything it needs, all the way down.
fn runs(features: &[Feature], switches: &Switches, id: &str) -> bool {
    !switches.off.contains(id)
        && features
            .iter()
            .find(|f| f.id == id)
            .is_some_and(|f| f.needs.iter().all(|need| runs(features, switches, need)))
}

fn status_of(features: &[Feature], switches: &Switches) -> Vec<FeatureStatus> {
    let missing = |ids: &[&'static str]| -> Vec<&'static str> {
        ids.iter()
            .copied()
            .filter(|id| !runs(features, switches, id))
            .collect()
    };
    features
        .iter()
        .map(|f| {
            let on = !switches.off.contains(f.id);
            let paused_by = if on { missing(f.needs) } else { vec![] };
            FeatureStatus {
                id: f.id,
                on,
                without: if on && paused_by.is_empty() {
                    missing(f.better_with)
                } else {
                    vec![]
                },
                paused_by,
            }
        })
        .collect()
}

fn effect_of(features: &[Feature], switches: &Switches, id: &str) -> OffEffect {
    let mut after = switches.clone();
    after.off.insert(id.to_string());
    let mut effect = OffEffect::default();
    for f in features.iter().filter(|f| f.id != id) {
        let before = runs(features, switches, f.id);
        if before && !runs(features, &after, f.id) {
            effect.stops.push(f.id);
        } else if before
            && f.better_with
                .iter()
                .any(|part| runs(features, switches, part) && !runs(features, &after, part))
        {
            effect.loses_a_part.push(f.id);
        }
    }
    effect
}

fn known(id: &str) -> Result<()> {
    if FEATURES.iter().any(|f| f.id == id && !is_missing(f.id)) {
        return Ok(());
    }
    Err(Error::Validation(ValidationError::InvalidInput(format!(
        "There is no feature called {id}"
    ))))
}

/// The saved switches; a missing feature counts as off.
fn saved(settings: &dyn SettingsServiceTrait) -> Result<Switches> {
    let mut switches: Switches = super::load(settings, KEY)?;
    let missing = FEATURES.iter().filter(|f| is_missing(f.id));
    switches.off.extend(missing.map(|f| f.id.to_string()));
    Ok(switches)
}

pub fn statuses(settings: &dyn SettingsServiceTrait) -> Result<Vec<FeatureStatus>> {
    let mut all = status_of(FEATURES, &saved(settings)?);
    all.retain(|feature| !is_missing(feature.id));
    for feature in &mut all {
        feature.without.retain(|id| !is_missing(id));
    }
    Ok(all)
}

pub fn is_running(settings: &dyn SettingsServiceTrait, id: &str) -> bool {
    saved(settings).is_ok_and(|switches| runs(FEATURES, &switches, id))
}

pub fn off_effect(settings: &dyn SettingsServiceTrait, id: &str) -> Result<OffEffect> {
    known(id)?;
    Ok(effect_of(FEATURES, &saved(settings)?, id))
}

pub async fn switch(settings: &dyn SettingsServiceTrait, id: &str, on: bool) -> Result<()> {
    known(id)?;
    let mut switches: Switches = super::load(settings, KEY)?;
    if on {
        switches.off.remove(id);
    } else {
        switches.off.insert(id.to_string());
    }
    super::save(settings, KEY, &switches).await
}

#[cfg(test)]
mod tests {
    use super::*;

    // B needs A, C works better with A, D needs B.
    const SAMPLE: &[Feature] = &[
        Feature {
            id: "a",
            needs: &[],
            better_with: &[],
        },
        Feature {
            id: "b",
            needs: &["a"],
            better_with: &[],
        },
        Feature {
            id: "c",
            needs: &[],
            better_with: &["a"],
        },
        Feature {
            id: "d",
            needs: &["b"],
            better_with: &[],
        },
        Feature {
            id: "e",
            needs: &[],
            better_with: &[],
        },
    ];

    fn off(ids: &[&str]) -> Switches {
        Switches {
            off: ids.iter().map(|id| id.to_string()).collect(),
        }
    }

    fn of<'a>(all: &'a [FeatureStatus], id: &str) -> &'a FeatureStatus {
        all.iter().find(|f| f.id == id).unwrap()
    }

    #[test]
    fn warns_about_everything_that_relies_on_it() {
        let effect = effect_of(SAMPLE, &off(&[]), "a");
        assert_eq!(effect.stops, ["b", "d"]);
        assert_eq!(effect.loses_a_part, ["c"]);
        assert_eq!(effect_of(SAMPLE, &off(&[]), "e"), OffEffect::default());
        // Already off: nothing more to lose.
        assert_eq!(
            effect_of(SAMPLE, &off(&["b", "c"]), "a"),
            OffEffect::default()
        );
    }

    #[test]
    fn the_rest_keeps_working_and_comes_back() {
        let all = status_of(SAMPLE, &off(&["a"]));
        assert!(!of(&all, "a").on);
        assert_eq!(of(&all, "b").paused_by, ["a"]);
        assert!(of(&all, "b").on, "its own switch is untouched");
        assert_eq!(of(&all, "c").without, ["a"]);
        assert!(of(&all, "c").paused_by.is_empty());
        assert_eq!(of(&all, "d").paused_by, ["b"]);
        assert!(of(&all, "e").on && of(&all, "e").without.is_empty());

        for f in status_of(SAMPLE, &off(&[])) {
            assert!(f.on && f.paused_by.is_empty() && f.without.is_empty());
        }
    }

    #[test]
    fn the_real_list_only_links_to_real_features() {
        for f in FEATURES {
            for other in f.needs.iter().chain(f.better_with) {
                assert!(FEATURES.iter().any(|x| x.id == *other), "{other}");
                assert_ne!(f.id, *other);
            }
        }
    }
}
