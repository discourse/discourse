import Component from "@glimmer/component";
import { registerDestructor } from "@ember/destroyable";
import { action } from "@ember/object";
import type Owner from "@ember/owner";
import { trustHTML } from "@ember/template";
import { modifier } from "ember-modifier";
import {
  type BehaviorHandler,
  processBehavior,
} from "discourse/float-kit/lib/behavior-handler";
import { isKeyboardVisible } from "discourse/lib/utilities";
import { capabilities } from "discourse/services/capabilities";
import mergeScrollAttributes from "../../modifiers/merge-scroll-attributes.ts";
import type SheetController from "../d-sheet/controller.js";
import type {
  default as ScrollController,
  ScrollConfiguration,
} from "./controller.ts";
import GestureTrapHandler, {
  type ScrollGestureTrap,
} from "./gesture-trap-handler.ts";
import isTextInput from "./is-text-input.ts";
import KeyboardFocusHandler from "./keyboard-focus-handler.ts";
import SafeAreaHandler, { type SafeAreaOptions } from "./safe-area-handler.ts";
import ensureScrollbarThickness from "./scrollbar-thickness.ts";

interface ViewArgs extends ScrollConfiguration {
  /** Controller yielded by the scroll root. */
  controller: ScrollController;
  /** Enclosing sheet used to determine the resting viewport. */
  sheet?: SheetController | null;
  /** Allow the browser to anchor the current scroll position. */
  scrollAnchoring?: boolean | null;
  /** Show the platform scrollbar. */
  nativeScrollbar?: boolean | null;
  /** Prevent automatic scrolling when an input gains focus. */
  nativeFocusScrollPrevention?: boolean | null;
  /** Allow scrolling past the edges of the content. */
  scrollGestureOvershoot?: boolean | null;
  /** CSS scroll padding applied to the viewport. */
  scrollPadding?: string | null;
  /** CSS name of the scroll-driven animation timeline. */
  scrollTimelineName?: string | null;
  /** Set to false while an enclosing sheet owns the gesture. */
  scrollGesture?: "auto" | false | null;
  /** How strictly to snap to scroll targets. */
  scrollSnapType?: "mandatory" | "proximity" | false | null;
  /** Keep gestures in the view at specific axes or edges. */
  scrollGestureTrap?: ScrollGestureTrap | null;
  /** Receive the current progress and distance as the view scrolls. */
  onScroll?:
    | ((
        event: ReturnType<ScrollController["getScrollState"]> & {
          nativeEvent: Event;
        }
      ) => void)
    | null;
  /** Customize how newly focused inputs are revealed. */
  onFocusInside?: BehaviorHandler<"scrollIntoView", FocusEvent>;
  /** Control keyboard dismissal when scrolling starts. */
  onScrollStart?: BehaviorHandler<"dismissKeyboard", Event>;
  /** The fallback for browsers without scrollend has no native event. */
  onScrollEnd?: BehaviorHandler<never, Event | null>;
}

function notifyScroll(
  controller: ScrollController,
  onScroll: ViewArgs["onScroll"],
  event: Event
) {
  onScroll?.({
    ...controller.getScrollState(),
    nativeEvent: event,
  });
}

export default class DScrollView extends Component<{
  Element: HTMLDivElement;
  Args: ViewArgs;
  Blocks: { default: [] };
}> {
  viewElement: HTMLElement | null = null;

  keyboardHandler = new KeyboardFocusHandler(this);
  safeAreaHandler = new SafeAreaHandler(this);
  gestureTrapHandler = new GestureTrapHandler(this);
  registerElement = modifier(
    (element: HTMLElement, [controller]: [ScrollController]) => {
      ensureScrollbarThickness(element.ownerDocument);
      this.viewElement = element;
      controller.registerView(element);
      controller.setupOverflowObserver();

      return () => {
        if (this.viewElement === element) {
          this.#resetScrollingState();
          this.viewElement = null;
        }

        controller.unregisterView(element);
      };
    }
  );
  manageGestureTrap = modifier<
    HTMLElement,
    [ViewArgs["axis"], ViewArgs["scrollGestureTrap"], ViewArgs["pageScroll"]]
  >(() => {
    this.gestureTrapHandler.setup();

    return () => this.gestureTrapHandler.teardown();
  });
  manageSafeArea = modifier<
    HTMLElement,
    [ViewArgs["axis"], ViewArgs["safeArea"], ViewArgs["sheet"]]
  >(() => {
    this.safeAreaHandler.setup();

    return () => this.safeAreaHandler.cleanup();
  });

  registerStartSpy = modifier((element: Element) => {
    this.gestureTrapHandler.registerStartSpy(element);
    return () => this.gestureTrapHandler.unregisterStartSpy(element);
  });
  registerEndSpy = modifier((element: Element) => {
    this.gestureTrapHandler.registerEndSpy(element);
    return () => this.gestureTrapHandler.unregisterEndSpy(element);
  });
  syncScrollTrapState = modifier(
    (
      _element: HTMLElement,
      [controller, scrollTrapX, scrollTrapY]: [
        ScrollController,
        boolean,
        boolean,
      ]
    ) => {
      controller.scrollTrapX = scrollTrapX;
      controller.scrollTrapY = scrollTrapY;
    }
  );

  configureController = modifier(
    (
      _element: HTMLElement,
      [controller, axis, pageScroll, safeArea, scrollAnimationSettings]: [
        ScrollController,
        ViewArgs["axis"],
        ViewArgs["pageScroll"],
        ViewArgs["safeArea"],
        ViewArgs["scrollAnimationSettings"],
      ]
    ) => {
      controller.configure({
        axis,
        pageScroll,
        safeArea,
        scrollAnimationSettings,
      });
    }
  );

  listenForPageScroll = modifier(
    (
      _element: HTMLElement,
      [controller, pageScroll, onScroll]: [
        ScrollController,
        ViewArgs["pageScroll"],
        ViewArgs["onScroll"],
      ]
    ) => {
      if (!pageScroll || typeof onScroll !== "function") {
        return;
      }

      const handleScroll = (event: Event) => {
        notifyScroll(controller, onScroll, event);
      };

      document.addEventListener("scroll", handleScroll);

      return () => document.removeEventListener("scroll", handleScroll);
    }
  );

  #scrollEndTimeout: ReturnType<typeof setTimeout> | null = null;

  #isScrolling = false;

  #repaintTimeout: ReturnType<typeof setTimeout> | null = null;

  #repaintElement: HTMLElement | null = null;

  #originalRepaintOpacity = "";

  #originalRepaintOpacityPriority = "";

  constructor(...args: [owner: Owner, args: ViewArgs]) {
    super(...args);

    const controller = this.controller;
    controller.registerViewOwner(this);

    registerDestructor(this, () => {
      controller.unregisterViewOwner(this);
      this.#resetScrollingState();
      this.#restoreRepaintElement();
      this.keyboardHandler.cleanup();
      this.safeAreaHandler.cleanup();
      this.gestureTrapHandler.cleanup();
    });
  }

  get controller() {
    return this.args.controller;
  }

  get needsSwipeTrapObserver() {
    return this.gestureTrapHandler.needsObserver;
  }

  get viewDataAttribute() {
    const parts = ["view"];
    const axis = this.axis;

    if (axis !== null) {
      parts.push(`axis-${axis}`);
    }

    if (this.args.pageScroll) {
      parts.push("page-scroll");
    }

    if (this.controller.scrollOngoing) {
      parts.push("scroll-ongoing");
    }

    const scrollAnimationToken = this.scrollAnimationDataAttribute;
    if (scrollAnimationToken) {
      parts.push(scrollAnimationToken);
    }

    return parts.join(" ");
  }

  get scrollContainerDataAttribute() {
    const parts = ["scroll-container"];
    const axis = this.axis;

    if (axis !== null) {
      parts.push(`axis-${axis}`);
    }

    if (this.args.pageScroll) {
      parts.push("page-scroll");
    }

    const {
      nativeScrollbar = true,
      scrollSnapType,
      scrollGesture = "auto",
    } = this.args;
    if (nativeScrollbar === true) {
      parts.push("native-scrollbar");
    } else if (nativeScrollbar === false) {
      parts.push("no-scrollbar");
    }

    if (this.args.scrollAnchoring === false) {
      parts.push("no-anchoring");
    }

    if (scrollSnapType === "proximity") {
      parts.push("snap-proximity");
    } else if (scrollSnapType === "mandatory") {
      parts.push("snap-mandatory");
    }

    if (this.args.scrollGestureOvershoot === false) {
      parts.push("no-overshoot");
    }

    const scrollAnimationToken = this.scrollAnimationDataAttribute;
    if (scrollAnimationToken) {
      parts.push(scrollAnimationToken);
    }

    if (this.scrollTrapX) {
      parts.push("trap-x");
    }
    if (this.scrollTrapY) {
      parts.push("trap-y");
    }

    if (scrollGesture !== "auto") {
      parts.push("no-scroll-gesture");
    }

    parts.push(this.controller.overflowX ? "overflow-x" : "no-overflow-x");
    parts.push(this.controller.overflowY ? "overflow-y" : "no-overflow-y");

    if (this.gestureTrapHandler.swipeTrapIncapable) {
      parts.push("swipe-trap-incapable");
    }

    return parts.join(" ");
  }

  get scrollAnimationDataAttribute() {
    const { scrollAnimationSettings = { skip: "auto" } } = this.args;
    switch (scrollAnimationSettings?.skip) {
      case true:
        return "scroll-skip";
      case false:
        return "scroll-smooth";
      case "auto":
        return "scroll-auto";
    }

    return null;
  }

  get combinedStyle() {
    const { scrollPadding = "auto", scrollTimelineName = "none" } = this.args;
    const padding =
      scrollPadding === null ? "" : `scroll-padding: ${scrollPadding}; `;
    return trustHTML(
      `${padding}scroll-timeline: ${scrollTimelineName} ${this.axis};`
    );
  }

  get shouldPreventNativeFocus() {
    return this.args.nativeFocusScrollPrevention === undefined
      ? true
      : this.args.nativeFocusScrollPrevention;
  }

  get scrollTrapX() {
    return this.gestureTrapHandler.xTrap;
  }

  get scrollTrapY() {
    const handler = this.gestureTrapHandler;
    return (
      (!capabilities.isAndroidChromiumBrowser && handler.yTrap) ||
      (handler.keyboardVisible && !handler.swipeTrapIncapable)
    );
  }

  get computedTabIndex() {
    const hasOverflow = this.controller.overflowX || this.controller.overflowY;
    if (hasOverflow) {
      return "0";
    }
    if (this.shouldPreventNativeFocus) {
      return "-1";
    }
    return undefined;
  }

  get computedRole() {
    return this.pageScroll ? undefined : "region";
  }

  get axis() {
    return this.args.axis === undefined ? "y" : this.args.axis;
  }

  get scrollGestureTrap() {
    return this.args.scrollGestureTrap;
  }

  get pageScroll() {
    return this.args.pageScroll;
  }

  get safeArea() {
    return this.args.safeArea;
  }

  get sheet() {
    return this.args.sheet;
  }

  get startSpyDataScroll() {
    return `spy spy-start axis-${this.axis}`;
  }

  get endSpyDataScroll() {
    return `spy spy-end axis-${this.axis}`;
  }

  get shouldRenderSpacers() {
    return this.axis === "y";
  }

  get startSpacerDataScroll() {
    return [
      "start-spacer",
      `axis-${this.axis}`,
      this.args.pageScroll && "page-scroll",
    ]
      .filter(Boolean)
      .join(" ");
  }

  get endSpacerDataScroll() {
    return [
      "end-spacer",
      `axis-${this.axis}`,
      this.args.pageScroll && "page-scroll",
    ]
      .filter(Boolean)
      .join(" ");
  }

  updateSafeArea(options?: SafeAreaOptions) {
    return this.safeAreaHandler.update(options);
  }

  getViewBoundsWithBorder() {
    return this.safeAreaHandler.getViewBoundsWithBorder();
  }

  getVisualViewportBounds() {
    return this.safeAreaHandler.getVisualViewportBounds();
  }

  @action
  onScrollEvent(event: Event) {
    notifyScroll(this.controller, this.args.onScroll, event);

    if (!this.#isScrolling) {
      this.#isScrolling = true;
      this.#handleScrollStart(event);
      this.controller.setScrollOngoing(true);
    }

    this.#clearScrollEndTimeout();
    this.#scrollEndTimeout = setTimeout(() => {
      this.#scrollEndTimeout = null;
      this.#isScrolling = false;
      this.controller.setScrollOngoing(false);
      if (!("onscrollend" in window)) {
        this.handleScrollEnd(null);
      }
    }, 90);
  }

  @action
  handleScrollEnd(event: Event | null) {
    this.keyboardHandler.scrollTriggeredByFocus = false;

    processBehavior({
      nativeEvent: event,
      defaultBehavior: {},
      handler: this.args.onScrollEnd,
    });

    const activeElement = document.activeElement;
    if (!capabilities.isIOS || !isTextInput(activeElement)) {
      return;
    }

    if (this.#repaintTimeout === null) {
      this.#repaintElement = activeElement;
      this.#originalRepaintOpacity =
        activeElement.style.getPropertyValue("opacity");
      this.#originalRepaintOpacityPriority =
        activeElement.style.getPropertyPriority("opacity");
      activeElement.style.setProperty("opacity", "0.9999", "important");
    }

    clearTimeout(this.#repaintTimeout!);
    this.#repaintTimeout = setTimeout(() => {
      this.#repaintTimeout = null;
      this.#restoreRepaintElement();
    }, 55);
  }

  @action
  onFocusInsideEvent(event: FocusEvent) {
    const target = event.target;

    if (target === this.viewElement) {
      return;
    }

    const { scrollIntoView } = processBehavior({
      nativeEvent: event,
      defaultBehavior: { scrollIntoView: true },
      handler: this.args.onFocusInside,
    });

    this.keyboardHandler.handleFocus(event, scrollIntoView);
  }

  @action
  onBlurInsideEvent(event: FocusEvent) {
    this.keyboardHandler.handleBlur(event);
  }

  #clearScrollEndTimeout() {
    if (this.#scrollEndTimeout !== null) {
      clearTimeout(this.#scrollEndTimeout);
      this.#scrollEndTimeout = null;
    }
  }

  #resetScrollingState() {
    this.#clearScrollEndTimeout();
    this.#isScrolling = false;
  }

  #restoreRepaintElement() {
    if (this.#repaintTimeout !== null) {
      clearTimeout(this.#repaintTimeout);
      this.#repaintTimeout = null;
    }

    if (!this.#repaintElement) {
      return;
    }

    const repaintElement = this.#repaintElement;
    this.#repaintElement = null;

    if (
      repaintElement.style.getPropertyValue("opacity") === "0.9999" &&
      repaintElement.style.getPropertyPriority("opacity") === "important"
    ) {
      if (this.#originalRepaintOpacity === "") {
        repaintElement.style.removeProperty("opacity");
      } else {
        repaintElement.style.setProperty(
          "opacity",
          this.#originalRepaintOpacity,
          this.#originalRepaintOpacityPriority
        );
      }
    }

    this.#originalRepaintOpacity = "";
    this.#originalRepaintOpacityPriority = "";
  }

  #handleScrollStart(event: Event) {
    const { dismissKeyboard } = processBehavior({
      nativeEvent: event,
      defaultBehavior: { dismissKeyboard: false },
      handler: this.args.onScrollStart,
    });

    if (
      dismissKeyboard &&
      !this.keyboardHandler.scrollTriggeredByFocus &&
      isKeyboardVisible() &&
      this.viewElement
    ) {
      this.viewElement.focus({ preventScroll: true });
    }
  }

  <template>
    <div
      ...attributes
      {{mergeScrollAttributes this.viewDataAttribute}}
      {{this.configureController
        this.controller
        @axis
        @pageScroll
        @safeArea
        @scrollAnimationSettings
      }}
      {{this.listenForPageScroll this.controller @pageScroll @onScroll}}
    >
      {{yield}}
    </div>
  </template>
}
