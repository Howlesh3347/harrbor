import { DepositSplitRow } from "@/features/harrbor/deposit-split-row";
import type { Account } from "@/lib/types";
import { render, screen, waitFor, within } from "@/test/render";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import userEvent from "@testing-library/user-event";
import { MemoryRouter } from "react-router-dom";
import { beforeEach, describe, expect, it, vi } from "vitest";

const api = vi.hoisted(() => ({
  features: vi.fn(),
  switchFeature: vi.fn(),
  offEffect: vi.fn(),
  livePrices: vi.fn(),
  setLivePrices: vi.fn(),
  gold: vi.fn(),
  setGold: vi.fn(),
  matchLocalPrice: vi.fn(),
  dips: vi.fn(),
  setDips: vi.fn(),
}));
vi.mock("@/features/harrbor/api", () => ({ harrborApi: api }));
vi.mock("@/lib/settings-provider", () => ({
  useSettingsContext: () => ({ settings: { baseCurrency: "PKR" } }),
}));

import HarrborFeaturesPage from "./harrbor-features-page";

const feature = (id: string, part = {}) => ({
  id,
  on: true,
  pausedBy: [],
  without: [],
  ...part,
});
const all = () =>
  ["live_prices", "gold_tola", "dip_alerts", "deposit_split"].map((id) =>
    feature(id),
  );
const show = (ui: React.ReactElement) =>
  render(
    <QueryClientProvider client={new QueryClient()}>
      <MemoryRouter>{ui}</MemoryRouter>
    </QueryClientProvider>,
  );

beforeEach(() => {
  vi.clearAllMocks();
  localStorage.clear();
  api.features.mockResolvedValue(all());
  api.livePrices.mockResolvedValue({ minutes: 15 });
  api.gold.mockResolvedValue({
    adjustment: "2.5",
    assetId: "g",
    currency: "PKR",
    price: "430500",
    priceDate: "2026-12-23",
  });
  api.dips.mockResolvedValue({
    settings: {
      levels: { stocks: [10, 20], crypto: [15, 30], gold: [10, 20] },
      muted: [],
    },
    watched: [
      {
        assetId: "b",
        name: "Bitcoin",
        group: "crypto",
        muted: false,
        currency: "USD",
        price: "46000",
        high: "50000",
        highDate: "2026-12-20",
        drop: "8.0",
      },
    ],
    alerts: [],
    checkedAt: null,
  });
  api.setDips.mockImplementation((settings) =>
    Promise.resolve({ settings, watched: [], alerts: [], checkedAt: null }),
  );
});

describe("Harrbor features", () => {
  it("warns before switching off something others use", async () => {
    api.offEffect.mockResolvedValue({ stops: [], losesAPart: ["dip_alerts"] });
    api.switchFeature.mockImplementation(() => {
      const now = [
        feature("live_prices", { on: false }),
        feature("dip_alerts", { without: ["live_prices"] }),
      ];
      api.features.mockResolvedValue(now);
      return Promise.resolve(now);
    });
    show(<HarrborFeaturesPage />);
    await userEvent.click(
      await screen.findByRole("switch", { name: "Frequent price updates" }),
    );
    const dialog = await screen.findByRole("alertdialog");
    expect(dialog).toHaveTextContent("Dip alerts will keep working");
    expect(api.switchFeature).not.toHaveBeenCalled();
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Switch off" }),
    );
    expect(api.switchFeature).toHaveBeenCalledWith("live_prices", false);
    expect(
      await screen.findByText("Working without Frequent price updates"),
    ).toBeInTheDocument();
  });

  it("switches off at once when nothing relies on it", async () => {
    api.offEffect.mockResolvedValue({ stops: [], losesAPart: [] });
    api.switchFeature.mockResolvedValue(all());
    show(<HarrborFeaturesPage />);
    await userEvent.click(
      await screen.findByRole("switch", { name: "Monthly deposit split" }),
    );
    await waitFor(() =>
      expect(api.switchFeature).toHaveBeenCalledWith("deposit_split", false),
    );
    expect(screen.queryByRole("alertdialog")).toBeNull();
  });

  it("shows a paused feature without its settings", async () => {
    api.features.mockResolvedValue([
      feature("dip_alerts", { pausedBy: ["live_prices"] }),
    ]);
    show(<HarrborFeaturesPage />);
    expect(
      await screen.findByText("Paused: needs Frequent price updates"),
    ).toBeInTheDocument();
    expect(api.dips).not.toHaveBeenCalled();
  });

  it("saves alert levels and mutes an item", async () => {
    show(<HarrborFeaturesPage />);
    const crypto = await screen.findByLabelText("Crypto");
    await userEvent.clear(crypto);
    await userEvent.type(crypto, "200{Enter}");
    expect(crypto).toHaveAttribute("aria-invalid", "true");
    expect(api.setDips).not.toHaveBeenCalled();
    await userEvent.clear(crypto);
    await userEvent.type(crypto, "25, 5{Enter}");
    expect(api.setDips.mock.calls[0][0].levels.crypto).toEqual([5, 25]);
  });

  it("matches a local gold price", async () => {
    api.matchLocalPrice.mockImplementation(async () => {
      const now = { ...(await api.gold()), adjustment: "3" };
      api.gold.mockResolvedValue(now);
      return now;
    });
    show(<HarrborFeaturesPage />);
    await userEvent.type(
      await screen.findByLabelText(/local price of one tola/),
      "432,600",
    );
    await userEvent.click(screen.getByRole("button", { name: "Match" }));
    expect(api.matchLocalPrice.mock.calls[0][0]).toBe(432600);
    await waitFor(() =>
      expect(screen.getByLabelText(/Local adjustment/)).toHaveValue("3"),
    );
  });
});

describe("monthly deposit", () => {
  const accounts = [
    { id: "a", name: "PSX" },
    { id: "b", name: "Gold" },
  ] as Account[];

  it("enters the part to invest and remembers the amounts", async () => {
    const onUse = vi.fn();
    const { unmount } = show(
      <DepositSplitRow accounts={accounts} currency="PKR" onUse={onUse} />,
    );
    await userEvent.type(
      await screen.findByLabelText("Monthly deposit"),
      "100,000",
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Use as deposit" }),
    );
    expect(onUse).toHaveBeenCalledWith("a", 80_000);
    unmount();
    show(<DepositSplitRow accounts={accounts} currency="PKR" onUse={onUse} />);
    expect(await screen.findByLabelText("Monthly deposit")).toHaveValue(
      "100,000",
    );
  });

  it("is gone when its feature is off", async () => {
    api.features.mockResolvedValue([feature("deposit_split", { on: false })]);
    show(
      <DepositSplitRow accounts={accounts} currency="PKR" onUse={vi.fn()} />,
    );
    await waitFor(() => expect(api.features).toHaveBeenCalled());
    expect(screen.queryByTestId("harrbor-deposit-split")).toBeNull();
  });
});
