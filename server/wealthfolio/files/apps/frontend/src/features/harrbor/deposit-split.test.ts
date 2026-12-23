import { describe, expect, it } from "vitest";

import { parseLevels } from "@/pages/settings/harrbor/dip-levels";
import { splitDeposit } from "./deposit-split";

describe("splitDeposit", () => {
  it.each([
    [100_000, 20, 2, 80_000, 20_000],
    [100_000, 0, 2, 100_000, 0],
    [100_000, 100, 2, 0, 100_000],
    [100_000, 250, 2, 0, 100_000],
    [100_000, -5, 2, 100_000, 0],
    [0.01, 50, 2, 0, 0.01],
    [99.99, 33, 2, 66.99, 33],
    [101, 50, 0, 50, 51],
    [0, 20, 2, 0, 0],
    [Number.NaN, 20, 2, 0, 0],
  ])("splits %d with %d%% kept", (amount, keep, digits, invest, kept) => {
    expect(splitDeposit(amount, keep, digits)).toEqual({ invest, keep: kept });
  });
});

describe("parseLevels", () => {
  it("reads, sorts and refuses", () => {
    expect(parseLevels("20, 10")).toEqual([10, 20]);
    expect(parseLevels("10% 10%")).toEqual([10]);
    expect(parseLevels("")).toEqual([]);
    for (const bad of ["0", "95", "1.5", "ten", "1,2,3,4,5"])
      expect(parseLevels(bad)).toBeNull();
  });
});
