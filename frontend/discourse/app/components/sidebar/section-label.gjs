import { modifier } from "ember-modifier";
import dScrollEdges from "discourse/ui-kit/modifiers/d-scroll-edges";

const SCROLL_DELAY_MS = 350;
const PIXELS_PER_SECOND = 48;

const scrollOnInteraction = modifier((label) => {
  const control = label.closest(
    ".sidebar-section-link, .sidebar-section-header"
  );
  const row = control.closest(".sidebar-section-header-wrapper") ?? control;
  const hover = window.matchMedia("(hover: hover)");
  const motion = window.matchMedia(
    "(prefers-reduced-motion: no-preference) and (forced-colors: none)"
  );
  const listeners = new AbortController();
  const { signal } = listeners;
  let observer;
  let frame;

  function stop() {
    observer?.disconnect();
    observer = null;
    cancelAnimationFrame(frame);
    label.scrollLeft = 0;
  }

  function update() {
    const hovered = hover.matches && row.matches(":hover");

    if (!motion.matches || !(hovered || control.matches(":focus-visible"))) {
      stop();
      return;
    }
    if (observer) {
      return;
    }

    const readyAt = performance.now() + SCROLL_DELAY_MS;
    observer = new ResizeObserver(() => {
      cancelAnimationFrame(frame);
      const end = label.scrollWidth - label.clientWidth;
      const initial = Math.abs(label.scrollLeft);
      if (end <= initial) {
        return;
      }

      const direction = getComputedStyle(label).direction === "rtl" ? -1 : 1;
      const start = Math.max(readyAt, performance.now());
      function scroll(now) {
        const elapsed = Math.max(0, now - start);
        const offset = initial + (elapsed * PIXELS_PER_SECOND) / 1000;
        label.scrollLeft = direction * Math.min(offset, end);
        if (offset < end) {
          frame = requestAnimationFrame(scroll);
        }
      }
      frame = requestAnimationFrame(scroll);
    });
    observer.observe(label);
    observer.observe(label.firstElementChild);
  }

  row.addEventListener("mouseenter", update, { signal });
  row.addEventListener("mouseleave", update, { signal });
  control.addEventListener("focus", update, { signal });
  control.addEventListener("blur", update, { signal });
  hover.addEventListener("change", update, { signal });
  motion.addEventListener("change", update, { signal });
  update();
  return () => {
    listeners.abort();
    stop();
  };
});

export default <template>
  <span
    class={{if
      @heading
      "sidebar-section-header-text"
      "sidebar-section-link-content-text"
    }}
    tabindex="-1"
    ...attributes
    {{dScrollEdges}}
    {{scrollOnInteraction}}
  >
    <span
      class="sidebar-section-label__text
        {{unless @heading 'sidebar-section-link-label'}}"
    >{{yield}}</span>
  </span>
</template>
