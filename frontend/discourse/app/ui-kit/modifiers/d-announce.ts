import { DEBUG } from "@glimmer/env";
import { warn } from "@ember/debug";
import { service } from "@ember/service";
import Modifier from "ember-modifier";
import type {
  AnnouncementType,
  default as A11yService,
} from "discourse/services/a11y";

const LIVE_ROLES = new Set(["alert", "status", "log"]);

function hasOwnLiveRegion(element: Element): boolean {
  const role = element.getAttribute("role");
  if (role !== null && LIVE_ROLES.has(role)) {
    return true;
  }

  const live = element.getAttribute("aria-live");
  return live !== null && live !== "off";
}

interface DAnnounceSignature {
  Element: Element;
  Args: {
    Positional: [];
    Named: {
      /**
       * Delay in milliseconds before the announcement clears from the live
       * region. Defaults to the `a11y` service's default.
       */
      clearDelay?: number;

      /** Whether the modifier announces. Defaults to `true`. */
      enabled?: boolean;

      /**
       * Changing this value re-announces the current text even when it matches
       * the previous announcement.
       */
      key?: unknown;

      /**
       * Priority of the announcement: `"assertive"` interrupts and `"polite"`
       * waits for a pause. Defaults to `"polite"`.
       */
      priority?: AnnouncementType;

      /**
       * Tracked value whose changes prompt re-reading the element's text.
       * Omit when the element is mounted and unmounted for each announcement.
       */
      watch?: unknown;
    };
  };
}

/**
 * Announces an element's rendered text to screen readers through the shared
 * `a11y` live regions when inserted, when its text changes, or when `key`
 * changes.
 */
export default class DAnnounceModifier extends Modifier<DAnnounceSignature> {
  @service declare a11y: A11yService;

  #hasAnnounced = false;
  #lastKey: unknown = undefined;
  #lastText: string | null = null;

  modify(
    element: Element,
    _positional: [],
    {
      clearDelay,
      enabled = true,
      key,
      priority = "polite",
      watch,
    }: DAnnounceSignature["Args"]["Named"]
  ) {
    // Subscribe to `watch` so Glimmer re-runs modify when the caller's value updates.
    void watch;

    if (!enabled) {
      this.#reset();
      return;
    }

    if (hasOwnLiveRegion(element)) {
      if (DEBUG) {
        warn(
          "d-announce: element already has a live-region role or aria-live attribute; skipping announcement to avoid speaking twice",
          false,
          { id: "discourse.d-announce.duplicate-live-region" }
        );
      }
      this.#reset();
      return;
    }

    const text = element.textContent?.trim() ?? "";
    if (!text) {
      this.#reset();
      return;
    }

    const textChanged = text !== this.#lastText;
    const keyChanged = this.#hasAnnounced && !Object.is(key, this.#lastKey);
    if (!this.#hasAnnounced || textChanged || keyChanged) {
      this.#hasAnnounced = true;
      this.#lastKey = key;
      this.#lastText = text;
      this.a11y.announce(text, priority, clearDelay);
    }
  }

  #reset() {
    this.#hasAnnounced = false;
    this.#lastKey = undefined;
    this.#lastText = null;
  }
}
