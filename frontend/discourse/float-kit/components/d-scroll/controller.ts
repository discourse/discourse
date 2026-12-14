import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { cancel, scheduleOnce } from "@ember/runloop";
import { prefersReducedMotion } from "discourse/lib/utilities";
import type DScrollView from "./view.gjs";

type AnimationSettings = { skip?: boolean | "auto" | "default" } | null;

/** Settings shared by the root controller and its current view. */
export interface ScrollConfiguration {
  /** The direction used for overflow and distance measurements. */
  axis?: "x" | "y" | null;
  /** Scroll the window instead of the view element. */
  pageScroll?: boolean | null;
  /** Viewport used to keep focused content visible. */
  safeArea?: "none" | "visual-viewport" | "layout-viewport" | null;
  /** Default animation preference for this view. */
  scrollAnimationSettings?: AnimationSettings;
}

/** A target or offset for an imperative scroll. */
export interface ScrollOptions {
  /** Offset in CSS pixels. Takes precedence over progress. */
  distance?: number | null;
  /** Fraction of the available scroll distance. */
  progress?: number | null;
  /** Override smooth scrolling for this motion. */
  animationSettings?: AnimationSettings;
}

/** Tracks overflow and exposes scrolling on the current view or page. */
export default class ScrollController {
  @tracked scrollOngoing = false;
  @tracked overflowX = true;
  @tracked overflowY = true;
  @tracked scrollTrapX = false;
  @tracked scrollTrapY = false;
  declare axis: "x" | "y" | null;
  declare pageScroll: boolean | null;
  declare safeArea: Required<ScrollConfiguration>["safeArea"];
  declare scrollAnimationSettings: AnimationSettings;
  viewOwner: DScrollView | null = null;
  viewElement: HTMLElement | null = null;
  contentElement: HTMLElement | null = null;

  startSpacerElement: HTMLElement | null = null;
  endSpacerElement: HTMLElement | null = null;
  resizeObserver: ResizeObserver | null = null;
  overflowUpdateTask: ReturnType<typeof scheduleOnce> | null = null;

  constructor(options?: ScrollConfiguration) {
    this.configure(options);
  }

  get usesWindowScroll() {
    return this.pageScroll;
  }

  get scrollTarget() {
    return this.usesWindowScroll ? window : this.viewElement;
  }

  configure({
    axis = "y",
    pageScroll = false,
    safeArea = "visual-viewport",
    scrollAnimationSettings = { skip: "auto" },
  }: ScrollConfiguration = {}) {
    const previousAxis = this.axis;

    this.axis = axis;
    this.pageScroll = pageScroll;
    this.safeArea = safeArea;
    this.scrollAnimationSettings = scrollAnimationSettings;

    if (this.viewElement && previousAxis !== this.axis) {
      this.scheduleOverflowUpdate();
    }
  }

  registerViewOwner(owner: DScrollView) {
    this.viewOwner = owner;
  }

  unregisterViewOwner(owner: DScrollView) {
    if (this.viewOwner === owner) {
      this.viewOwner = null;
    }
  }

  @action
  registerView(element: HTMLElement) {
    this.#unobserveElement(this.viewElement);
    this.viewElement = element;
    this.#observeElement(element);
    this.scheduleOverflowUpdate();
  }

  @action
  unregisterView(element: HTMLElement) {
    if (this.viewElement !== element) {
      return;
    }

    this.#unobserveElement(element);
    this.viewElement = null;
    this.setScrollOngoing(false);
  }

  @action
  registerContent(element: HTMLElement) {
    this.#unobserveElement(this.contentElement);
    this.contentElement = element;
    this.#observeElement(element);
    this.scheduleOverflowUpdate();
  }

  @action
  unregisterContent(element: HTMLElement) {
    if (this.contentElement !== element) {
      return;
    }

    this.#unobserveElement(element);
    this.contentElement = null;
  }

  @action
  registerStartSpacer(element: HTMLElement) {
    this.#unobserveElement(this.startSpacerElement);
    this.startSpacerElement = element;
    this.#observeElement(element);
  }

  @action
  registerEndSpacer(element: HTMLElement) {
    this.#unobserveElement(this.endSpacerElement);
    this.endSpacerElement = element;
    this.#observeElement(element);
  }

  @action
  setupOverflowObserver() {
    if (this.resizeObserver || !this.viewElement) {
      return;
    }

    this.resizeObserver = new ResizeObserver(() => {
      this.updateOverflowState();
    });

    this.#observeElement(this.viewElement);
    this.#observeElement(this.contentElement);
    this.#observeElement(this.startSpacerElement);
    this.#observeElement(this.endSpacerElement);

    this.scheduleOverflowUpdate();
  }

  @action
  scheduleOverflowUpdate() {
    this.overflowUpdateTask ??= scheduleOnce(
      "afterRender",
      this,
      this.runScheduledOverflowUpdate
    );
  }

  @action
  runScheduledOverflowUpdate() {
    this.overflowUpdateTask = null;
    this.updateOverflowState();
  }

  @action
  updateOverflowState() {
    const el = this.viewElement;
    if (!el) {
      return;
    }

    const nextOverflowX = this.axis === "x" && el.scrollWidth > el.clientWidth;
    const nextOverflowY =
      this.axis === "y" && el.scrollHeight > el.clientHeight;

    if (this.overflowX !== nextOverflowX) {
      this.overflowX = nextOverflowX;
    }
    if (this.overflowY !== nextOverflowY) {
      this.overflowY = nextOverflowY;
    }
  }

  @action
  setScrollOngoing(value: boolean) {
    if (this.scrollOngoing !== value) {
      this.scrollOngoing = value;
    }
  }

  /** Fraction of the scrollable range traversed on the active axis. */
  @action
  getProgress() {
    // TODO(typescript-pending): Before mounting, division coerces the missing distance to NaN.
    return (this.getDistance() as number) / this.getAvailableDistance();
  }

  @action
  getDistance() {
    if (this.axis !== "y") {
      return this.usesWindowScroll
        ? window.scrollX
        : this.viewElement?.scrollLeft;
    }
    return this.usesWindowScroll ? window.scrollY : this.viewElement?.scrollTop;
  }

  // TODO(typescript-pending): Missing view dimensions produce NaN until the view mounts.
  @action
  getAvailableDistance() {
    if (this.axis !== "y") {
      return this.usesWindowScroll
        ? document.body.scrollWidth - window.innerWidth
        : (this.viewElement?.scrollWidth as number) -
            (this.viewElement?.offsetWidth as number);
    }
    return this.usesWindowScroll
      ? document.body.scrollHeight - window.innerHeight
      : (this.viewElement?.scrollHeight as number) -
          (this.viewElement?.offsetHeight as number);
  }

  /** Move to a position on the active axis. */
  @action
  scrollTo(options?: ScrollOptions) {
    this.#scroll("scrollTo", options);
  }

  /** Scroll relative to the current position. */
  @action
  scrollBy(options?: ScrollOptions) {
    this.#scroll("scrollBy", options);
  }

  @action
  getScrollState() {
    const distance = this.getDistance();
    const availableDistance = this.getAvailableDistance();
    return {
      progress: (distance as number) / availableDistance,
      distance,
      availableDistance,
    };
  }

  @action
  cleanup() {
    if (this.overflowUpdateTask) {
      cancel(this.overflowUpdateTask);
      this.overflowUpdateTask = null;
    }

    if (this.resizeObserver) {
      this.resizeObserver.disconnect();
      this.resizeObserver = null;
    }
    this.viewOwner = null;
    this.viewElement = null;
    this.contentElement = null;
    this.startSpacerElement = null;
    this.endSpacerElement = null;
  }

  @action
  updateSpacerHeights(startHeight: number, endHeight: number) {
    if (this.startSpacerElement) {
      this.startSpacerElement.style.setProperty("height", startHeight + "px");
    }
    if (this.endSpacerElement) {
      this.endSpacerElement.style.setProperty("height", endHeight + "px");
    }
  }

  #observeElement(element: HTMLElement | null) {
    if (element && this.resizeObserver) {
      this.resizeObserver.observe(element, { box: "border-box" });
    }
  }

  #unobserveElement(element: HTMLElement | null) {
    if (element && this.resizeObserver) {
      this.resizeObserver.unobserve(element);
    }
  }

  #scroll(method: "scrollTo" | "scrollBy", options: ScrollOptions = {}) {
    const target = this.scrollTarget;
    if (!target) {
      return;
    }

    const { progress, distance, animationSettings } = options;

    const offset =
      distance ??
      (progress != null ? progress * this.getAvailableDistance() : NaN);

    if (Number.isNaN(Number(offset))) {
      return;
    }

    target[method]({
      [this.axis === "y" ? "top" : "left"]: offset,
      behavior: this.#getScrollBehavior(animationSettings),
    });
  }

  #getScrollBehavior(
    settings: AnimationSettings = { skip: "default" }
  ): ScrollBehavior {
    const skip = settings?.skip;

    if (skip === true) {
      return "instant";
    }
    if (skip === false) {
      return "smooth";
    }
    if (skip === "default") {
      return "auto";
    }
    return prefersReducedMotion() ? "instant" : "smooth";
  }
}
