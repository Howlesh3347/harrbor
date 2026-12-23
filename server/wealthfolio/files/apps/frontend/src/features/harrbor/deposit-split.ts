export interface DepositSplit {
  invest: number;
  keep: number;
}

/** Splits a deposit: a share is kept as cash for dips, the rest is invested. */
export function splitDeposit(
  amount: number,
  keepPercent: number,
  digits = 2,
): DepositSplit {
  if (!Number.isFinite(amount) || amount <= 0) return { invest: 0, keep: 0 };
  const share = Math.min(
    100,
    Math.max(0, Number.isFinite(keepPercent) ? keepPercent : 0),
  );
  const scale = 10 ** digits;
  const total = Math.round(amount * scale);
  const keep = Math.round((total * share) / 100);
  // Both parts always add up to the deposit.
  return { invest: (total - keep) / scale, keep: keep / scale };
}

const STORAGE_KEY = "harrbor.deposit-split";

export interface SavedSplit {
  amount: string;
  keep: string;
}

/** What was entered last month, on this device. */
export function loadSplit(): SavedSplit {
  try {
    const saved = JSON.parse(
      localStorage.getItem(STORAGE_KEY) ?? "null",
    ) as SavedSplit | null;
    if (typeof saved?.amount === "string" && typeof saved.keep === "string")
      return saved;
  } catch {
    // Nothing saved, or storage is not available.
  }
  return { amount: "", keep: "20" };
}

export function saveSplit(split: SavedSplit) {
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(split));
  } catch {
    // Not remembered; nothing else is lost.
  }
}
