import {
  harrborApi,
  type DipGroup,
  type DipOverview,
  type DipSettings as Settings,
} from "@/features/harrbor/api";
import { HARRBOR_KEY } from "@/features/harrbor/use-harrbor";
import { cn } from "@/lib/utils";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Input, Switch, useAmountFormatting } from "@wealthfolio/ui";
import { toast } from "@wealthfolio/ui/components/ui/use-toast";
import { useState } from "react";

import { parseLevels } from "./dip-levels";

const GROUPS: { id: DipGroup; name: string }[] = [
  { id: "stocks", name: "Stocks and funds" },
  { id: "crypto", name: "Crypto" },
  { id: "gold", name: "Gold and metals" },
];

export function DipSettings() {
  const client = useQueryClient();
  const key = [HARRBOR_KEY, "dips"];
  const { data } = useQuery({ queryKey: key, queryFn: harrborApi.dips });
  const { formatAmount } = useAmountFormatting();
  const save = useMutation({
    mutationFn: harrborApi.setDips,
    onSuccess: (value: DipOverview) => client.setQueryData(key, value),
    onError: () =>
      toast({ title: "The alerts could not be saved", variant: "destructive" }),
  });
  if (!data) return null;
  const { settings, watched, alerts } = data;
  const change = (part: Partial<Settings>) =>
    save.mutate({ ...settings, ...part });

  return (
    <div className="space-y-6 text-sm">
      <div className="space-y-3">
        <p className="text-muted-foreground text-xs">
          Percent below the recent high, separated by commas. Leave empty for no
          alerts. The high counts from the day alerts were switched on, at most
          a year back.
        </p>
        {GROUPS.map((group) => (
          <LevelField
            key={`${group.id}-${settings.levels[group.id].join()}`}
            name={group.name}
            levels={settings.levels[group.id]}
            onSave={(levels) =>
              change({ levels: { ...settings.levels, [group.id]: levels } })
            }
          />
        ))}
      </div>

      <div>
        <h4 className="mb-2 font-medium">Watched</h4>
        {watched.length === 0 ? (
          <p className="text-muted-foreground text-xs">
            Everything you add with a market price is watched automatically.
          </p>
        ) : (
          <ul className="divide-y">
            {watched.map((item) => (
              <li key={item.assetId} className="flex items-center gap-3 py-2">
                <div className="min-w-0 flex-1">
                  <div className="truncate">{item.name}</div>
                  <div className="text-muted-foreground truncate text-xs">
                    {item.price && item.high
                      ? `${formatAmount(Number(item.price), item.currency)}, high ${formatAmount(Number(item.high), item.currency)}`
                      : "No recent price"}
                  </div>
                </div>
                <span
                  className={cn(
                    "tabular-nums",
                    Number(item.drop) > 0 ? "" : "text-muted-foreground",
                  )}
                >
                  {item.drop === null ? "" : `${Number(item.drop)}% below`}
                </span>
                <Switch
                  checked={!item.muted}
                  aria-label={`Alerts for ${item.name}`}
                  onCheckedChange={(on) =>
                    change({
                      muted: on
                        ? settings.muted.filter((id) => id !== item.assetId)
                        : [...settings.muted, item.assetId],
                    })
                  }
                />
              </li>
            ))}
          </ul>
        )}
      </div>

      {alerts.length > 0 && (
        <div>
          <h4 className="mb-2 font-medium">Recent alerts</h4>
          <ul className="divide-y">
            {alerts.slice(0, 10).map((alert) => (
              <li
                key={alert.id}
                className="flex items-center justify-between gap-3 py-2"
              >
                <span className="min-w-0 truncate">
                  {alert.name} fell {alert.level}% to{" "}
                  {formatAmount(Number(alert.price), alert.currency)}
                </span>
                <span className="text-muted-foreground shrink-0 text-xs">
                  {new Date(alert.at).toLocaleDateString()}
                </span>
              </li>
            ))}
          </ul>
        </div>
      )}
    </div>
  );
}

function LevelField({
  name,
  levels,
  onSave,
}: {
  name: string;
  levels: number[];
  onSave: (levels: number[]) => void;
}) {
  const [text, setText] = useState(levels.join(", "));
  const parsed = parseLevels(text);
  const id = `dip-${name}`;
  const commit = () => {
    if (parsed && parsed.join() !== levels.join()) onSave(parsed);
  };
  return (
    <div className="flex items-center justify-between gap-4">
      <label htmlFor={id}>{name}</label>
      <Input
        id={id}
        value={text}
        aria-invalid={parsed === null}
        onChange={(e) => setText(e.target.value)}
        onBlur={commit}
        onKeyDown={(e) => {
          if (e.key === "Enter") commit();
        }}
        className={cn(
          "h-9 w-32 text-end",
          parsed === null && "border-destructive",
        )}
      />
    </div>
  );
}
