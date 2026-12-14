import Component from "@glimmer/component";
import { cancel, scheduleOnce } from "@ember/runloop";
import { service } from "discourse/lib/service";
import discourseDebounce from "discourse/lib/debounce";
import { bind } from "discourse/lib/decorators";
import isZoomed from "discourse/lib/zoom-check";
import SiteService from "discourse/services/site";
import CapabilitiesService from "discourse/services/capabilities";
import AppEventsService from "discourse/services/app-events";

const KEYBOARD_DETECT_THRESHOLD = 150;

export default class DVirtualHeight extends Component {
  @service(() => SiteService) site;
  @service(() => CapabilitiesService) capabilities;
  @service(() => AppEventsService) appEvents;

  constructor() {
    super(...arguments);

    if (!window.visualViewport) {
      return;
    }

    // ChromeOS reports a desktop UA but its on-screen keyboard overlays the
    // page (it ignores `interactive-widget`), so it needs the same handling.
    if (
      !this.capabilities.isIpadOS &&
      !this.capabilities.isChromeOS &&
      this.site.desktopView
    ) {
      return;
    }

    scheduleOnce("afterRender", this, this.debouncedOnViewportResize);

    window.visualViewport.addEventListener(
      "resize",
      this.debouncedOnViewportResize
    );

    if (this.capabilities.isChromeOS) {
      // the browser pans the visual viewport to reveal the focused input
      window.visualViewport.addEventListener(
        "scroll",
        this._updateKeyboardOffset
      );
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);

    cancel(this.debouncedHandler);

    window.visualViewport.removeEventListener(
      "resize",
      this.debouncedOnViewportResize
    );
    window.visualViewport.removeEventListener(
      "scroll",
      this._updateKeyboardOffset
    );
  }

  setVH() {
    if (isZoomed()) {
      return;
    }

    const height = Math.round(window.visualViewport.height);

    if (this.previousHeight && Math.abs(this.previousHeight - height) <= 1) {
      return false;
    }

    this.previousHeight = height;

    document.documentElement.style.setProperty(
      "--composer-vh",
      `${height / 100}px`
    );
  }

  @bind
  debouncedOnViewportResize() {
    this.debouncedHandler = discourseDebounce(this, this.onViewportResize, 50);
  }

  @bind
  onViewportResize() {
    if (this.capabilities.isChromeOS) {
      this._updateKeyboardOffset();
    }

    const setVHresult = this.setVH();

    if (setVHresult === false) {
      return;
    }

    const docEl = document.documentElement;

    let keyboardVisible = false;

    let viewportWindowDiff = window.innerHeight - window.visualViewport.height;

    if (viewportWindowDiff > KEYBOARD_DETECT_THRESHOLD) {
      keyboardVisible = true;
    }

    this.appEvents.trigger("keyboard-visibility-change", keyboardVisible);

    keyboardVisible
      ? docEl.classList.add("keyboard-visible")
      : docEl.classList.remove("keyboard-visible");
  }

  // Gap between the layout viewport's bottom edge and the visible area's,
  // which fixed-bottom elements must clear to sit above the keyboard.
  @bind
  _updateKeyboardOffset() {
    const { height, offsetTop } = window.visualViewport;
    const offset = isZoomed()
      ? 0
      : Math.max(0, Math.round(window.innerHeight - offsetTop - height));

    document.documentElement.style.setProperty(
      "--keyboard-offset",
      `${offset}px`
    );
  }
}
