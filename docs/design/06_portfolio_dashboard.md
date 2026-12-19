# Design Analysis — Portfolio Dashboard (`mod_portfolio`)

## Visual References & Patterns Researched
- **Dark fintech portfolio layout:**
  - Deep obsidian canvas (`#0A0B0D`), elevated slate cards (`#14161A`), hairline borders (`#262A33`), tabular numbers for PKR currency alignment.
  - Top KPI strip: `Total Net Worth`, `Invested Capital`, `Dip Reserve %` (with cap warning badge), and `Active Alerts`.
  - Dual-track Target vs. Actual allocation bars per sleeve (`PSX Dividend Core`, `PSX Growth & Exporters`, `Gold`, `Bitcoin`) highlighting drift past the configured `±5%` band in amber.
  - Interactive Monthly Deposit Calculator (`PKR` input) showing exact 80/20 DCA buy recommendations in real time.
  - Dedicated Alerts & Triggers card with rolling drawdown Tier 1 / Tier 2 states and cooldown deduplication, paired with a Dividend Recycler and News & Summary feed.

## Decisions Applied in Harrbor
1. **Fully Configurable Rules:** Target weights, DCA/Dip Reserve split, Dip Reserve cap range, drift band, and Tier 1/2 drawdown percentages can all be edited live inside the expandable rules card.
2. **Zero Custody:** Strictly read-only calculations and alerts — never stores seed phrases, broker logins, or trading API keys.
3. **Neutral Financial Copy:** Clear rule descriptions and exact PKR figures without hype or noisy clutter.
