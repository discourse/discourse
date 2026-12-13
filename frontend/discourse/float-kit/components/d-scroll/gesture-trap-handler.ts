import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { isKeyboardVisible } from "discourse/lib/utilities";
import type DScrollView from "./view.gts";

type Axis = "x" | "y";
type Edge = `${Axis}${"Start" | "End"}`;

export type ScrollGestureTrap = boolean | Partial<Record<Axis | Edge, boolean>>;

export default class GestureTrapHandler {
  @tracked xTrap = false;
  @tracked yTrap = false;
  @tracked keyboardVisible = false;
  declare view: DScrollView;
  #isAtStart = false;
  #isAtEnd = false;
  #startSpyElement: Element | null = null;
  #endSpyElement: Element | null = null;
  #observer: IntersectionObserver | null = null;

  constructor(view: DScrollView) {
    this.view = view;
  }

  get needsObserver() {
    const values = this.#normalizedTrapValues;
    return values.xStart !== values.xEnd || values.yStart !== values.yEnd;
  }

  get #normalizedTrapValues() {
    const xStart = this.#getTrapValue("xStart", "x");
    const xEnd = this.#getTrapValue("xEnd", "x");
    const yStart = this.#getTrapValue("yStart", "y");
    const yEnd = this.#getTrapValue("yEnd", "y");

    if (this.view.axis === "y") {
      const x = xStart || xEnd;
      return { xStart: x, xEnd: x, yStart, yEnd };
    }

    const y = yStart || yEnd;
    return { xStart, xEnd, yStart: y, yEnd: y };
  }

  get swipeTrapIncapable() {
    return Boolean(this.view.args.pageScroll);
  }

  @action
  handleResize() {
    const nestedPreventionContainer = this.view.viewElement?.matches(
      '[data-d-scroll~="scroll-container"]:not([data-d-scroll~="swipe-trap-incapable"]) *, [data-d-sheet~="view"] *'
    );
    const nextKeyboardVisible =
      isKeyboardVisible() && !nestedPreventionContainer;
    if (this.keyboardVisible !== nextKeyboardVisible) {
      this.keyboardVisible = nextKeyboardVisible;
    }
  }

  setup() {
    const viewElement = this.view.viewElement;
    const axis = this.view.axis;
    const values = this.#normalizedTrapValues;

    this.xTrap = values.xStart;
    this.yTrap = values.yStart;
    this.handleResize();

    window.visualViewport?.addEventListener("resize", this.handleResize);

    if (!viewElement || !this.needsObserver) {
      return;
    }

    this.#observer = new IntersectionObserver(
      this.#handleIntersection.bind(this, axis, values),
      {
        root: viewElement,
        rootMargin: "0px",
        threshold: [1],
      }
    );

    if (this.#startSpyElement) {
      this.#observer.observe(this.#startSpyElement);
    }
    if (this.#endSpyElement) {
      this.#observer.observe(this.#endSpyElement);
    }
  }

  registerStartSpy(element: Element) {
    this.#startSpyElement = element;
    this.#observer?.observe(element);
  }

  unregisterStartSpy(element: Element) {
    this.#observer?.unobserve(element);
    this.#startSpyElement = null;
  }

  registerEndSpy(element: Element) {
    this.#endSpyElement = element;
    this.#observer?.observe(element);
  }

  unregisterEndSpy(element: Element) {
    this.#observer?.unobserve(element);
    this.#endSpyElement = null;
  }

  teardown() {
    window.visualViewport?.removeEventListener("resize", this.handleResize);

    this.#observer?.disconnect();
    this.#observer = null;

    if (this.keyboardVisible) {
      this.keyboardVisible = false;
    }
  }

  cleanup() {
    this.teardown();

    this.#startSpyElement = null;
    this.#endSpyElement = null;
  }

  #getTrapValue(edge: Edge, axis: Axis) {
    const trap = this.view.args.scrollGestureTrap;
    if (typeof trap === "boolean") {
      return trap;
    }
    if (!trap || typeof trap !== "object") {
      return false;
    }

    return typeof trap[edge] === "boolean" ? trap[edge] : trap[axis] === true;
  }

  #handleIntersection(
    axis: Axis | null,
    values: Record<Edge, boolean>,
    entries: IntersectionObserverEntry[]
  ) {
    for (const { target, isIntersecting } of entries) {
      const atStart = target === this.#startSpyElement;
      if (atStart) {
        this.#isAtStart = isIntersecting;
      } else if (target === this.#endSpyElement) {
        this.#isAtEnd = isIntersecting;
      } else {
        continue;
      }

      if (!isIntersecting) {
        continue;
      }

      const fits = this.#isAtStart && this.#isAtEnd;
      if (axis === "x") {
        this.xTrap = !fits && (atStart ? values.xStart : values.xEnd);
      } else {
        this.yTrap = !fits && (atStart ? values.yStart : values.yEnd);
      }
    }
  }
}
