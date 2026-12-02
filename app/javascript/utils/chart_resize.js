/**
 * Observes container size changes for D3 charts with debounce + rAF,
 * skipping redundant callbacks when dimensions haven't actually changed
 * (including the initial ResizeObserver fire right after connect()).
 */
export function observeChartResize(element, onResize, delay = 120) {
  let lastWidth = element.clientWidth;
  let lastHeight = element.clientHeight;
  let timerId = null;
  let rafId = null;

  const observer = new ResizeObserver(() => {
    const width = element.clientWidth;
    const height = element.clientHeight;

    if (width === lastWidth && height === lastHeight) return;
    lastWidth = width;
    lastHeight = height;

    if (timerId) clearTimeout(timerId);
    if (rafId) cancelAnimationFrame(rafId);

    timerId = setTimeout(() => {
      timerId = null;
      rafId = requestAnimationFrame(() => {
        rafId = null;
        onResize();
      });
    }, delay);
  });

  observer.observe(element);

  return () => {
    observer.disconnect();
    if (timerId) clearTimeout(timerId);
    if (rafId) cancelAnimationFrame(rafId);
  };
}
