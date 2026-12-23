import type { HarrborFeatureId } from "@/features/harrbor/api";

export const FEATURE_TEXT: Record<
  HarrborFeatureId,
  { name: string; about: string }
> = {
  live_prices: {
    name: "Frequent price updates",
    about:
      "Refreshes prices every few minutes. Without it, prices refresh every six hours.",
  },
  gold_tola: {
    name: "Gold by the tola",
    about:
      "Follows the world gold price in your currency, with a local adjustment.",
  },
  dip_alerts: {
    name: "Dip alerts",
    about: "Sends a notification when something falls below its recent high.",
  },
  deposit_split: {
    name: "Monthly deposit split",
    about:
      "Splits a deposit into a part to invest and a part kept for dips, in the allocation worksheet.",
  },
};

export const namesOf = (ids: HarrborFeatureId[]) =>
  ids.map((id) => FEATURE_TEXT[id]?.name ?? id).join(" and ");
