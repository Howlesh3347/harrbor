import { profileFetch } from "@/features/profiles/session";

/**
 * Features Harrbor adds to this private copy of the app. They are not part of
 * the official Wealthfolio.
 */
export type HarrborFeatureId =
  "live_prices" | "psx_prices" | "gold_tola" | "dip_alerts" | "deposit_split";

export interface HarrborFeature {
  id: HarrborFeatureId;
  on: boolean;
  pausedBy: HarrborFeatureId[];
  without: HarrborFeatureId[];
}

export interface OffEffect {
  stops: HarrborFeatureId[];
  losesAPart: HarrborFeatureId[];
}

export interface GoldView {
  adjustment: string;
  assetId: string | null;
  currency: string | null;
  price: string | null;
  priceDate: string | null;
}

export type DipGroup = "stocks" | "crypto" | "gold";

export interface DipSettings {
  levels: Record<DipGroup, number[]>;
  muted: string[];
}

export interface DipOverview {
  settings: DipSettings;
  watched: {
    assetId: string;
    name: string;
    group: DipGroup;
    muted: boolean;
    currency: string;
    price: string | null;
    high: string | null;
    highDate: string | null;
    drop: string | null;
  }[];
  alerts: {
    id: string;
    name: string;
    level: number;
    price: string;
    high: string;
    currency: string;
    at: string;
  }[];
  checkedAt: string | null;
}

async function call<T>(
  path: string,
  method = "GET",
  body?: unknown,
): Promise<T> {
  const response = await profileFetch(`/api/v1/harrbor/${path}`, {
    method,
    headers:
      body === undefined ? undefined : { "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
    credentials: "same-origin",
  });
  if (!response.ok) throw new Error(`HTTP ${response.status}`);
  return (await response.json()) as T;
}

export const harrborApi = {
  features: () => call<HarrborFeature[]>("features"),
  switchFeature: (id: HarrborFeatureId, on: boolean) =>
    call<HarrborFeature[]>(`features/${id}`, "PUT", { on }),
  offEffect: (id: HarrborFeatureId) =>
    call<OffEffect>(`features/${id}/off-effect`),
  livePrices: () => call<{ minutes: number }>("live-prices"),
  setLivePrices: (minutes: number) =>
    call<{ minutes: number }>("live-prices", "PUT", { minutes }),
  gold: () => call<GoldView>("gold"),
  setGold: (adjustment: number, currency: string) =>
    call<GoldView>("gold", "PUT", { adjustment, currency }),
  matchLocalPrice: (localPrice: number) =>
    call<GoldView>("gold/local-price", "POST", { localPrice }),
  dips: () => call<DipOverview>("dips"),
  setDips: (settings: DipSettings) =>
    call<DipOverview>("dips", "PUT", settings),
};
