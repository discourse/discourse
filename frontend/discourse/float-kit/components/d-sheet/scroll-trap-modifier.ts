import { modifier } from "ember-modifier";
import InlineStyles from "discourse/float-kit/lib/inline-styles";
import { capabilities } from "discourse/services/capabilities";

const SCROLL_CENTER_POSITION = 300;
const IOS_OVERFLOW_RESTORE_DELAY_MS = 10;

export const scrollTrapModifier = modifier(
  (element: HTMLElement, [active]: [boolean]) => {
    if (!active) {
      return;
    }

    const requiresIOSWorkaround =
      capabilities.isAppleMobile &&
      !CSS.supports("overscroll-behavior: contain");
    const styles = requiresIOSWorkaround
      ? new InlineStyles(element.style)
      : null;
    let overflowRestoreTimer: ReturnType<typeof setTimeout> | null | undefined;

    function scrollToCenter() {
      element.scrollTo(SCROLL_CENTER_POSITION, SCROLL_CENTER_POSITION);
    }

    function handleScroll() {
      scrollToCenter();
      if (!styles) {
        return;
      }

      clearTimeout(overflowRestoreTimer!);
      styles.set("overflow", "hidden");
      overflowRestoreTimer = setTimeout(() => {
        overflowRestoreTimer = null;
        styles.set("overflow", "auto");
      }, IOS_OVERFLOW_RESTORE_DELAY_MS);
    }

    scrollToCenter();
    element.addEventListener("scroll", handleScroll);
    const resizeObserver = new ResizeObserver(scrollToCenter);
    resizeObserver.observe(element, { box: "border-box" });

    return () => {
      clearTimeout(overflowRestoreTimer!);
      styles?.restore("overflow");
      element.removeEventListener("scroll", handleScroll);
      resizeObserver.disconnect();
    };
  }
);
