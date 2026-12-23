import {
  harrborApi,
  type HarrborFeature,
  type HarrborFeatureId,
} from "@/features/harrbor/api";
import {
  HARRBOR_KEY,
  useHarrborFeatures,
} from "@/features/harrbor/use-harrbor";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
  Switch,
} from "@wealthfolio/ui";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@wealthfolio/ui/components/ui/card";
import { Separator } from "@wealthfolio/ui/components/ui/separator";
import { toast } from "@wealthfolio/ui/components/ui/use-toast";
import { useState, type ComponentType } from "react";

import { SettingsHeader } from "../settings-header";
import { DipSettings } from "./dip-settings";
import { FEATURE_TEXT, namesOf } from "./feature-text";
import { GoldSettings } from "./gold-settings";
import { LivePricesSettings } from "./live-prices-settings";

const DETAILS: Partial<Record<HarrborFeatureId, ComponentType>> = {
  live_prices: LivePricesSettings,
  gold_tola: GoldSettings,
  dip_alerts: DipSettings,
};

interface Warning {
  id: HarrborFeatureId;
  lines: string[];
}

export default function HarrborFeaturesPage() {
  const client = useQueryClient();
  const { data: features, isError } = useHarrborFeatures();
  const [warning, setWarning] = useState<Warning | null>(null);
  const failed = () =>
    toast({ title: "The switch could not be changed", variant: "destructive" });
  const flip = useMutation({
    mutationFn: ({ id, on }: { id: HarrborFeatureId; on: boolean }) =>
      harrborApi.switchFeature(id, on),
    onSuccess: (list) => {
      client.setQueryData([HARRBOR_KEY, "features"], list);
      void client.invalidateQueries({ queryKey: [HARRBOR_KEY] });
    },
    onError: failed,
  });

  /** Says what else changes before anything is switched off. */
  const ask = async (feature: HarrborFeature, on: boolean) => {
    if (on) return flip.mutate({ id: feature.id, on });
    try {
      const { stops, losesAPart } = await harrborApi.offEffect(feature.id);
      const name = FEATURE_TEXT[feature.id].name;
      const lines = [
        ...(stops.length
          ? [`${namesOf(stops)} will stop until it is on again.`]
          : []),
        ...(losesAPart.length
          ? [
              `${namesOf(losesAPart)} will keep working, without the part that uses “${name}”.`,
            ]
          : []),
      ];
      if (lines.length) setWarning({ id: feature.id, lines });
      else flip.mutate({ id: feature.id, on: false });
    } catch {
      failed();
    }
  };

  return (
    <div className="space-y-6">
      <SettingsHeader
        heading="Harrbor features"
        text="Added by Harrbor to this private copy. Not part of the official Wealthfolio."
      />
      <Separator />
      {isError && (
        <p className="text-muted-foreground text-sm">
          The features could not be read.
        </p>
      )}
      {features?.map((feature) => {
        const text = FEATURE_TEXT[feature.id];
        const Details = DETAILS[feature.id];
        const isRunning = feature.on && feature.pausedBy.length === 0;
        if (!text) return null;
        return (
          <Card key={feature.id} data-testid={`harrbor-${feature.id}`}>
            <CardHeader>
              <div className="flex items-start justify-between gap-4">
                <div className="space-y-1.5">
                  <CardTitle className="text-lg">{text.name}</CardTitle>
                  <CardDescription>{text.about}</CardDescription>
                </div>
                <Switch
                  checked={feature.on}
                  disabled={flip.isPending}
                  aria-label={text.name}
                  onCheckedChange={(on) => void ask(feature, on)}
                />
              </div>
              {feature.pausedBy.length > 0 && (
                <p className="text-warning-subtle-foreground text-sm">
                  Paused: needs {namesOf(feature.pausedBy)}
                </p>
              )}
              {feature.without.length > 0 && (
                <p className="text-muted-foreground text-sm">
                  Working without {namesOf(feature.without)}
                </p>
              )}
            </CardHeader>
            {isRunning && Details && (
              <CardContent>
                <Details />
              </CardContent>
            )}
          </Card>
        );
      })}

      <AlertDialog
        open={warning !== null}
        onOpenChange={(open) => !open && setWarning(null)}
      >
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>
              Switch off {warning ? FEATURE_TEXT[warning.id].name : ""}?
            </AlertDialogTitle>
            <AlertDialogDescription>
              {warning?.lines.join(" ")} Nothing you saved is deleted.
            </AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>Cancel</AlertDialogCancel>
            <AlertDialogAction
              onClick={() => {
                if (warning) flip.mutate({ id: warning.id, on: false });
                setWarning(null);
              }}
            >
              Switch off
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  );
}
