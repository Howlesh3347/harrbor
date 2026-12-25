import { harrborApi, type GoldView } from "@/features/harrbor/api";
import { HARRBOR_KEY } from "@/features/harrbor/use-harrbor";
import { useSettingsContext } from "@/lib/settings-provider";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Button, Input, useAmountFormatting } from "@wealthfolio/ui";
import { toast } from "@wealthfolio/ui/components/ui/use-toast";
import { useState } from "react";

export function GoldSettings() {
  const client = useQueryClient();
  const { settings } = useSettingsContext();
  const { data } = useQuery({
    queryKey: [HARRBOR_KEY, "gold"],
    queryFn: harrborApi.gold,
  });
  const done = async (view: GoldView) => {
    client.setQueryData([HARRBOR_KEY, "gold"], view);
    // Gold's prices changed everywhere they are shown.
    await client.invalidateQueries();
  };
  const failed = (title: string) => () =>
    toast({ title, variant: "destructive" });
  const adjust = useMutation({
    mutationFn: (percent: number) =>
      harrborApi.setGold(
        percent,
        data?.currency ?? (settings?.baseCurrency || "PKR"),
      ),
    onSuccess: done,
    onError: failed("The gold price could not be saved"),
  });
  const match = useMutation({
    mutationFn: harrborApi.matchLocalPrice,
    onSuccess: done,
    onError: failed(
      "That price could not be used. Enter the price of one tola.",
    ),
  });
  if (!data) return null;
  if (!data.assetId) {
    return (
      <div className="flex items-center justify-between gap-4 text-sm">
        <span>
          Adds “Gold (1 tola)”, ready to use when you record a purchase.
        </span>
        <Button
          size="sm"
          disabled={adjust.isPending}
          onClick={() => adjust.mutate(0)}
        >
          {adjust.isPending ? "Adding…" : "Add gold"}
        </Button>
      </div>
    );
  }
  return (
    <Adjust key={data.adjustment} data={data} adjust={adjust} match={match} />
  );
}

interface Action {
  isPending: boolean;
  mutate: (value: number) => void;
}

function Adjust({
  data,
  adjust,
  match,
}: {
  data: GoldView;
  adjust: Action;
  match: Action;
}) {
  const { formatAmount } = useAmountFormatting();
  const [percent, setPercent] = useState(String(Number(data.adjustment)));
  const [local, setLocal] = useState("");
  const busy = adjust.isPending || match.isPending;
  const typed = Number(percent);
  const localPrice = Number(local.replace(/[,\s]/g, ""));
  return (
    <div className="space-y-4 text-sm">
      <div className="flex items-center justify-between gap-4">
        <span>One tola now</span>
        <span className="font-medium tabular-nums">
          {data.price && data.currency
            ? formatAmount(Number(data.price), data.currency)
            : "No price yet"}
        </span>
      </div>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <label htmlFor="gold-adjustment">Local adjustment, in percent</label>
        <div className="flex items-center gap-2">
          <Input
            id="gold-adjustment"
            inputMode="decimal"
            value={percent}
            onChange={(e) => setPercent(e.target.value)}
            className="h-9 w-24 text-end"
          />
          <Button
            size="sm"
            variant="outline"
            disabled={
              busy ||
              !percent.trim() ||
              !(Math.abs(typed) <= 50) ||
              typed === Number(data.adjustment)
            }
            onClick={() => adjust.mutate(typed)}
          >
            Save
          </Button>
        </div>
      </div>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <label htmlFor="gold-local">
          Or enter today’s local price of one tola
        </label>
        <div className="flex items-center gap-2">
          <Input
            id="gold-local"
            inputMode="decimal"
            value={local}
            onChange={(e) => setLocal(e.target.value)}
            className="h-9 w-32 text-end"
          />
          <Button
            size="sm"
            variant="outline"
            disabled={busy || !(localPrice > 0) || !data.price}
            onClick={() => match.mutate(localPrice)}
          >
            Match
          </Button>
        </div>
      </div>
    </div>
  );
}
