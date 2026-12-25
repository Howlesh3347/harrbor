/** "10, 20" as levels. Null when something is not a whole percentage from 1 to 90. */
export function parseLevels(text: string): number[] | null {
  const parts = text.split(/[,\s%]+/).filter(Boolean);
  const levels = parts.map(Number);
  if (
    parts.length > 4 ||
    levels.some((n) => !Number.isInteger(n) || n < 1 || n > 90)
  )
    return null;
  return [...new Set(levels)].sort((a, b) => a - b);
}
