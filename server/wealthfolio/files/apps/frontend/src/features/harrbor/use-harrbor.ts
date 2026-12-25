import { useQuery } from "@tanstack/react-query";

import { harrborApi, type HarrborFeatureId } from "./api";

export const HARRBOR_KEY = "harrbor";

export function useHarrborFeatures() {
  return useQuery({
    queryKey: [HARRBOR_KEY, "features"],
    queryFn: harrborApi.features,
    staleTime: 60_000,
    retry: false,
  });
}

/** True while the feature is on and has everything it needs. Off until known. */
export function useHarrborFeature(id: HarrborFeatureId): boolean {
  const { data } = useHarrborFeatures();
  const feature = Array.isArray(data)
    ? data.find((f) => f.id === id)
    : undefined;
  return !!feature && feature.on && feature.pausedBy.length === 0;
}
