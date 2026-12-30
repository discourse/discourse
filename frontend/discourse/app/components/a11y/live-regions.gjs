import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { trackedArray } from "@ember/reactive/collections";
import { cancel, later, next } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { isTesting } from "discourse/lib/environment";
import discourseLater from "discourse/lib/later";
import DConditionalInElement from "discourse/ui-kit/d-conditional-in-element";

/**
 * How long, in milliseconds, a live element waits in the page, empty, before it may be given
 * text. VoiceOver ignores a new polite element that gets its text sooner than about 250 ms after
 * it was added; 300 ms leaves a margin.
 */
export const MIN_ELEMENT_AGE = 300;

/**
 * How long, in milliseconds, polite messages wait after an assertive message was given its
 * element. VoiceOver lets a polite message read right after an urgent one cut the urgent one off.
 */
export const ASSERTIVE_GUARD = 1500;

/**
 * How long, in milliseconds, a polite message waits after it was written before it is shown. An
 * assertive message written just after it is then shown first: VoiceOver speaks only the first
 * of two announcements that arrive close together.
 */
export const POLITE_HOLD = 200;

let useRealDelaysInTests = false;

/**
 * Restores real VoiceOver live-region timing delays in QUnit tests that assert
 * on `MIN_ELEMENT_AGE`, `POLITE_HOLD`, or `ASSERTIVE_GUARD`.
 *
 * USE ONLY FOR TESTING PURPOSES
 */
export function enableA11yLiveRegionDelaysInTests() {
  if (isTesting()) {
    useRealDelaysInTests = true;
  }
}

/**
 * Resets live-region timing delays in QUnit tests back to zero so unrelated
 * tests do not sleep waiting on VoiceOver aging windows.
 *
 * USE ONLY FOR TESTING PURPOSES
 */
export function disableA11yLiveRegionDelaysInTests() {
  if (isTesting()) {
    useRealDelaysInTests = false;
  }
}

let nextElementId = 1;

/**
 * Shared by the two regions, so the polite one can hold its messages while an assertive message
 * waits for its element or was filled less than `ASSERTIVE_GUARD` ago.
 */
class AssertiveGuard {
  #filledAt = -Infinity;
  #waiting = false;
  #listeners = new Set();
  #serviceWrites;
  #seenWrites = null;

  /**
   * @param {Function} serviceWrites - Returns the service's current count of assertive writes.
   */
  constructor(serviceWrites) {
    this.#serviceWrites = serviceWrites;
  }

  /**
   * How much longer a polite message has to wait.
   *
   * @param {number} now - The current `performance.now()`.
   * @returns {number|null} Milliseconds to wait, or `null` while an assertive message is still
   *   waiting for its element; the guard then calls its listeners once that message settles.
   */
  politeWait(now) {
    if (this.#waiting) {
      return null;
    }
    return Math.max(0, this.#filledAt + ASSERTIVE_GUARD - now);
  }

  /** An assertive message is waiting for its element. */
  assertiveQueued() {
    this.#waiting = true;
  }

  /**
   * The assertive region has seen the service's writes up to `writeCount`.
   *
   * @param {number} writeCount - The write count it has handled.
   */
  assertiveSeen(writeCount) {
    this.#seenWrites = writeCount;
  }

  /**
   * Whether the service has an assertive write that its region has not seen yet.
   *
   * @returns {boolean}
   */
  hasUnseenAssertive() {
    return (
      this.#seenWrites !== null && this.#serviceWrites() !== this.#seenWrites
    );
  }

  /**
   * The waiting assertive message was filled, or dropped.
   *
   * @param {number|null} filledAt - When it was filled, or `null` if it was dropped.
   */
  assertiveSettled(filledAt) {
    this.#waiting = false;
    if (filledAt !== null) {
      this.#filledAt = filledAt;
    }
    this.#listeners.forEach((listener) => listener());
  }

  /**
   * Calls `listener` whenever an assertive message settles.
   *
   * @param {Function} listener - Called with no arguments.
   * @returns {Function} Stops the calls.
   */
  onSettled(listener) {
    this.#listeners.add(listener);
    return () => this.#listeners.delete(listener);
  }
}

/**
 * What a region has taken from the service and not shown yet, and which of the service's writes
 * and empty announcements it has handled. The parent keeps it, because the regions are rendered
 * anew whenever an open modal dialog takes them or gives them back. The service may already have
 * cleared a message that is still waiting, or still hold one that was already shown.
 */
class PendingMessage {
  text = null;
  since = null;
  clearDelay = 0;
  expireAfterFill = false;
  assertiveWaiting = false;
  handledEmpties = null;
  handledWrites = null;
}

/** One live element of a region and the text it holds. */
class LiveElement {
  @tracked text = "";
  id = nextElementId++;

  /** When the element entered the page, or `null` until it has rendered. */
  addedAt = null;
}

/**
 * A live region that keeps one empty live element ready ahead of time. A message goes into that
 * element once it has been in the page for `MIN_ELEMENT_AGE`, and a new empty one is added for
 * the next message. VoiceOver stays silent when an element is given a text it already said, even
 * if it was emptied in between, so an element that held a message is removed, never written
 * again. A newer message that arrives while the element is still too young replaces the waiting
 * one, so fast typing reads the latest result. The id sits on a wrapper that is not itself live,
 * and idle elements hold nothing: an idle character is read aloud whenever a message clears.
 */
class LiveRegion extends Component {
  /** Records when each live element entered the page, so a message can wait for it to age. */
  stampAdded = modifier((element, [entry]) => {
    entry.addedAt ??= performance.now();
  });

  /**
   * Reacts to every write and clear of the service's message for this region. An empty
   * announcement drops a message that is still waiting; the timed clear that follows every
   * message does not, and is put off until the message has been shown for its clear delay.
   */
  sync = modifier((element, [writeCount, text, emptyCount, clearDelay]) => {
    const isWrite = writeCount !== this.#pending.handledWrites;
    const isEmptied =
      this.#pending.handledEmpties !== null &&
      emptyCount !== this.#pending.handledEmpties;
    this.#pending.handledWrites = writeCount;
    this.#pending.handledEmpties = emptyCount;
    if (!this.#isPolite) {
      this.args.guard.assertiveSeen(writeCount);
    }

    if (text) {
      if (isWrite) {
        this.#pending.clearDelay = clearDelay ?? 0;
        this.#pending.expireAfterFill = false;
        this.#queue(text);
      }
    } else if (isEmptied) {
      this.#clear();
    } else {
      this.#expire();
    }
  });
  #elements = trackedArray([new LiveElement()]);
  #filled = null;
  #filledAt = 0;
  #fillTimer = null;
  #expiryTimer = null;
  #stopListening = null;

  constructor() {
    super(...arguments);
    if (this.#isPolite) {
      this.#stopListening = this.args.guard.onSettled(() => {
        if (this.#pending.text && !this.isDestroying) {
          this.#schedule();
        }
      });
    }

    // A message the previous rendering of this region was still holding.
    if (this.#pending.text) {
      this.#schedule();
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#fillTimer);
    cancel(this.#expiryTimer);
    this.#stopListening?.();
  }

  get elements() {
    return this.#elements;
  }

  get #isPolite() {
    return this.args.live === "polite";
  }

  get #pending() {
    return this.args.pending;
  }

  /**
   * Holds `text` until the empty element has aged enough. Ember's `later` is used rather than
   * `discourseLater` so real VoiceOver aging delays apply in production; QUnit tests collapse
   * numeric waits to zero unless they call `enableA11yLiveRegionDelaysInTests()`.
   *
   * @param {string} text - The message to announce.
   */
  #queue(text) {
    // The hold counts from the first message still waiting, so fast typing is not put off.
    this.#pending.since ??= performance.now();
    this.#pending.text = text;
    if (!this.#isPolite && !this.#pending.assertiveWaiting) {
      this.#pending.assertiveWaiting = true;
      this.args.guard.assertiveQueued();
    }
    if (this.#fillTimer) {
      return;
    }

    this.#schedule();
  }

  /**
   * Arms the fill for the pending message: once the empty element is old enough and, for a polite
   * message, once no assertive message is waiting or was filled less than `ASSERTIVE_GUARD` ago.
   */
  #schedule() {
    cancel(this.#fillTimer);
    this.#fillTimer = null;

    const wait = this.#remainingWait(performance.now());
    if (wait !== null) {
      this.#fillTimer = later(() => this.#fill(), wait);
    }
  }

  /**
   * How long the pending message still has to wait: for the empty element to age, and for a polite
   * message, for its hold and the assertive guard.
   *
   * @param {number} now - The current `performance.now()`.
   * @returns {number|null} Milliseconds, or `null` while an assertive message is still waiting;
   *   the guard then calls back once it settles.
   */
  #remainingWait(now) {
    if (isTesting() && !useRealDelaysInTests) {
      if (this.#isPolite && this.args.guard.politeWait(now) === null) {
        return null;
      }
      return 0;
    }

    const spare = this.#elements.at(-1);
    let wait =
      spare.addedAt === null
        ? MIN_ELEMENT_AGE
        : MIN_ELEMENT_AGE - (now - spare.addedAt);

    if (this.#isPolite) {
      const guardWait = this.args.guard.politeWait(now);
      if (guardWait === null) {
        return null;
      }
      wait = Math.max(wait, guardWait, this.#pending.since + POLITE_HOLD - now);
    }

    return Math.max(0, wait);
  }

  #fill() {
    this.#fillTimer = null;
    if (this.isDestroying) {
      return;
    }

    // Backburner runs every timer that is due in one flush, so a write or an empty announcement
    // can land just before this fill, and the regions only see it once the flush renders. They are
    // read only here, outside rendering, so a region does not track them.
    if (
      this.#hasUnseenChange() ||
      (this.#isPolite && this.args.guard.hasUnseenAssertive())
    ) {
      this.#fillTimer = next(() => this.#fill());
      return;
    }

    // Checked again when the timer fires: an assertive message can have arrived since it was
    // armed, and the run loop counts whole milliseconds of `Date.now()`, so a timer can fire a
    // fraction early by this clock.
    if (this.#remainingWait(performance.now()) !== 0) {
      this.#schedule();
      return;
    }

    const text = this.#pending.text;
    this.#pending.text = null;
    this.#pending.since = null;
    if (!text) {
      return;
    }

    cancel(this.#expiryTimer);
    this.#expiryTimer = null;
    this.#removeFilled();
    const spare = this.#elements.at(-1);
    spare.text = text;
    this.#filled = spare;
    this.#filledAt = performance.now();
    this.#elements.push(new LiveElement());
    this.#settleAssertive(this.#filledAt);

    if (this.#pending.expireAfterFill) {
      this.#pending.expireAfterFill = false;
      this.#armExpiry();
    }
  }

  /**
   * Handles the timed clear of the service's message. A message still waiting is shown anyway
   * and removed a clear delay after that; a shown one is removed no sooner than a clear delay
   * after it was shown.
   */
  #expire() {
    if (this.#pending.text) {
      this.#pending.expireAfterFill = true;
    } else if (this.#filled) {
      this.#armExpiry();
    }
  }

  #armExpiry() {
    cancel(this.#expiryTimer);
    const wait = this.#filledAt + this.#pending.clearDelay - performance.now();
    const timer = discourseLater(
      () => {
        // A removal that falls due in the same flush as a newer fill runs after it even though
        // the fill cancelled it, because Backburner queues every due timer first.
        if (this.#expiryTimer !== timer) {
          return;
        }

        this.#expiryTimer = null;
        if (!this.isDestroying) {
          this.#removeFilled();
        }
      },
      Math.max(0, wait)
    );
    this.#expiryTimer = timer;
  }

  /**
   * Tells the guard that this region's waiting assertive message was filled or dropped.
   *
   * @param {number|null} filledAt - When it was filled, or `null` if it was dropped.
   */
  #settleAssertive(filledAt) {
    if (this.#pending.assertiveWaiting) {
      this.#pending.assertiveWaiting = false;
      this.args.guard.assertiveSettled(filledAt);
    }
  }

  #clear() {
    this.#pending.text = null;
    this.#pending.since = null;
    this.#pending.expireAfterFill = false;
    cancel(this.#fillTimer);
    this.#fillTimer = null;
    cancel(this.#expiryTimer);
    this.#expiryTimer = null;
    this.#settleAssertive(null);

    if (!this.#filled) {
      return;
    }

    // Tracked state read by this render must not change during it.
    next(() => {
      if (!this.isDestroying) {
        this.#removeFilled();
      }
    });
  }

  /**
   * Whether the service has written to or emptied this region since `sync` last ran.
   *
   * @returns {boolean}
   */
  #hasUnseenChange() {
    return (
      this.args.writeCount !== this.#pending.handledWrites ||
      this.args.emptyCount !== this.#pending.handledEmpties
    );
  }

  #removeFilled() {
    const index = this.#elements.indexOf(this.#filled);
    if (index !== -1) {
      this.#elements.splice(index, 1);
    }
    this.#filled = null;
  }

  <template>
    <div
      class="sr-only"
      id={{@id}}
      {{this.sync @writeCount @text @emptyCount @clearDelay}}
    >
      {{#each this.elements key="id" as |entry|}}
        <div
          aria-atomic="true"
          aria-live={{@live}}
          role={{@role}}
          {{this.stampAdded entry}}
        >
          {{~entry.text~}}
        </div>
      {{/each}}
    </div>
  </template>
}

export default class A11yLiveRegions extends Component {
  @service a11y;

  assertivePending = new PendingMessage();
  guard = new AssertiveGuard(() => this.a11y.liveRegionWriteCount("assertive"));
  politePending = new PendingMessage();

  get assertiveClearDelay() {
    return this.a11y.liveRegionClearDelay("assertive");
  }

  get assertiveEmptyCount() {
    return this.a11y.liveRegionEmptyCount("assertive");
  }

  get assertiveWriteCount() {
    return this.a11y.liveRegionWriteCount("assertive");
  }

  get atRoot() {
    return !this.a11y.liveRegionOutlet;
  }

  get politeClearDelay() {
    return this.a11y.liveRegionClearDelay("polite");
  }

  get politeEmptyCount() {
    return this.a11y.liveRegionEmptyCount("polite");
  }

  get politeWriteCount() {
    return this.a11y.liveRegionWriteCount("polite");
  }

  <template>
    <DConditionalInElement
      @append={{true}}
      @element={{this.a11y.liveRegionOutlet}}
      @inline={{this.atRoot}}
    >
      <LiveRegion
        @clearDelay={{this.politeClearDelay}}
        @emptyCount={{this.politeEmptyCount}}
        @guard={{this.guard}}
        @id="a11y-announcements-polite"
        @live="polite"
        @pending={{this.politePending}}
        @role="status"
        @text={{this.a11y.politeMessage}}
        @writeCount={{this.politeWriteCount}}
      />
      <LiveRegion
        @clearDelay={{this.assertiveClearDelay}}
        @emptyCount={{this.assertiveEmptyCount}}
        @guard={{this.guard}}
        @id="a11y-announcements-assertive"
        @live="assertive"
        @pending={{this.assertivePending}}
        @role="alert"
        @text={{this.a11y.assertiveMessage}}
        @writeCount={{this.assertiveWriteCount}}
      />
    </DConditionalInElement>
  </template>
}
