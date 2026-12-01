const CACHE_KEY = "measurements";
const containerMeasurements = new WeakMap();
const pendingReleases = new Set();
let releaseFrame;

/** Validate the entire uncloaking batch before rendering starts inserting posts. */
export function validateOneboxHeights(container) {
  const measurements = containerMeasurements.get(container);
  if (!measurements?.size) {
    return;
  }

  const width = container.getBoundingClientRect().width;
  const font = fontKey(container);
  for (const cached of measurements) {
    cached.valid = cached.width === width && cached.font === font;
  }
}

export default function preserveOneboxHeights(
  element,
  { cooked, decoratorState, streamElement }
) {
  if (!streamElement) {
    return;
  }

  const oneboxes = [...element.querySelectorAll("aside.onebox")];
  const cached = decoratorState.get(CACHE_KEY);
  forgetMeasurements(cached);
  decoratorState.delete(CACHE_KEY);

  if (!oneboxes.length) {
    return;
  }

  const reservations = [];
  if (
    cached?.cooked === cooked &&
    cached.valid &&
    cached.container.isConnected &&
    cached.viewportWidth === window.innerWidth
  ) {
    oneboxes.forEach((onebox, index) => {
      const measurement = cached.oneboxes[index];
      if (
        !measurement ||
        measurement.source !== onebox.dataset.oneboxSrc ||
        measurement.text !== onebox.textContent
      ) {
        return;
      }

      const value = onebox.style.getPropertyValue("min-height");
      const priority = onebox.style.getPropertyPriority("min-height");
      onebox.style.setProperty("min-height", `${measurement.height}px`);
      reservations.push({
        onebox,
        value,
        priority,
        reserved: onebox.style.minHeight,
      });
    });
  }

  const release = () => {
    reservations.forEach(({ onebox, value, priority, reserved }) => {
      if (
        onebox.style.minHeight === reserved &&
        !onebox.style.getPropertyPriority("min-height")
      ) {
        if (value) {
          onebox.style.setProperty("min-height", value, priority);
        } else {
          onebox.style.removeProperty("min-height");
        }
      }
    });
  };

  let destroyed = false;
  const cancelRelease = reservations.length
    ? scheduleRelease(element, release)
    : null;

  const observer = new ResizeObserver(() => {
    if (destroyed || !element.isConnected) {
      return;
    }

    const container = element.closest(".topic-post");
    if (!container) {
      return;
    }

    const measurements = oneboxes.map((onebox) => {
      const height = Number.parseFloat(getComputedStyle(onebox).height);
      return Number.isFinite(height) && height > 0
        ? {
            height,
            source: onebox.dataset.oneboxSrc,
            text: onebox.textContent,
          }
        : null;
    });

    forgetMeasurements(decoratorState.get(CACHE_KEY));
    const cachedMeasurements = {
      container,
      cooked,
      font: fontKey(container),
      viewportWidth: window.innerWidth,
      width: container.getBoundingClientRect().width,
      valid: true,
      oneboxes: measurements,
    };
    decoratorState.set(CACHE_KEY, cachedMeasurements);
    let containerCaches = containerMeasurements.get(container);
    if (!containerCaches) {
      containerCaches = new Set();
      containerMeasurements.set(container, containerCaches);
    }
    containerCaches.add(cachedMeasurements);
  });
  observer.observe(element);
  oneboxes.forEach((onebox) => observer.observe(onebox));

  return () => {
    destroyed = true;
    observer.disconnect();
    cancelRelease?.();
    release();
  };
}

function forgetMeasurements(cached) {
  if (cached) {
    containerMeasurements.get(cached.container)?.delete(cached);
  }
}

function scheduleRelease(element, release) {
  const job = { element, release };
  pendingReleases.add(job);
  releaseFrame ??= requestAnimationFrame(() => {
    releaseFrame = null;
    const jobs = [...pendingReleases];
    pendingReleases.clear();

    // Safari needs the reserved first layout. Read once before any releases to avoid per-post reflows.
    jobs
      .find((pending) => pending.element.isConnected)
      ?.element.getBoundingClientRect();
    jobs.forEach((pending) => pending.release());
  });

  return () => {
    pendingReleases.delete(job);
    if (!pendingReleases.size && releaseFrame != null) {
      cancelAnimationFrame(releaseFrame);
      releaseFrame = null;
    }
  };
}

function fontKey(element) {
  const style = getComputedStyle(element);
  return [
    style.fontFamily,
    style.fontSize,
    style.fontWeight,
    style.fontStyle,
    style.lineHeight,
  ].join("|");
}
