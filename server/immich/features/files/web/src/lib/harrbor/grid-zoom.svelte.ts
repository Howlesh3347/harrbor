import { harrborFeatures } from '#lib/harrbor/features.svelte.ts';
import { persisted } from 'svelte-persisted-store';
import { fromStore } from 'svelte/store';

/** Row heights, from many small pictures to one across the screen. */
const PHONE = [60, 100, 150, 215, 330, 560];
const WIDE = [100, 160, 235, 330, 460, 640];
// Two or three beside each other on a phone. On a PC as large as in Immich.
const START = { phone: 3, wide: 2 };

const kept = fromStore(persisted<{ phone?: number; wide?: number }>('harrbor-grid-size', {}));

class GridZoom {
  get isOn() {
    return harrborFeatures.isOn('grid_zoom');
  }

  #kind(phone: boolean) {
    return phone ? 'phone' : 'wide';
  }

  level(phone: boolean) {
    const level = kept.current[this.#kind(phone)] ?? START[this.#kind(phone)];
    return Math.min(PHONE.length - 1, Math.max(0, Math.round(level)));
  }

  rowHeight(phone: boolean) {
    if (!this.isOn) {
      return phone ? 100 : 235;
    }
    return (phone ? PHONE : WIDE)[this.level(phone)];
  }

  /** Larger with 1, smaller with -1. False at the end. */
  step(phone: boolean, by: number) {
    const now = this.level(phone);
    const next = Math.min(PHONE.length - 1, Math.max(0, now + by));
    if (next === now) {
      return false;
    }
    kept.current = { ...kept.current, [this.#kind(phone)]: next };
    return true;
  }
}

export const gridZoom = new GridZoom();

/**
 * Two fingers, or Ctrl with the mouse wheel. Calls [onStep] each time the
 * pictures should get one size larger or smaller, with the point that stays put.
 */
export function pinchSteps(element: HTMLElement, onStep: (by: number, y: number) => void) {
  let start = 0;
  let turned = 0;
  let lastWheel = 0;

  const span = ({ touches }: TouchEvent) =>
    Math.hypot(touches[0].clientX - touches[1].clientX, touches[0].clientY - touches[1].clientY);

  const touchStart = (event: TouchEvent) => {
    start = event.touches.length === 2 ? span(event) : 0;
    if (start) {
      // Two fingers are not a long press on a picture.
      document.dispatchEvent(new Event('scroll'));
    }
  };
  const touchMove = (event: TouchEvent) => {
    if (!start || event.touches.length !== 2) {
      return;
    }
    event.preventDefault();
    const now = span(event);
    const by = now / start;
    if (by > 1.28 || by < 0.78) {
      start = now;
      onStep(by > 1 ? 1 : -1, (event.touches[0].clientY + event.touches[1].clientY) / 2);
    }
  };
  const touchEnd = () => (start = 0);
  const wheel = (event: WheelEvent) => {
    if (!event.ctrlKey) {
      return;
    }
    event.preventDefault();
    if (event.timeStamp - lastWheel > 300) {
      turned = 0;
    }
    lastWheel = event.timeStamp;
    turned += event.deltaY;
    if (Math.abs(turned) >= 60) {
      onStep(turned < 0 ? 1 : -1, event.clientY);
      turned = 0;
    }
  };

  element.addEventListener('touchstart', touchStart, { passive: true });
  element.addEventListener('touchmove', touchMove, { passive: false });
  element.addEventListener('touchend', touchEnd, { passive: true });
  element.addEventListener('touchcancel', touchEnd, { passive: true });
  element.addEventListener('wheel', wheel, { passive: false });
  return () => {
    element.removeEventListener('touchstart', touchStart);
    element.removeEventListener('touchmove', touchMove);
    element.removeEventListener('touchend', touchEnd);
    element.removeEventListener('touchcancel', touchEnd);
    element.removeEventListener('wheel', wheel);
  };
}
