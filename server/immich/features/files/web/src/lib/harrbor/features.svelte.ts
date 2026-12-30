import { browser } from '$app/env';

/**
 * What Harrbor adds to Immich. Each one can be switched off in Harrbor, under
 * Settings > Apps. Unknown or not reachable: on, as before.
 */
export type HarrborFeature =
  | 'grid_zoom'
  | 'stack_count'
  | 'album_stacks'
  | 'phone_viewer'
  | 'smooth_swipe'
  | 'no_arrows';

const KEPT = 'harrbor-features';

class HarrborFeatures {
  #off = $state<string[]>(this.#kept());

  constructor() {
    if (browser) {
      void this.refresh();
      document.addEventListener('visibilitychange', () => {
        if (document.visibilityState === 'visible') {
          void this.refresh();
        }
      });
    }
  }

  isOn(feature: HarrborFeature) {
    return !this.#off.includes(feature);
  }

  #kept(): string[] {
    try {
      return browser ? JSON.parse(localStorage.getItem(KEPT) ?? '[]') : [];
    } catch {
      return [];
    }
  }

  async refresh() {
    try {
      const response = await fetch('/harrbor-features.json', { cache: 'no-store' });
      const { off } = await response.json();
      if (!response.ok || !Array.isArray(off) || off.join() === this.#off.join()) {
        return;
      }
      this.#off = off;
      localStorage.setItem(KEPT, JSON.stringify(off));
    } catch {
      // Not there: what is known stays.
    }
  }
}

export const harrborFeatures = new HarrborFeatures();
