import { harrborApi } from "@/features/harrbor/api";
import { HARRBOR_KEY } from "@/features/harrbor/use-harrbor";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ResponsiveSelect } from "@wealthfolio/ui";

const CHOICES = [5, 15, 30, 60, 180];

export function LivePricesSettings() {
  const client = useQueryClient();
  const key = [HARRBOR_KEY, "live-prices"];
  const { data } = useQuery({ queryKey: key, queryFn: harrborApi.livePrices });
  const save = useMutation({
    mutationFn: harrborApi.setLivePrices,
    onSuccess: (value) => client.setQueryData(key, value),
  });
  if (!data) return null;
  const choices = [...new Set([...CHOICES, data.minutes])].sort(
    (a, b) => a - b,
  );
  return (
    <div className="flex items-center justify-between gap-4 text-sm">
      <span>Refresh every</span>
      <ResponsiveSelect
        aria-label="Refresh every"
        value={String(data.minutes)}
        onValueChange={(value) => save.mutate(Number(value))}
        options={choices.map((minutes) => ({
          value: String(minutes),
          label:
            minutes < 60
              ? `${minutes} minutes`
              : minutes === 60
                ? "1 hour"
                : `${minutes / 60} hours`,
        }))}
        sheetTitle="Refresh every"
      />
    </div>
  );
}
