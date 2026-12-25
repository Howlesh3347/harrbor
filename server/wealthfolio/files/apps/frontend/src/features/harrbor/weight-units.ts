import { useHarrborFeature } from "./use-harrbor";

interface Unit {
  value: string;
}

/** Weight units to offer: tola only with its feature, or when it is already chosen. */
export function useWeightUnits<T extends Unit>(
  units: readonly T[],
  chosen?: string | null,
): T[] {
  const withTola = useHarrborFeature("gold_tola");
  return units.filter(
    (unit) => unit.value !== "tola" || withTola || chosen === "tola",
  );
}
