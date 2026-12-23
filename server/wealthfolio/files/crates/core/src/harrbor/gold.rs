//! Gold by the tola, in rupees or any other currency.
//!
//! The price is the world gold price times the exchange rate, for the weight in
//! the symbol, plus a local adjustment. It is an ordinary price source of the
//! app, so it is listed with the others under Market data, and the adjustment
//! is the source's own `factor`.

use std::collections::BTreeMap;

use chrono::{DateTime, NaiveDate, NaiveTime, TimeZone, Utc};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use wealthfolio_market_data::errors::MarketDataError;
use wealthfolio_market_data::{
    MarketDataProvider, ProviderInstrument, Quote as MarketQuote, QuoteContext, YahooProvider,
};

use crate::custom_provider::{CustomProviderSource, NewCustomProviderSource};
use crate::quotes::constants::DATA_SOURCE_CUSTOM_SCRAPER;

/// Code of the price source.
pub const PROVIDER_CODE: &str = "harrbor-gold";
pub const TOLA_SYMBOL: &str = "GOLD-TOLA";

const TROY_OUNCE_GRAMS: Decimal = dec!(31.1034768);
const TOLA_GRAMS: Decimal = dec!(11.6638038);
/// Gold futures in US dollars per troy ounce.
const GOLD: &str = "GC=F";

/// Weight a symbol stands for, in grams.
fn grams(symbol: &str) -> Option<Decimal> {
    match symbol {
        TOLA_SYMBOL => Some(TOLA_GRAMS),
        "GOLD-10G" => Some(dec!(10)),
        "GOLD-G" => Some(dec!(1)),
        "GOLD-OZ" => Some(TROY_OUNCE_GRAMS),
        _ => None,
    }
}

/// Largest adjustment either way, in percent.
pub const MAX_ADJUSTMENT: Decimal = dec!(50);

pub fn factor_from_adjustment(percent: Decimal) -> Decimal {
    dec!(1) + percent.clamp(-MAX_ADJUSTMENT, MAX_ADJUSTMENT) / dec!(100)
}

pub fn adjustment_from_factor(factor: Decimal) -> Decimal {
    ((factor - dec!(1)) * dec!(100)).round_dp(2)
}

/// The adjustment that turns the current `price` (which already includes
/// `factor`) into the `local` price somebody was quoted.
pub fn adjustment_for_local_price(
    local: Decimal,
    price: Decimal,
    factor: Decimal,
) -> Option<Decimal> {
    if local <= Decimal::ZERO || price <= Decimal::ZERO || factor <= Decimal::ZERO {
        return None;
    }
    let adjustment = adjustment_from_factor(local * factor / price);
    (adjustment.abs() <= MAX_ADJUSTMENT).then_some(adjustment)
}

/// The two rows the app keeps for a price source.
pub fn sources(factor: Decimal) -> Vec<NewCustomProviderSource> {
    use rust_decimal::prelude::ToPrimitive;
    ["latest", "historical"]
        .into_iter()
        .map(|kind| NewCustomProviderSource {
            kind: kind.to_string(),
            format: "json".to_string(),
            // Where the numbers come from. They are read through the app's own
            // Yahoo connection, see `quotes`.
            url: "https://finance.yahoo.com/quote/GC=F/".to_string(),
            price_path: "$".to_string(),
            factor: factor.to_f64(),
            ..Default::default()
        })
        .collect()
}

/// Day by day: gold in dollars, the day's exchange rate (or the last one before
/// it, as currency markets close on other days), the weight and the factor.
fn combine(
    gold: &BTreeMap<NaiveDate, Decimal>,
    rates: Option<&BTreeMap<NaiveDate, Decimal>>,
    grams: Decimal,
    factor: Decimal,
) -> Vec<(NaiveDate, Decimal)> {
    gold.iter()
        .filter_map(|(day, ounce)| {
            let rate = match rates {
                None => dec!(1),
                Some(rates) => *rates.range(..=*day).next_back()?.1,
            };
            let price = ounce / TROY_OUNCE_GRAMS * grams * rate * factor;
            (price > Decimal::ZERO).then(|| (*day, price.round_dp(2)))
        })
        .collect()
}

fn failed(message: impl Into<String>) -> MarketDataError {
    MarketDataError::ProviderError {
        provider: DATA_SOURCE_CUSTOM_SCRAPER.to_string(),
        message: message.into(),
    }
}

async fn daily(
    yahoo: &YahooProvider,
    context: &QuoteContext,
    symbol: &str,
    start: DateTime<Utc>,
    end: DateTime<Utc>,
) -> Result<BTreeMap<NaiveDate, Decimal>, MarketDataError> {
    let instrument = ProviderInstrument::EquitySymbol {
        symbol: symbol.into(),
    };
    Ok(yahoo
        .get_historical_quotes(context, instrument, start, end)
        .await?
        .into_iter()
        .filter(|quote| quote.close > Decimal::ZERO)
        .map(|quote| (quote.timestamp.date_naive(), quote.close))
        .collect())
}

/// Prices for `symbol`, one per day, oldest first.
pub async fn quotes(
    source: &CustomProviderSource,
    context: &QuoteContext,
    symbol: &str,
    currency: &str,
    from: Option<&str>,
    to: Option<&str>,
) -> Result<Vec<MarketQuote>, MarketDataError> {
    let grams = grams(symbol).ok_or_else(|| failed(format!("No gold weight in '{symbol}'")))?;
    let factor = source
        .factor
        .and_then(Decimal::from_f64_retain)
        .unwrap_or(dec!(1));
    let day = |text: Option<&str>| {
        text.and_then(|text| NaiveDate::parse_from_str(text, "%Y-%m-%d").ok())
            .map(|day| Utc.from_utc_datetime(&day.and_time(NaiveTime::MIN)))
    };
    let end = day(to).map_or_else(Utc::now, |end| end + chrono::Duration::days(1));
    let start = day(from).unwrap_or_else(|| Utc::now() - chrono::Duration::days(7));

    let yahoo = YahooProvider::new().await?;
    let gold = daily(&yahoo, context, GOLD, start, end).await?;
    let currency = currency.to_uppercase();
    let rates = if currency == "USD" {
        None
    } else {
        // Enough days before the start to have a rate for the first one.
        let earlier = start - chrono::Duration::days(10);
        Some(daily(&yahoo, context, &format!("{currency}=X"), earlier, end).await?)
    };

    let mut days = combine(&gold, rates.as_ref(), grams, factor);
    if from.is_none() {
        // Asked for the latest price only.
        days = days.pop().into_iter().collect();
    }
    if days.is_empty() {
        return Err(failed(format!(
            "No gold price for '{symbol}' in {currency}"
        )));
    }
    let name = format!("{DATA_SOURCE_CUSTOM_SCRAPER}:{PROVIDER_CODE}");
    Ok(days
        .into_iter()
        .map(|(day, price)| {
            let time = Utc.from_utc_datetime(&day.and_time(NaiveTime::MIN));
            MarketQuote::new(time, price, currency.clone(), name.clone())
        })
        .collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn day(text: &str) -> NaiveDate {
        text.parse().unwrap()
    }

    #[test]
    fn a_tola_is_three_eighths_of_an_ounce() {
        let gold = BTreeMap::from([(day("2026-12-23"), dec!(4000))]);
        let rates = BTreeMap::from([(day("2026-12-23"), dec!(280))]);
        let price = combine(&gold, Some(&rates), TOLA_GRAMS, dec!(1));
        assert_eq!(price, [(day("2026-12-23"), dec!(420000.00))]);
        let adjusted = combine(
            &gold,
            Some(&rates),
            TOLA_GRAMS,
            factor_from_adjustment(dec!(2)),
        );
        assert_eq!(adjusted[0].1, dec!(428400.00));
        let dollars = combine(&gold, None, TROY_OUNCE_GRAMS, dec!(1));
        assert_eq!(dollars[0].1, dec!(4000.00));
    }

    #[test]
    fn uses_the_last_rate_before_a_day_without_one() {
        let gold = BTreeMap::from([
            (day("2026-12-18"), dec!(31.1034768)),
            (day("2026-12-21"), dec!(31.1034768)),
        ]);
        let rates = BTreeMap::from([(day("2026-12-20"), dec!(300))]);
        let days = combine(&gold, Some(&rates), dec!(1), dec!(1));
        assert_eq!(
            days,
            [(day("2026-12-21"), dec!(300.00))],
            "no rate yet on the 18th"
        );
    }

    #[test]
    fn works_out_the_adjustment_from_a_local_price() {
        // Without an adjustment the price is 420,000; the shop says 430,500.
        assert_eq!(
            adjustment_for_local_price(dec!(430500), dec!(420000), dec!(1)),
            Some(dec!(2.50))
        );
        // The same shop price again, now that the 2.5% is included.
        assert_eq!(
            adjustment_for_local_price(dec!(430500), dec!(430500), dec!(1.025)),
            Some(dec!(2.50))
        );
        assert_eq!(
            adjustment_for_local_price(dec!(0), dec!(420000), dec!(1)),
            None
        );
        assert_eq!(
            adjustment_for_local_price(dec!(5), dec!(420000), dec!(1)),
            None,
            "a typing mistake"
        );
    }

    #[test]
    fn knows_only_its_own_symbols() {
        assert_eq!(grams("GOLD-10G"), Some(dec!(10)));
        assert_eq!(grams("GOLD"), None);
        assert_eq!(factor_from_adjustment(dec!(900)), dec!(1.5));
        assert_eq!(sources(dec!(1.02)).len(), 2);
    }
}
