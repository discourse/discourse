import { tracked } from "@glimmer/tracking";
import { cancel, next, type Timer } from "@ember/runloop";
import Service from "@ember/service";
import { isRailsTesting, isTesting } from "discourse/lib/environment";
import discourseLater from "discourse/lib/later";

/** Priority of an ARIA live-region announcement. */
export type AnnouncementType = "polite" | "assertive";

let clearAnnouncements = true;

// The shortest time between two changes to the live region. Chromium sends accessibility
// updates to screen readers in batches up to 150 ms apart (GetDeferredEventsDelay in
// ax_object_cache_impl.cc), and a screen reader is told only the text that differs between
// one batch and the next. Two changes inside one batch reach it as one: a clear followed by
// the same message looks like no change, so the repeat is never read. 175 ms keeps every
// change in a batch of its own, with a margin for timers that fire late.
const UPDATE_SPACING = 175;

/**
 * Reset announcements auto-clear functionality by enabling it.
 * When enabled, announcements will automatically clear after their configured delay.
 *
 * This function only works in test environments (Qunit and Rails).
 * Used to restore default behavior where announcements auto-clear.
 *
 * USE ONLY FOR TESTING PURPOSES
 */
export function enableClearA11yAnnouncementsInTests(): void {
  if (isTesting() || isRailsTesting()) {
    clearAnnouncements = true;
  }
}

/**
 * Disable announcements auto-clear functionality.
 * When disabled, announcements will remain visible until manually cleared.
 *
 * This function only works in test environments (Qunit and Rails).
 * Useful for testing that announcements persist for expected duration.
 *
 * USE ONLY FOR TESTING PURPOSES
 */
export function disableClearA11yAnnouncementsInTests(): void {
  if (isTesting() || isRailsTesting()) {
    clearAnnouncements = false;
  }
}

/**
 * Accessibility service that handles screen reader announcements and skip links.
 *
 * Key features:
 * - Makes screen reader announcements through one ARIA live region, set polite or assertive per message
 * - Manages skip links for keyboard navigation
 * - Uses tracked state for reactive announcements
 * - Spaces changes to the region so each one reaches the screen reader
 * - Provides both polite and assertive announcement levels
 *
 * @example
 * // Polite announcement
 * a11y.announce("Page loaded");
 *
 * // Assertive announcement, read before waiting polite ones
 * a11y.announce("Error occurred", "assertive");
 */
export default class A11y extends Service {
  /**
   * Flag to control visibility of skip links for keyboard navigation
   */
  @tracked showSkipLinks: boolean = true;

  /**
   * Reference date used to determine if relative dates need to be updated.
   * When this value changes, all relative dates consuming this value will be re-rendered.
   */
  @tracked autoUpdatingRelativeDateRef: Date = new Date();

  #region = new (class {
    /**
     * The text in the live region
     */
    @tracked text: string = "";

    /**
     * The politeness the live region currently has
     */
    @tracked level: AnnouncementType = "polite";

    // One waiting message per urgency, so a polite message never replaces an urgent one.
    #waiting: Record<AnnouncementType, string | null> = {
      assertive: null,
      polite: null,
    };
    #lastChange = -Infinity;
    #timer: Timer | null = null;

    get #next(): { message: string; type: AnnouncementType } | null {
      for (const type of ["assertive", "polite"] as const) {
        const message = this.#waiting[type];
        if (message !== null) {
          return { message, type };
        }
      }
      return null;
    }

    /**
     * Queues a message, replacing a waiting message of the same urgency. A waiting
     * assertive message is written before a waiting polite one. An empty message clears.
     * @param message - Message to announce
     * @param type - Type of announcement
     */
    push(message: string, type: AnnouncementType): void {
      if (message === "") {
        this.#waiting = { assertive: null, polite: null };
      } else {
        this.#waiting[type] = message;
      }
      this.#pump();
    }

    /**
     * Cancels the pending change
     */
    cancel(): void {
      if (this.#timer) {
        cancel(this.#timer);
        this.#timer = null;
      }
    }

    // Makes the next change once UPDATE_SPACING has passed since the last one. A message
    // matching the region's text is cleared first, because a screen reader reads only
    // text that changed. With nothing waiting, the region is cleared, so the next message,
    // even a repeat, can be written straight away.
    #pump(): void {
      if (this.#timer) {
        return;
      }

      const pending = this.#next;
      if (!pending && (this.text === "" || !clearAnnouncements)) {
        return;
      }

      const wait = this.#lastChange + UPDATE_SPACING - Date.now();
      if (wait > 0) {
        this.#timer = discourseLater(() => {
          this.#timer = null;
          this.#pump();
        }, wait);
        return;
      }

      if (!pending || this.text === pending.message) {
        this.text = "";
      } else {
        this.level = pending.type;
        this.text = pending.message;
        this.#waiting[pending.type] = null;
      }
      this.#lastChange = Date.now();
      this.#pump();
    }
  })();

  /**
   * Cleanup timers when service is destroyed
   */
  willDestroy(): void {
    super.willDestroy();
    this.#region.cancel();
  }

  /**
   * The text in the live region
   */
  get liveRegionText(): string {
    return this.#region.text;
  }

  /**
   * The politeness of the live region, set by the message it holds
   */
  get liveRegionLevel(): AnnouncementType {
    return this.#region.level;
  }

  /**
   * Gets the current assertive announcement message
   */
  get assertiveMessage(): string | undefined {
    return this.#messageOf("assertive");
  }

  /**
   * Gets the current polite announcement message
   */
  get politeMessage(): string | undefined {
    return this.#messageOf("polite");
  }

  /**
   * Announce a message to screen readers
   * @param message - The message to announce
   * @param type - The announcement type
   * @param clearDelay - Accepted for existing callers; the region clears once the message has been sent
   * @throws TypeError - If message is not a string
   * @throws Error - If clearDelay is not positive or type is invalid
   */
  announce(
    message: string,
    type: AnnouncementType = "polite",
    clearDelay: number = 2000
  ): void {
    if (typeof message !== "string") {
      throw new TypeError("The announced message must be a string");
    }

    clearDelay = Math.max(0, Number(clearDelay) || 0);
    if (clearDelay <= 0) {
      throw new Error("The clearDelay must be a positive number");
    }

    if (type !== "assertive" && type !== "polite") {
      throw new Error(
        `Invalid announcement type: ${type}. Expected 'polite' or 'assertive'.`
      );
    }

    const trimmed = message.trim();

    // Defer the tracked-state write out of the current render. `announce` is often
    // called from a render-driven data load (e.g. an async content resolution), and
    // writing tracked state synchronously during render trips Ember's
    // backtracking-rerender assertion.
    next(() => {
      if (this.isDestroying) {
        return;
      }

      this.#region.push(trimmed, type);
    });
  }

  #messageOf(type: AnnouncementType): string | undefined {
    const { level, text } = this.#region;
    return level === type && text !== "" ? text : undefined;
  }
}
