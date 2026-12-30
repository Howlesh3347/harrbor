/** Space between two pictures while one is dragged. */
export const DRAG_GAP = 24;

export interface DragBetween {
  /** False while the finger is for something else, such as a zoomed picture. */
  isFree: () => boolean;
  has: (direction: 'previous' | 'next') => boolean;
  onStart: () => void;
  /** The picture has left the screen. Resolves when the new one is in its place. */
  onLeave: (direction: 'previous' | 'next') => Promise<void>;
  onEnd: () => void;
}

const QUICK = 0.35; // pixels per millisecond
const FAR = 0.28; // of the width

// Have their own use for a finger.
const NOT_HERE =
  '[data-testid="asset-viewer-navbar-actions"], [data-testid="detail-panel"], [data-testid="stack-slideshow"], #activity-panel, media-control-bar, immich-time-range, media-time-range, media-settings-menu, input';

export const until = async (isTrue: () => boolean, milliseconds: number) => {
  const end = performance.now() + milliseconds;
  while (!isTrue() && performance.now() < end) {
    await new Promise((resolve) => requestAnimationFrame(resolve));
  }
};

/** Moves [node] along with the finger, and on to the picture beside it. */
export function dragBetween(node: HTMLElement, options: DragBetween) {
  // Also from the arrows at the edges, where a swipe usually starts.
  const area = node.closest<HTMLElement>('#immich-asset-viewer') ?? node;
  const touchAction = area.style.touchAction;
  area.style.touchAction = 'none';
  const fingers = new Set<number>();
  let from: { x: number; y: number } | undefined;
  let trail: { x: number; at: number }[] = [];
  let dragging = false;
  let settling = false;
  let isOver = false;

  const put = (x: number) => {
    // One that is on its way out stays where it is.
    if (!isOver) {
      node.style.transform = x ? `translate3d(${x}px,0,0)` : '';
    }
  };

  const slide = async (to: number, speed: number) => {
    const now = new DOMMatrix(getComputedStyle(node).transform).m41;
    const time = Math.min(260, Math.max(110, Math.abs(to - now) / Math.max(speed, 1.6)));
    const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (!calm && to !== now) {
      const run = node.animate(
        [{ transform: `translate3d(${now}px,0,0)` }, { transform: `translate3d(${to}px,0,0)` }],
        {
          duration: time,
          easing: 'cubic-bezier(0.2, 0.7, 0.3, 1)',
          fill: 'forwards',
        },
      );
      await run.finished.catch(() => {});
      put(to);
      run.cancel();
    }
    put(to);
  };

  const finish = async (event: PointerEvent, cancelled: boolean) => {
    fingers.delete(event.pointerId);
    if (!dragging || !from) {
      from = fingers.size > 0 ? from : undefined;
      return;
    }
    const x = event.clientX - from.x;
    const first = trail.find(({ at }) => event.timeStamp - at < 90) ?? { x: event.clientX, at: event.timeStamp };
    const speed = (event.clientX - first.x) / Math.max(event.timeStamp - first.at, 1);
    const direction = x < 0 ? 'next' : 'previous';
    const quick = Math.abs(speed) > QUICK && Math.sign(speed) === Math.sign(x);
    const back = Math.abs(speed) > QUICK && Math.sign(speed) !== Math.sign(x);
    dragging = false;
    from = undefined;
    settling = true;
    try {
      if (!cancelled && !back && options.has(direction) && (quick || Math.abs(x) > node.clientWidth * FAR)) {
        await slide(Math.sign(x) * (node.clientWidth + DRAG_GAP), Math.abs(speed));
        await options.onLeave(direction);
        put(0);
      } else {
        await slide(0, 0);
      }
    } finally {
      put(0);
      settling = false;
      options.onEnd();
    }
  };

  const down = (event: PointerEvent) => {
    if ((event.pointerType === 'mouse' && event.button !== 0) || (event.target as Element).closest(NOT_HERE)) {
      return;
    }
    fingers.add(event.pointerId);
    if (fingers.size > 1) {
      // Two fingers zoom.
      if (dragging) {
        void finish(event, true);
        fingers.add(event.pointerId);
      }
      from = undefined;
      return;
    }
    if (settling || !options.isFree()) {
      return;
    }
    from = { x: event.clientX, y: event.clientY };
    trail = [];
  };
  const move = (event: PointerEvent) => {
    if (!from || fingers.size !== 1) {
      return;
    }
    let x = event.clientX - from.x;
    if (!dragging) {
      const y = event.clientY - from.y;
      if (Math.abs(y) > 12 && Math.abs(y) > Math.abs(x)) {
        from = undefined;
        return;
      }
      if (Math.abs(x) < 8 || !options.isFree()) {
        return;
      }
      dragging = true;
      // Starts where the finger is now, so nothing jumps.
      from = { x: event.clientX, y: event.clientY };
      x = 0;
      area.setPointerCapture(event.pointerId);
      options.onStart();
    }
    trail.push({ x: event.clientX, at: event.timeStamp });
    if (trail.length > 20) {
      trail.shift();
    }
    // Nothing on that side: it gives way only a little.
    put(options.has(x < 0 ? 'next' : 'previous') ? x : x / 4);
  };
  const up = (event: PointerEvent) => void finish(event, false);
  const cancel = (event: PointerEvent) => void finish(event, true);

  area.addEventListener('pointerdown', down);
  area.addEventListener('pointermove', move);
  area.addEventListener('pointerup', up);
  area.addEventListener('pointercancel', cancel);
  return () => {
    isOver = true;
    area.style.touchAction = touchAction;
    area.removeEventListener('pointerdown', down);
    area.removeEventListener('pointermove', move);
    area.removeEventListener('pointerup', up);
    area.removeEventListener('pointercancel', cancel);
  };
}
