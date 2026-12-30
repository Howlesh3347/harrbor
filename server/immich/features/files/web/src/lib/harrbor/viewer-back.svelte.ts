import { harrborFeatures } from '#lib/harrbor/features.svelte.ts';

/**
 * How Back works in the viewer: from the info panel to the picture, and from the
 * picture to where it was opened, however many pictures were looked at.
 */
class ViewerBack {
  /** The page before the viewer is the one it was opened from. */
  openedHere = false;

  get isOn() {
    return harrborFeatures.isOn('phone_viewer');
  }
}

export const viewerBack = new ViewerBack();

/** Makes Back call [close] instead of leaving the page. Returns how to end that. */
export function closesWithBack(close: () => void) {
  const { href } = location;
  let step = true;
  const onBack = (event: PopStateEvent) => {
    event.stopImmediatePropagation();
    step = false;
    globalThis.removeEventListener('popstate', onBack, true);
    close();
  };
  globalThis.addEventListener('popstate', onBack, true);
  // A step of its own, the same page for Immich.
  history.pushState(history.state, '', href);
  return () => {
    if (!step) {
      return;
    }
    if (location.href === href) {
      history.back();
    } else {
      globalThis.removeEventListener('popstate', onBack, true);
    }
  };
}
