import { tracked } from "@glimmer/tracking";
import deprecated from "discourse/lib/deprecated";
import { isRailsTesting, isTesting } from "discourse/lib/environment";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import Mobile from "discourse/lib/mobile";
import TrackedMediaQuery from "discourse/lib/tracked-media-query";

const APPLE_NAVIGATOR_PLATFORMS = /iPhone|iPod|iPad|Macintosh|MacIntel/;
const APPLE_USER_AGENT_DATA_PLATFORM = /macOS/;

declare global {
  interface Window {
    /** Set only by old Internet Explorer on Windows Phone. */
    MSStream?: unknown;
    /** Set only by Presto-based Opera. */
    opera?: unknown;
    /** Set by Chromium-based browsers. */
    chrome?: unknown;
    /** Set by the Discourse Hub app when its webview handles download messages. */
    __discourseHubDownloadBridge?: boolean;
  }

  interface Navigator {
    /** Set by iOS Safari when the page runs from the home screen. */
    standalone?: boolean;
    /** User-Agent Client Hints, where the browser supports them. */
    userAgentData?: { platform: string; brands?: Array<{ brand: string }> };
  }
}

/** A responsive breakpoint, matching those in viewport.scss. */
export type ViewportBreakpoint = "sm" | "md" | "lg" | "xl" | "2xl";

const ua = navigator.userAgent;

const anyPointerCoarseQuery = new TrackedMediaQuery("(any-pointer: coarse)");
const pointerCoarseQuery = new TrackedMediaQuery("(pointer: coarse)");

/**
 * The primary pointer, not `any-pointer`: a phone with stylus support reports
 * a fine pointer among its inputs while its primary pointer stays coarse.
 */
const finePointerQuery = new TrackedMediaQuery("(pointer: fine)");

/**
 * Keys an on-screen keyboard never sends: a keydown for one of them proves a
 * physical keyboard.
 */
const PHYSICAL_KEYBOARD_KEYS = new Set(["Meta", "Control", "Alt", "Tab"]);

const keyboardSeen = tracked(false);

/** Forgets any keyboard use seen so far; for test isolation. */
export function resetKeyboardEvidence() {
  keyboardSeen.value = false;
}

/** Records that a physical keyboard has been used. */
export function noteKeyboardEvidence() {
  keyboardSeen.value = true;
}

/**
 * How the user last interacted with the page: a key press, a pointer press, or a "virtual"
 * interaction that arrived with neither, which is what assistive technology produces.
 */
type InteractionModality = "keyboard" | "pointer" | "virtual";

let modality: InteractionModality = "pointer";
let hasEventBeforeFocus = false;
let hasBlurredWindowRecently = false;

/** Forgets how the user last interacted with the page; for test isolation. */
export function resetInteractionModality() {
  modality = "pointer";
  hasEventBeforeFocus = false;
  hasBlurredWindowRecently = false;
}

let siteInitialized = false;

class _Capabilities {
  isAndroid = ua.includes("Android");
  isChromeOS = ua.includes("CrOS");
  isWinphone = ua.includes("Windows Phone");
  isIpadOS = ua.includes("Mac OS") && !/iPhone|iPod/.test(ua) && this.touch;
  isIOS = (/iPhone|iPod/.test(ua) || this.isIpadOS) && !window.MSStream;
  // iPadOS Safari masquerades as desktop macOS (frozen "Mac OS X 10_15_7"
  // token); Safari's Version/ token tracks the iOS version there instead.
  iosMajorVersion = this.isIOS
    ? parseInt(
        // With no match, parseInt gets `undefined` and returns NaN, which falls back to null.
        (ua.match(/(?:iPhone|iPad|iPod).*? OS (\d+)_/)?.[1] ??
          ua.match(/Version\/(\d+)/)?.[1]) as string,
        10
      ) || null
    : null;
  isAppleMobile = this.isIOS || this.isIpadOS;
  isApple = Boolean(
    APPLE_NAVIGATOR_PLATFORMS.test(navigator.platform) ||
    (navigator.userAgentData &&
      APPLE_USER_AGENT_DATA_PLATFORM.test(navigator.userAgentData.platform))
  );

  isOpera = !!window.opera || ua.includes(" OPR/");
  isFirefox = ua.includes("Firefox");
  isChrome = !!window.chrome && !this.isOpera;
  isSafari =
    ua.includes("Safari") && !ua.includes("Chrome") && !ua.includes("Chromium");

  isChromium =
    navigator.userAgentData?.brands?.some(
      ({ brand }) => brand === "Chromium"
    ) || ua.includes("Chrome");

  isWebKit = !this.isChromium && /Safari|iPhone/.test(ua);

  hasContactPicker = "contacts" in navigator && "ContactsManager" in window;

  canVibrate = "vibrate" in navigator;

  isPwa =
    window.matchMedia("(display-mode: standalone)").matches ||
    window.navigator.standalone ||
    document.referrer.includes("android-app://");
  isiOSPWA = this.isPwa && this.isIOS;

  wasLaunchedFromDiscourseHub =
    window.location.search.includes("discourse_app=1");
  isAppWebview = window.ReactNativeWebView !== undefined;
  // Set by the Discourse Hub app via `injectedJavaScriptBeforeContentLoaded`
  // once it ships a WebView message handler for `{ type: "download" }`.
  // Lets us feature-detect support instead of assuming every app webview
  // build understands the bridge protocol (older installed builds won't).
  hubDownloadBridgeSupported = window.__discourseHubDownloadBridge === true;

  /**
   * Defines the responsive viewport breakpoints and their media queries.
   * Reduces the breakpoint entries into viewport properties that can be accessed
   * to check if each breakpoint matches the current viewport size.
   *
   * - `sm` is true if the viewport width is at least 40rem.
   * - `md` is true if the viewport width is at least 48rem.
   * - `lg` is true if the viewport width is at least 64rem.
   * - `xl` is true if the viewport width is at least 80rem.
   * - `2xl` is true if the viewport width is at least 96rem.
   *
   * Reading a breakpoint during the site initialization phase throws in tests and is deprecated
   * elsewhere.
   */
  viewport = Array.from(
    // Values match those in viewport.scss
    Object.entries({
      sm: new TrackedMediaQuery("(min-width: 40rem)"),
      md: new TrackedMediaQuery("(min-width: 48rem)"),
      lg: new TrackedMediaQuery("(min-width: 64rem)"),
      xl: new TrackedMediaQuery("(min-width: 80rem)"),
      "2xl": new TrackedMediaQuery("(min-width: 96rem)"),
    })
  ).reduce((obj, [key, breakpointQuery]) => {
    Object.defineProperty(obj, key, {
      get(this: object) {
        siteInitialized ||= getOwnerWithFallback(this).lookup(
          "-application-instance:main"
        )?._booted;

        if (!siteInitialized) {
          if (isTesting() || isRailsTesting()) {
            throw new Error(
              `Accessing \`capabilities.viewport.${key}\` during the site initialization phase. Move these checks ` +
                `to a component, transformer, or API callback that executes during page rendering.`
            );
          }

          deprecated(
            `Accessing \`capabilities.viewport.${key}\` during the site initialization phase is not recommended. ` +
              `Using these values during initialization can lead to errors and inconsistencies when the browser ` +
              `window is resized. Please move these checks to a component, transformer, or API callback that ` +
              `executes during page rendering.`,
            {
              id: "discourse.static-viewport-initialization",
              url: "https://meta.discourse.org/t/367810",
            }
          );
        }

        return breakpointQuery.matches;
      },
    });

    return obj;
  }, {}) as Record<ViewportBreakpoint, boolean>;

  #isMobileDevice =
    Mobile.mobileForced || (ua.includes("Mobile") && !ua.includes("iPad"));
  #noteKeyboardEvent = (event: KeyboardEvent) => {
    if (keyboardSeen.value || event.isComposing) {
      return;
    }

    if (
      PHYSICAL_KEYBOARD_KEYS.has(event.key) ||
      event.metaKey ||
      event.ctrlKey ||
      event.altKey
    ) {
      noteKeyboardEvidence();
    }
  };

  #noteKey = () => {
    modality = "keyboard";
    hasEventBeforeFocus = true;
  };
  #notePointer = () => {
    modality = "pointer";
    hasEventBeforeFocus = true;
  };
  #noteClick = (event: MouseEvent) => {
    if (this.#isVirtualClick(event)) {
      modality = "virtual";
      hasEventBeforeFocus = true;
    }
  };
  #noteFocus = (event: FocusEvent) => {
    if (event.target === document || event.target === window) {
      return;
    }
    // Focus with no key or pointer press before it was moved by assistive technology, unless
    // the window itself just regained focus and restored it.
    if (!hasEventBeforeFocus && !hasBlurredWindowRecently) {
      modality = "virtual";
    }
    hasEventBeforeFocus = false;
    hasBlurredWindowRecently = false;
  };
  #noteWindowBlur = () => {
    hasBlurredWindowRecently = true;
  };

  constructor() {
    document.addEventListener("keydown", this.#noteKeyboardEvent, {
      capture: true,
      passive: true,
    });
    document.addEventListener("keydown", this.#noteKey, true);
    document.addEventListener("pointerdown", this.#notePointer, true);
    document.addEventListener("mousedown", this.#notePointer, true);
    document.addEventListener("click", this.#noteClick, true);
    document.addEventListener("focus", this.#noteFocus, true);
    window.addEventListener("blur", this.#noteWindowBlur, false);
  }

  get isMobileDevice() {
    return this.#isMobileDevice;
  }

  get touch() {
    return anyPointerCoarseQuery.matches;
  }

  /**
   * Whether the primary pointer is coarse, i.e. the device is touch-first.
   * Unlike {@link touch}, this stays false on a mouse-driven machine that
   * also has a touch screen.
   *
   * @returns Whether the primary pointer is coarse.
   */
  get touchFirst() {
    return pointerCoarseQuery.matches;
  }

  /**
   * Whether the device is likely to have a physical keyboard, so keyboard
   * shortcuts are worth showing. There is no direct signal for this, so it is
   * inferred: a fine primary pointer (mouse or trackpad) implies a desktop-class
   * setup, and a keydown for a key on-screen keyboards never send proves one
   * for the rest of the session.
   */
  get hasKeyboard() {
    return finePointerQuery.matches || keyboardSeen.value;
  }

  /** Whether a keydown only a physical keyboard sends has been seen. */
  get hasKeyboardEvidence() {
    return keyboardSeen.value;
  }

  /**
   * Whether a screen reader is likely driving a touch device: the latest interaction on iOS or
   * Android came from assistive technology rather than a key or a finger. Such readers ignore
   * `aria-activedescendant`, so a list should move real focus through its options instead.
   *
   * @returns Whether a touch screen reader drove the latest interaction.
   */
  get isTouchScreenReader(): boolean {
    return (this.isIOS || this.isAndroid) && modality === "virtual";
  }

  get userHasBeenActive() {
    return (
      !("userActivation" in navigator) || navigator.userActivation.hasBeenActive
    );
  }

  get supportsServiceWorker() {
    return (
      "serviceWorker" in navigator &&
      typeof ServiceWorkerRegistration !== "undefined" &&
      !this.isAppWebview &&
      navigator.serviceWorker.controller &&
      navigator.serviceWorker.controller.state === "activated"
    );
  }

  get isAndroidChromiumBrowser() {
    return (
      this.isAndroid &&
      this.isChromium &&
      !window.matchMedia(
        "(display-mode: standalone), (display-mode: minimal-ui), (display-mode: fullscreen)"
      ).matches
    );
  }

  get isStandaloneWithBlackTranslucent() {
    if (!window.navigator.standalone) {
      return false;
    }
    const viewport = document.querySelector<HTMLMetaElement>(
      "meta[name='viewport']"
    );
    const webAppCapable = document.querySelector<HTMLMetaElement>(
      "meta[name='apple-mobile-web-app-capable']"
    );
    const statusBarStyle = document.querySelector<HTMLMetaElement>(
      "meta[name='apple-mobile-web-app-status-bar-style']"
    );
    return (
      viewport?.content.includes("viewport-fit=cover") &&
      webAppCapable?.content === "yes" &&
      statusBarStyle?.content === "black-translucent"
    );
  }

  /**
   * Whether a click came from assistive technology, a keyboard or `element.click()` rather than
   * a pointer. Browsers report `detail` 0 for such clicks; NVDA and JAWS in Firefox send an empty
   * `pointerType`, and Android TalkBack sends a click with `buttons` set.
   *
   * @param event - The click to classify.
   * @returns Whether the click was virtual.
   */
  #isVirtualClick(event: MouseEvent): boolean {
    const pointerType = (event as PointerEvent).pointerType;
    if (pointerType === "" && event.isTrusted) {
      return true;
    }
    if (this.isAndroid && pointerType) {
      return event.type === "click" && event.buttons === 1;
    }
    return event.detail === 0 && !pointerType;
  }
}

export const capabilities = new _Capabilities();

export type CapabilitiesService = _Capabilities;

export default class CapabilitiesServiceShim {
  static isServiceFactory = true;

  static create() {
    return capabilities;
  }
}
