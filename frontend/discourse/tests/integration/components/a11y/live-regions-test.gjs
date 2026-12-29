import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { next, run } from "@ember/runloop";
import { service } from "@ember/service";
import { find, render, rerender, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import A11yLiveRegions, {
  ASSERTIVE_GUARD,
  disableA11yLiveRegionDelaysInTests,
  enableA11yLiveRegionDelaysInTests,
  MIN_ELEMENT_AGE,
  POLITE_HOLD,
} from "discourse/components/a11y/live-regions";
import { withRealLaterDelaysInTests } from "discourse/lib/later";
import { disableClearA11yAnnouncementsInTests } from "discourse/services/a11y";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DModal from "discourse/ui-kit/d-modal";
import I18n from "discourse-i18n";

const REGIONS = [
  { type: "polite", selector: "#a11y-announcements-polite" },
  { type: "assertive", selector: "#a11y-announcements-assertive" },
];

module("Integration | Component | A11y | LiveRegions", function (hooks) {
  setupRenderingTest(hooks);

  let observers = [];

  hooks.afterEach(function () {
    observers.forEach((observer) => observer.disconnect());
    observers = [];
  });

  async function withFakeClock(callback) {
    enableA11yLiveRegionDelaysInTests();
    const clock = sinon.useFakeTimers({
      now: Date.now(),
      shouldAdvanceTime: false,
      toFake: ["setTimeout", "clearTimeout", "Date", "performance"],
    });
    const fakePerfNow = performance.now.bind(performance);
    let perfOffset = 0;
    Object.defineProperty(performance, "now", {
      value: () => fakePerfNow() + perfOffset,
      configurable: true,
      writable: true,
    });

    const controller = {
      tick: (ms) => clock.tickAsync(ms),
      settle: async () => {
        await clock.runAllAsync();
        await settled();
      },
      busy: (ms) => {
        clock.setSystemTime(Date.now() + ms);
        perfOffset += ms;
      },
      setSystemTime: (ms) => clock.setSystemTime(ms),
    };

    try {
      await callback(controller);
    } finally {
      clock.restore();
      disableA11yLiveRegionDelaysInTests();
    }
  }

  // A live region only speaks when its DOM text changes, so the mutation count is what a
  // screen reader reacts to. A text assertion alone cannot tell a delivered repeat from a
  // write that changed nothing, and the final text cannot tell whether something stale was
  // spoken on the way there.
  function watchTextMutations(selector) {
    const element = find(selector);
    const state = { count: 0, texts: [] };
    const observer = new MutationObserver(() => {
      state.count++;
      state.texts.push(element.textContent.trim());
    });

    observer.observe(element, {
      childList: true,
      characterData: true,
      subtree: true,
    });
    observers.push(observer);

    return state;
  }

  test("renders polite and assertive live regions", async function (assert) {
    await render(<template><A11yLiveRegions /></template>);

    assert
      .dom("#a11y-announcements-polite")
      .exists("polite announcements element exists");
    assert
      .dom("#a11y-announcements-assertive")
      .exists("assertive announcements element exists");

    for (const [selector, live, role] of [
      ["#a11y-announcements-polite", "polite", "status"],
      ["#a11y-announcements-assertive", "assertive", "alert"],
    ]) {
      assert
        .dom(selector)
        .doesNotHaveAttribute("aria-live", "the wrapper is not a live region");
      assert
        .dom(`${selector} > *`)
        .exists({ count: 1 })
        .hasAttribute("role", role)
        .hasAttribute("aria-live", live)
        .hasAttribute("aria-atomic", "true");
    }
  });

  test("displays assertive messages", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    const a11y = getOwner(this).lookup("service:a11y");
    a11y.announce("Test assertive message", "assertive", 500);

    await render(<template><A11yLiveRegions /></template>);

    assert
      .dom("#a11y-announcements-assertive")
      .hasText("Test assertive message", "displays assertive message");
  });

  test("displays polite messages", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    const a11y = getOwner(this).lookup("service:a11y");
    a11y.announce("Test polite message", "polite", 500);

    await render(<template><A11yLiveRegions /></template>);

    assert
      .dom("#a11y-announcements-polite")
      .hasText("Test polite message", "displays polite message");
  });

  test("composes same-type announcements made in one flush instead of clobbering", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    const a11y = getOwner(this).lookup("service:a11y");
    // Two polite announcements in the same synchronous flush — e.g. an "item added"
    // message immediately followed by a re-filtered result count. The one-message-per-type
    // live region can only show one, so without composition the second deterministically
    // clobbers the first and "Added Foo" is never announced.
    a11y.announce("Added Foo", "polite", 500);
    a11y.announce("12 results", "polite", 500);

    await render(<template><A11yLiveRegions /></template>);

    assert
      .dom("#a11y-announcements-polite")
      .hasText(
        "Added Foo. 12 results",
        "both same-flush messages are composed into one atomic announcement"
      );
  });

  test("dedupes identical same-type announcements made in one flush", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    const a11y = getOwner(this).lookup("service:a11y");
    // Two independent callers announcing the same phrase in one flush (e.g. two
    // subscribers both reporting the same result count). Repeating the identical
    // text in one atomic announcement is pure redundancy for a screen reader.
    a11y.announce("3 results", "polite", 500);
    a11y.announce("3 results", "polite", 500);

    await render(<template><A11yLiveRegions /></template>);

    assert
      .dom("#a11y-announcements-polite")
      .hasText(
        "3 results",
        "the repeated message is announced once, not composed with itself"
      );
  });

  test("keeps polite and assertive announcements separate when made in one flush", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    const a11y = getOwner(this).lookup("service:a11y");
    a11y.announce("Polite one", "polite", 500);
    a11y.announce("Assertive one", "assertive", 500);
    a11y.announce("Polite two", "polite", 500);

    await render(<template><A11yLiveRegions /></template>);

    assert
      .dom("#a11y-announcements-polite")
      .hasText(
        "Polite one. Polite two",
        "polite messages compose among themselves"
      );
    assert
      .dom("#a11y-announcements-assertive")
      .hasText(
        "Assertive one",
        "the assertive message is not folded in with the polite ones"
      );
  });

  test("joins composed announcements with the locale's sentence break", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    const translations = I18n.translations[I18n.locale].js;
    const original = translations.a11y_announcement_separator;
    // Chinese and Japanese end a sentence with a full-width stop and no following space.
    translations.a11y_announcement_separator = "。";

    try {
      const a11y = getOwner(this).lookup("service:a11y");
      a11y.announce("Added Foo", "polite", 500);
      a11y.announce("12 results", "polite", 500);

      await render(<template><A11yLiveRegions /></template>);

      assert
        .dom("#a11y-announcements-polite")
        .hasText("Added Foo。12 results", "the translated separator is used");
    } finally {
      translations.a11y_announcement_separator = original;
    }
  });

  // A caller re-asserting what the region already says would otherwise be read out ahead of
  // the news it arrived with. Alone, a repeat is still delivered (see the repeat tests below).
  test("drops a restated message when the same flush carries something new", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    const a11y = getOwner(this).lookup("service:a11y");
    await render(<template><A11yLiveRegions /></template>);

    a11y.announce("3 results", "polite", 500);
    await settled();

    a11y.announce("3 results", "polite", 500);
    a11y.announce("Added Foo", "polite", 500);
    await settled();

    assert
      .dom("#a11y-announcements-polite")
      .hasText("Added Foo", "only the new message is announced");
  });

  test("an empty announcement discards the messages queued before it in the flush", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    const a11y = getOwner(this).lookup("service:a11y");
    await render(<template><A11yLiveRegions /></template>);

    a11y.announce("Stale", "polite", 500);
    a11y.announce("", "polite", 500);
    a11y.announce("Fresh", "polite", 500);
    await settled();

    assert
      .dom("#a11y-announcements-polite")
      .hasText("Fresh", "what came after the clear is announced on its own");
  });

  // A region takes the clear delay together with each write, and keeps a message it shows late
  // for that long. The delay must reach a region that rendered before the first announcement.
  test("a reader rendered before any announcement sees each write's clear delay", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    class ClearDelayReader extends Component {
      @service a11y;

      get delay() {
        return String(this.a11y.liveRegionClearDelay("polite"));
      }

      <template>
        <span class="clear-delay">{{this.delay}}</span>
      </template>
    }

    await render(<template><ClearDelayReader /></template>);
    assert
      .dom(".clear-delay")
      .hasText("undefined", "there is no delay before the first write");

    getOwner(this).lookup("service:a11y").announce("1 result", "polite", 3000);
    await settled();

    assert
      .dom(".clear-delay")
      .hasText("3000", "the write's clear delay reaches the reader");
  });

  test("announce called during render does not trigger a backtracking assertion", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    // Mirrors DIconGridPickerContent: a getter read during render calls `announce`.
    // <A11yLiveRegions /> renders first and reads the tracked message map, so a
    // synchronous announce (write) later in the same render trips Ember's
    // backtracking-rerender assertion and breaks the render. The announcer is placed
    // AFTER the live regions to establish that read-before-write ordering.
    class RenderTimeAnnouncer extends Component {
      @service a11y;

      get announced() {
        this.a11y.announce("Announced during render", "polite", 500);
        return "";
      }

      <template>{{this.announced}}</template>
    }

    await render(
      <template>
        <A11yLiveRegions />
        <RenderTimeAnnouncer />
      </template>
    );

    assert
      .dom("#a11y-announcements-polite")
      .hasText(
        "Announced during render",
        "the render-time announcement is shown without a backtracking error"
      );
  });

  REGIONS.forEach(({ type, selector }) => {
    test(`re-announcing an identical ${type} message still reaches the live region`, async function (assert) {
      disableClearA11yAnnouncementsInTests();
      await render(<template><A11yLiveRegions /></template>);

      const mutations = watchTextMutations(selector);
      const a11y = getOwner(this).lookup("service:a11y");

      a11y.announce("1 result", type);
      await settled();
      const afterFirst = mutations.count;

      a11y.announce("1 result", type);
      await settled();

      assert.true(
        afterFirst > 0,
        "the first announcement reaches the region at all"
      );
      assert.true(
        mutations.count > afterFirst,
        "an identical repeat mutates the region again rather than being swallowed"
      );
      assert
        .dom(selector)
        .hasText("1 result", "and the region settles on the message");
    });
  });

  test("a repeat does not overwrite an announcement made while it was pending", async function (assert) {
    disableClearA11yAnnouncementsInTests();
    await render(<template><A11yLiveRegions /></template>);

    const a11y = getOwner(this).lookup("service:a11y");

    a11y.announce("1 result", "polite");
    await settled();

    // Delivering a repeat takes an extra tick, during which an unrelated caller can write
    // to the same region. The newest message has to be the one left standing.
    a11y.announce("1 result", "polite");
    a11y.announce("2 results", "polite");
    await settled();

    assert
      .dom("#a11y-announcements-polite")
      .hasText(
        "2 results",
        "the newest announcement survives the pending repeat"
      );
  });

  // VoiceOver remembers the last text each live element said and stays silent when the same text
  // comes back, even after the element was emptied in between. So every announcement goes into an
  // element that never held text. VoiceOver also ignores a new polite element that gets its text
  // too soon after it was added, so that element waits, empty, in the page first. An idle element
  // holds nothing at all: an idle character is read aloud ("space") whenever a message clears.
  //
  // "Nothing" is measured with the template's own newlines and indentation removed, but not a
  // non-breaking space, since that is the character a reader can hear.
  const spoken = (text) => text.replace(/[\t\n\r ]+/g, "");

  /**
   * Follows every live element of a region: when it was added, when it first held text, and each
   * text it held. Elements already in the region count as added at `renderStartedAt`, the moment
   * just before the region rendered.
   */
  function watchLiveElements(selector, renderStartedAt) {
    const region = find(selector);
    const elements = new Map();
    const track = (element, at) => {
      if (!elements.has(element)) {
        elements.set(element, {
          addedAt: at,
          filledAt: null,
          texts: [],
          last: "",
        });
      }
    };
    [...region.children].forEach((element) => track(element, renderStartedAt));

    const observer = new MutationObserver((records) => {
      const now = performance.now();
      for (const record of records) {
        for (const node of record.addedNodes) {
          if (
            node.nodeType === Node.ELEMENT_NODE &&
            node.parentElement === region
          ) {
            track(node, now);
          }
        }
      }
      for (const [element, entry] of elements) {
        const text = spoken(element.textContent);
        if (text !== entry.last) {
          entry.last = text;
          if (text) {
            entry.texts.push(text);
            entry.filledAt ??= now;
          }
        }
      }
    });
    observer.observe(region, {
      childList: true,
      characterData: true,
      subtree: true,
    });
    observers.push(observer);

    return elements;
  }

  // Both times are taken when the observer sees the change, and the observer can see an element
  // added a few milliseconds later than the component stamps it, so the age is checked with that
  // much slack.
  const AGE_SLACK = 20;

  REGIONS.forEach(({ type, selector }) => {
    test(`an idle ${type} region holds nothing a reader could hear`, async function (assert) {
      disableClearA11yAnnouncementsInTests();
      await render(<template><A11yLiveRegions /></template>);

      assert.strictEqual(spoken(find(selector).textContent), "", "at rest");

      const a11y = getOwner(this).lookup("service:a11y");
      a11y.announce("no results", type);
      await settled();
      a11y.announce("", type);
      await settled();

      assert.strictEqual(
        spoken(find(selector).textContent),
        "",
        "and once a message clears"
      );
    });

    test(`every ${type} announcement lands in an element that waited, empty, in the page`, async function (assert) {
      await withFakeClock(async (clock) => {
        disableClearA11yAnnouncementsInTests();
        const renderStartedAt = performance.now();
        await render(<template><A11yLiveRegions /></template>);

        const elements = watchLiveElements(selector, renderStartedAt);
        const a11y = getOwner(this).lookup("service:a11y");
        const steps = [
          ["no results", "a first message"],
          ["no results", "an identical repeat"],
          ["no results", "a second identical repeat"],
          ["1 result", "a different message"],
          ["", null],
          ["1 result", "a repeat after the region cleared"],
        ];
        let previous = null;

        for (const [message, label] of steps) {
          a11y.announce(message, type);
          await clock.settle();

          const children = [...find(selector).children];
          const empty = children.filter(
            (child) => spoken(child.textContent) === ""
          );
          assert.strictEqual(
            empty.length,
            1,
            `${label ?? "a clear"}: one empty element waits for the next message`
          );

          if (!label) {
            continue;
          }

          const holder = children.find(
            (child) => spoken(child.textContent) === spoken(message)
          );
          const entry = elements.get(holder);
          assert.notStrictEqual(
            holder,
            previous,
            `${label}: goes into another element than the last message`
          );
          assert.deepEqual(
            entry?.texts,
            [spoken(message)],
            `${label}: into an element that never held anything else`
          );
          assert.true(
            entry?.filledAt - entry?.addedAt >= MIN_ELEMENT_AGE - AGE_SLACK,
            `${label}: which was in the page, empty, for at least ${MIN_ELEMENT_AGE} ms first`
          );
          assert.true(
            children.length <= 2,
            `${label}: the region keeps only the message and the empty element`
          );
          previous = holder;
        }
      });
    });
  });

  test("a newer message replaces one still waiting for its element to age", async function (assert) {
    await withFakeClock(async (clock) => {
      disableClearA11yAnnouncementsInTests();
      const renderStartedAt = performance.now();
      await render(<template><A11yLiveRegions /></template>);

      const elements = watchLiveElements(
        "#a11y-announcements-polite",
        renderStartedAt
      );
      const a11y = getOwner(this).lookup("service:a11y");

      // Two separate flushes, well inside the waiting time of the element rendered just now, like
      // results announced on two quick keystrokes.
      a11y.announce("1 result", "polite");
      await clock.tick(50);
      a11y.announce("2 results", "polite");
      await clock.settle();

      assert.deepEqual(
        [...elements.values()].flatMap((entry) => entry.texts),
        [spoken("2 results")],
        "only the newest message reaches the region"
      );
    });
  });

  // VoiceOver lets a polite message that is read right after an assertive one cut the assertive
  // one off. Fill times are taken when the observer sees the text, a few milliseconds after the
  // component's own clock, so the gap is checked with that much slack.
  const GUARD_SLACK = 50;

  function filledAt(elements, text) {
    return [...elements.values()].find((entry) =>
      entry.texts.includes(spoken(text))
    )?.filledAt;
  }

  test("a polite message made with an assertive one is filled after it, once the guard has passed", async function (assert) {
    await withFakeClock(async (clock) => {
      disableClearA11yAnnouncementsInTests();
      const renderStartedAt = performance.now();
      await render(<template><A11yLiveRegions /></template>);

      const polite = watchLiveElements(
        "#a11y-announcements-polite",
        renderStartedAt
      );
      const assertive = watchLiveElements(
        "#a11y-announcements-assertive",
        renderStartedAt
      );
      const a11y = getOwner(this).lookup("service:a11y");

      a11y.announce("1 result", "polite");
      a11y.announce("Upload failed", "assertive");
      await clock.settle();

      const politeAt = filledAt(polite, "1 result");
      const assertiveAt = filledAt(assertive, "Upload failed");
      assert.true(
        assertiveAt < politeAt,
        "the assertive message is filled first"
      );
      assert.true(
        politeAt - assertiveAt >= ASSERTIVE_GUARD - GUARD_SLACK,
        `the polite one follows ${ASSERTIVE_GUARD} ms later`
      );
    });
  });

  test("polite messages made soon after an assertive one wait for the guard, and the newest wins", async function (assert) {
    await withFakeClock(async (clock) => {
      disableClearA11yAnnouncementsInTests();
      const renderStartedAt = performance.now();
      await render(<template><A11yLiveRegions /></template>);

      const polite = watchLiveElements(
        "#a11y-announcements-polite",
        renderStartedAt
      );
      const assertive = watchLiveElements(
        "#a11y-announcements-assertive",
        renderStartedAt
      );
      const a11y = getOwner(this).lookup("service:a11y");

      a11y.announce("Upload failed", "assertive");
      await clock.tick(MIN_ELEMENT_AGE + 100);
      a11y.announce("1 result", "polite");
      await clock.tick(50);
      a11y.announce("2 results", "polite");
      await clock.settle();

      assert.deepEqual(
        [...polite.values()].flatMap((entry) => entry.texts),
        [spoken("2 results")],
        "only the newest polite message is written"
      );
      assert.true(
        filledAt(polite, "2 results") - filledAt(assertive, "Upload failed") >=
          ASSERTIVE_GUARD - GUARD_SLACK,
        `and only ${ASSERTIVE_GUARD} ms after the assertive one`
      );
    });
  });

  // VoiceOver speaks only the first of two announcements that arrive close together, so a polite
  // message waits a moment after it is written: an assertive message that follows at once is
  // shown first, and the guard then holds the polite one. The regions render first and age, so
  // only the hold can delay these messages.
  test("a polite message waits a moment after it is written", async function (assert) {
    await withFakeClock(async (clock) => {
      disableClearA11yAnnouncementsInTests();
      const renderStartedAt = performance.now();
      await render(<template><A11yLiveRegions /></template>);
      await clock.tick(MIN_ELEMENT_AGE + 100);

      const polite = watchLiveElements(
        "#a11y-announcements-polite",
        renderStartedAt
      );
      const a11y = getOwner(this).lookup("service:a11y");

      const writtenAt = performance.now();
      a11y.announce("1 result", "polite");
      await clock.settle();

      assert.true(
        filledAt(polite, "1 result") - writtenAt >= POLITE_HOLD,
        `it is shown ${POLITE_HOLD} ms after it was written`
      );
    });
  });

  test("an assertive message made just after a polite one is shown first", async function (assert) {
    await withFakeClock(async (clock) => {
      disableClearA11yAnnouncementsInTests();
      const renderStartedAt = performance.now();
      await render(<template><A11yLiveRegions /></template>);
      await clock.tick(MIN_ELEMENT_AGE + 100);

      const polite = watchLiveElements(
        "#a11y-announcements-polite",
        renderStartedAt
      );
      const assertive = watchLiveElements(
        "#a11y-announcements-assertive",
        renderStartedAt
      );
      const a11y = getOwner(this).lookup("service:a11y");

      a11y.announce("1 result", "polite");
      await clock.tick(50);
      a11y.announce("Upload failed", "assertive");
      await clock.settle();

      const politeAt = filledAt(polite, "1 result");
      const assertiveAt = filledAt(assertive, "Upload failed");
      assert.true(
        assertiveAt < politeAt,
        "the assertive message is shown first"
      );
      assert.true(
        politeAt - assertiveAt >= ASSERTIVE_GUARD - GUARD_SLACK,
        `and the polite one ${ASSERTIVE_GUARD} ms later`
      );
    });
  });

  // Backburner runs every timer that is due in one go when the page is busy. An assertive write
  // due in the same flush as a waiting polite message's fill then reaches the service before its
  // region has seen it.
  test("an assertive write in the same flush as a polite fill is still shown first", async function (assert) {
    await withFakeClock(async (clock) => {
      disableClearA11yAnnouncementsInTests();
      const renderStartedAt = performance.now();
      await render(<template><A11yLiveRegions /></template>);
      await clock.tick(MIN_ELEMENT_AGE + 100);

      const polite = watchLiveElements(
        "#a11y-announcements-polite",
        renderStartedAt
      );
      const assertive = watchLiveElements(
        "#a11y-announcements-assertive",
        renderStartedAt
      );
      const a11y = getOwner(this).lookup("service:a11y");

      a11y.announce("1 result", "polite");
      await clock.tick(POLITE_HOLD / 2);

      a11y.announce("Upload failed", "assertive");
      clock.busy(POLITE_HOLD + 100);
      await clock.settle();

      const politeAt = filledAt(polite, "1 result");
      const assertiveAt = filledAt(assertive, "Upload failed");
      assert.true(
        assertiveAt < politeAt,
        "the assertive message is shown first"
      );
      assert.true(
        politeAt - assertiveAt >= ASSERTIVE_GUARD - GUARD_SLACK,
        `and the polite one ${ASSERTIVE_GUARD} ms later`
      );
    });
  });

  // As above, but with a newer polite write due in the same flush as the fill of the message it
  // replaces. The newest message wins, so the replaced one is never shown.
  test("a newer write in the same flush as a polite fill replaces the waiting message", async function (assert) {
    await withFakeClock(async (clock) => {
      disableClearA11yAnnouncementsInTests();
      const renderStartedAt = performance.now();
      await render(<template><A11yLiveRegions /></template>);
      await clock.tick(MIN_ELEMENT_AGE + 100);

      const polite = watchLiveElements(
        "#a11y-announcements-polite",
        renderStartedAt
      );
      const a11y = getOwner(this).lookup("service:a11y");

      a11y.announce("1 result", "polite");
      await clock.tick(POLITE_HOLD / 2);

      a11y.announce("2 results", "polite");
      clock.busy(POLITE_HOLD + 100);
      await clock.settle();

      assert.deepEqual(
        [...polite.values()].flatMap((entry) => entry.texts),
        [spoken("2 results")],
        "only the newer message is shown"
      );
    });
  });

  test("an empty announcement in the same flush as a polite fill drops the waiting message", async function (assert) {
    await withFakeClock(async (clock) => {
      disableClearA11yAnnouncementsInTests();
      const renderStartedAt = performance.now();
      await render(<template><A11yLiveRegions /></template>);
      await clock.tick(MIN_ELEMENT_AGE + 100);

      const polite = watchLiveElements(
        "#a11y-announcements-polite",
        renderStartedAt
      );
      const a11y = getOwner(this).lookup("service:a11y");

      a11y.announce("1 result", "polite");
      await clock.tick(POLITE_HOLD / 2);

      a11y.announce("", "polite");
      clock.busy(POLITE_HOLD + 100);
      await clock.settle();

      assert.deepEqual(
        [...polite.values()].flatMap((entry) => entry.texts),
        [],
        "the cleared message is never shown"
      );
    });
  });

  // The service clears a message `clearDelay` after it was announced. A message held back by its
  // element's age or by the assertive guard can still be waiting then; that timed clear must not
  // drop it. Clears are left on here, and fall due within the test's collapsed timers.
  test("a polite message whose timed clear falls due while it waits is still written", async function (assert) {
    await withFakeClock(async (clock) => {
      const renderStartedAt = performance.now();
      await render(<template><A11yLiveRegions /></template>);

      const polite = watchLiveElements(
        "#a11y-announcements-polite",
        renderStartedAt
      );
      const assertive = watchLiveElements(
        "#a11y-announcements-assertive",
        renderStartedAt
      );
      const a11y = getOwner(this).lookup("service:a11y");

      a11y.announce("1 result", "polite");
      a11y.announce("Upload failed", "assertive");
      await clock.settle();

      assert.true(
        filledAt(polite, "1 result") - filledAt(assertive, "Upload failed") >=
          ASSERTIVE_GUARD - GUARD_SLACK,
        "the polite message is written once the guard has passed"
      );
      assert.strictEqual(
        spoken(find("#a11y-announcements-polite").textContent),
        "",
        "and removed after its own clear"
      );
    });
  });

  test("an empty announcement still drops a polite message that is waiting", async function (assert) {
    await withFakeClock(async (clock) => {
      const renderStartedAt = performance.now();
      await render(<template><A11yLiveRegions /></template>);

      const polite = watchLiveElements(
        "#a11y-announcements-polite",
        renderStartedAt
      );
      const a11y = getOwner(this).lookup("service:a11y");

      a11y.announce("Upload failed", "assertive");
      a11y.announce("1 result", "polite");
      await clock.tick(50);
      a11y.announce("", "polite");
      await clock.settle();

      assert.deepEqual(
        [...polite.values()].flatMap((entry) => entry.texts),
        [],
        "the waiting polite message is never written"
      );
    });
  });

  // A run-loop timer fires late whenever the page is busy, and Backburner then runs every timer
  // that is due in one go, in deadline order. A message written a moment before the previous
  // message's clear falls due is followed straight away by that clear. The clock is moved instead
  // of waited on, which Backburner reads through `Date.now`.
  test("a clear that falls due together with a newer write leaves that write alone", async function (assert) {
    await render(<template><A11yLiveRegions /></template>);
    const a11y = getOwner(this).lookup("service:a11y");
    const clock = sinon.useFakeTimers({
      now: Date.now(),
      shouldAdvanceTime: false,
      toFake: ["setTimeout", "clearTimeout", "Date"],
    });

    try {
      a11y.announce("1 result", "polite", 2000);
      withRealLaterDelaysInTests(() => clock.tick(1));
      assert.strictEqual(
        a11y.liveRegionWriteCount("polite"),
        1,
        "the first write landed and armed its clear"
      );

      a11y.announce("2 results", "polite", 2000);
      clock.setSystemTime(Date.now() + 2500);
      withRealLaterDelaysInTests(() => clock.tick(1));

      assert.strictEqual(
        a11y.liveRegionWriteCount("polite"),
        2,
        "the second write landed in the flush"
      );
      assert.strictEqual(
        a11y.politeMessage,
        "2 results",
        "the earlier message's clear does not erase the newer one"
      );
      await clock.runAllAsync();
    } finally {
      clock.restore();
    }
    await settled();
  });

  // As above, but for a shown message's removal and the next message's fill. When the fill's
  // deadline is earlier, it runs first, and cancelling the removal there is too late. The clock is
  // moved forward while the first message's removal is armed, back for the next write, and forward
  // again so that both fall due in one flush.
  test("a removal that falls due together with the next fill leaves the new message alone", async function (assert) {
    await withFakeClock(async (clock) => {
      const renderStartedAt = performance.now();
      await render(<template><A11yLiveRegions /></template>);
      await clock.tick(MIN_ELEMENT_AGE + 100);

      const polite = watchLiveElements(
        "#a11y-announcements-polite",
        renderStartedAt
      );
      const a11y = getOwner(this).lookup("service:a11y");

      a11y.announce("1 result", "polite");
      await clock.tick(1);
      assert.strictEqual(
        a11y.liveRegionWriteCount("polite"),
        1,
        "the first write landed before the fill"
      );

      const baseNow = Date.now() + POLITE_HOLD;
      let filled = false;
      const region = find("#a11y-announcements-polite");
      const observer = new MutationObserver(() => {
        if (region.textContent.includes("1 result")) {
          filled = true;
          clock.setSystemTime(baseNow);
          observer.disconnect();
        }
      });
      observer.observe(region, { childList: true });
      observers.push(observer);

      clock.setSystemTime(baseNow + 60_000);
      await clock.tick(POLITE_HOLD);
      assert.true(filled, "the first message filled and armed its removal");

      disableClearA11yAnnouncementsInTests();
      await clock.tick(MIN_ELEMENT_AGE + 100);

      a11y.announce("2 results", "polite");
      await clock.tick(1);
      assert.strictEqual(
        a11y.liveRegionWriteCount("polite"),
        2,
        "the second write landed and armed its fill"
      );
      clock.busy(120_000);
      await clock.tick(POLITE_HOLD);
      await clock.settle();

      assert.deepEqual(
        [...polite.values()].flatMap((entry) => entry.texts),
        [spoken("1 result"), spoken("2 results")],
        "the new message is shown"
      );
    });
  });

  test("an announcement still pending at teardown is dropped", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    const a11y = getOwner(this).lookup("service:a11y");
    a11y.announce("1 result", "polite");
    run(() => a11y.destroy());
    await settled();

    assert.strictEqual(
      a11y.politeMessage,
      undefined,
      "teardown keeps the pending write from landing"
    );
  });

  // The record of what reached each live region, read by tooling that has to pair a delivery with
  // the calls it contains. Text alone cannot do that once same-tick calls are combined.
  module("announcementHistory", function () {
    function snapshot(record) {
      const { type, text, delivered, dropped } = record;
      return { type, text, delivered, dropped };
    }

    test("assertive still precedes a simultaneous polite announcement with test delays disabled", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      await render(<template><A11yLiveRegions /></template>);

      const order = [];
      for (const { type, selector } of REGIONS) {
        const element = find(selector);
        const observer = new MutationObserver(() => {
          if (element.textContent.trim() && !order.includes(type)) {
            order.push(type);
          }
        });
        observer.observe(element, {
          childList: true,
          characterData: true,
          subtree: true,
        });
        observers.push(observer);
      }

      const a11y = getOwner(this).lookup("service:a11y");
      a11y.announce("Polite update", "polite");
      a11y.announce("Urgent error", "assertive");
      await settled();

      assert.deepEqual(
        order,
        ["assertive", "polite"],
        "assertive is delivered before polite even when numeric delays are collapsed"
      );
    });

    test("announce returns increasing call ids, and a call that throws gets none", async function (assert) {
      const a11y = getOwner(this).lookup("service:a11y");

      const first = a11y.announce("One", "polite");
      assert.throws(() => a11y.announce("Two", "nonsense"));
      const second = a11y.announce("Three", "polite");
      await settled();

      assert.strictEqual(typeof first, "number", "a call id is returned");
      assert.strictEqual(second, first + 1, "the call that threw used no id");
    });

    test("a lone message is recorded with its call", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      await render(<template><A11yLiveRegions /></template>);
      const a11y = getOwner(this).lookup("service:a11y");

      const id = a11y.announce("Saved", "polite");
      await settled();

      const [record] = a11y.announcementHistory;
      assert.strictEqual(typeof record.id, "number", "the record has an id");
      assert.deepEqual(snapshot(record), {
        type: "polite",
        text: "Saved",
        delivered: [id],
        dropped: [],
      });
    });

    test("same-tick messages are one record holding every call", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      await render(<template><A11yLiveRegions /></template>);
      const a11y = getOwner(this).lookup("service:a11y");

      const added = a11y.announce("Added Foo", "polite");
      const count = a11y.announce("12 results", "polite");
      await settled();

      assert.deepEqual(a11y.announcementHistory.map(snapshot), [
        {
          type: "polite",
          text: "Added Foo. 12 results",
          delivered: [added, count],
          dropped: [],
        },
      ]);
    });

    test("identical same-tick messages each count as delivered", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      await render(<template><A11yLiveRegions /></template>);
      const a11y = getOwner(this).lookup("service:a11y");

      const first = a11y.announce("3 results", "polite");
      const second = a11y.announce("3 results", "polite");
      await settled();

      assert.deepEqual(
        a11y.announcementHistory.map((record) => record.delivered),
        [[first, second]],
        "both calls are delivered by the one merged message"
      );
    });

    test("a restated message is recorded as dropped", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      await render(<template><A11yLiveRegions /></template>);
      const a11y = getOwner(this).lookup("service:a11y");

      a11y.announce("3 results", "polite");
      await settled();

      const restated = a11y.announce("3 results", "polite");
      const added = a11y.announce("Added Foo", "polite");
      await settled();

      assert.deepEqual(snapshot(a11y.announcementHistory.at(-1)), {
        type: "polite",
        text: "Added Foo",
        delivered: [added],
        dropped: [{ call: restated, reason: "restated" }],
      });
    });

    test("an empty announcement records the calls it discarded", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      await render(<template><A11yLiveRegions /></template>);
      const a11y = getOwner(this).lookup("service:a11y");

      const stale = a11y.announce("Stale", "polite");
      const clear = a11y.announce("", "polite");
      await settled();

      assert.deepEqual(a11y.announcementHistory.map(snapshot), [
        {
          type: "polite",
          text: "",
          delivered: [clear],
          dropped: [{ call: stale, reason: "cleared" }],
        },
      ]);
    });

    test("the history keeps only the newest 50 records", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      await render(<template><A11yLiveRegions /></template>);
      const a11y = getOwner(this).lookup("service:a11y");

      for (let index = 1; index <= 51; index++) {
        a11y.announce(`Message ${index}`, "polite");
        await settled();
      }

      const texts = a11y.announcementHistory.map((record) => record.text);
      assert.strictEqual(texts.length, 50, "capped at 50");
      assert.strictEqual(texts[0], "Message 2", "the oldest record is dropped");
      assert.strictEqual(texts.at(-1), "Message 51", "the newest is kept");
    });

    test("the records it returns cannot change the service", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      await render(<template><A11yLiveRegions /></template>);
      const a11y = getOwner(this).lookup("service:a11y");

      const id = a11y.announce("Saved", "polite");
      await settled();

      const [record] = a11y.announcementHistory;
      assert.true(Object.isFrozen(record), "the record is frozen");
      assert.true(Object.isFrozen(record.delivered), "its call list is frozen");
      assert.throws(() => record.delivered.push(99), "it cannot be changed");
      assert.deepEqual(
        a11y.announcementHistory[0].delivered,
        [id],
        "the service's own record is untouched"
      );
    });
  });

  module("inside a modal dialog", function () {
    // Browsers leave everything outside an open aria-modal dialog out of the accessibility
    // tree, so regions left at the root are never read while a modal is open.
    test("render inside the open modal and return when it closes", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      const open = tracked(true);

      await render(
        <template>
          <A11yLiveRegions />
          {{#if open.value}}
            <DModal class="outer" @inline={{true}} @title="Outer">Body</DModal>
          {{/if}}
        </template>
      );

      assert
        .dom(".outer[aria-modal='true'] #a11y-announcements-polite")
        .exists("the polite region is inside the modal");
      assert
        .dom(".outer[aria-modal='true'] #a11y-announcements-assertive")
        .exists("the assertive region is inside the modal");

      getOwner(this).lookup("service:a11y").announce("Removed Staff");
      await settled();
      assert
        .dom(".outer #a11y-announcements-polite")
        .hasText("Removed Staff", "announcements reach the modal's region");

      open.value = false;
      await settled();

      assert
        .dom("#a11y-announcements-polite")
        .exists({ count: 1 }, "there is still exactly one polite region");
      assert.strictEqual(
        find("#a11y-announcements-polite").closest("[aria-modal]"),
        null,
        "the regions return to the page once the modal closes"
      );
    });

    test("move to a modal opened above another and back", async function (assert) {
      const outer = tracked(true);
      const inner = tracked(false);

      await render(
        <template>
          <A11yLiveRegions />
          {{#if outer.value}}
            <DModal class="outer" @inline={{true}} @title="Outer">Body</DModal>
          {{/if}}
          {{#if inner.value}}
            <DModal class="inner" @inline={{true}} @title="Inner">Body</DModal>
          {{/if}}
        </template>
      );

      inner.value = true;
      await settled();
      assert
        .dom(".inner #a11y-announcements-polite")
        .exists("the topmost modal holds the regions");

      inner.value = false;
      await settled();
      assert
        .dom(".outer #a11y-announcements-polite")
        .exists("closing it hands the regions back to the modal below");

      inner.value = true;
      await settled();
      outer.value = false;
      await settled();
      assert
        .dom(".inner #a11y-announcements-polite")
        .exists("closing a lower modal leaves them in the topmost one");
    });

    // An open modal takes the live regions and gives them back when it closes, so they are
    // rendered anew. A message still waiting to be shown at that moment may already be cleared
    // in the service, which then no longer holds it. Clears are left on here, and fall due within
    // the test's collapsed timers.
    test("a message still waiting when the modal closes is shown in the page", async function (assert) {
      await withFakeClock(async (clock) => {
        const open = tracked(true);

        await render(
          <template>
            <A11yLiveRegions />
            {{#if open.value}}
              <DModal
                class="outer"
                @inline={{true}}
                @title="Outer"
              >Body</DModal>
            {{/if}}
          </template>
        );
        await clock.tick(MIN_ELEMENT_AGE + 100);

        const texts = [];
        const observer = new MutationObserver(() => {
          const region = find("#a11y-announcements-polite");
          const text = region ? spoken(region.textContent) : "";
          if (text && texts.at(-1) !== text) {
            texts.push(text);
          }
        });
        observer.observe(this.element, {
          childList: true,
          characterData: true,
          subtree: true,
        });
        observers.push(observer);

        const a11y = getOwner(this).lookup("service:a11y");
        a11y.announce("1 result", "polite");
        await clock.tick(POLITE_HOLD / 2);
        assert.strictEqual(
          a11y.politeMessage,
          undefined,
          "the service has cleared the message"
        );
        assert.deepEqual(texts, [], "and it is still waiting to be shown");

        open.value = false;
        await rerender();
        await clock.settle();

        assert.deepEqual(
          texts,
          [spoken("1 result")],
          "the region in the page shows it once the modal has closed"
        );
        assert.strictEqual(
          find("#a11y-announcements-polite").closest("[aria-modal]"),
          null,
          "in the page, not in a modal"
        );
      });
    });

    // The service keeps a message until its clear delay has passed, so a modal can take the
    // regions while it still holds one that was already shown. The new regions must not show
    // it again.
    REGIONS.forEach(({ type, selector }) => {
      test(`a ${type} message already shown is not shown again when a modal opens or closes`, async function (assert) {
        await withFakeClock(async (clock) => {
          disableClearA11yAnnouncementsInTests();
          const open = tracked(false);

          await render(
            <template>
              <A11yLiveRegions />
              {{#if open.value}}
                <DModal
                  class="outer"
                  @inline={{true}}
                  @title="Outer"
                >Body</DModal>
              {{/if}}
            </template>
          );
          await clock.tick(MIN_ELEMENT_AGE + 100);

          // Each live element that ever held the text counts as one showing.
          const seen = new WeakSet();
          const shown = [];
          const observer = new MutationObserver(() => {
            for (const element of document.querySelectorAll(
              `${selector} > *`
            )) {
              const text = spoken(element.textContent);
              if (text && !seen.has(element)) {
                seen.add(element);
                shown.push(
                  `${text} in the ${element.closest("[aria-modal]") ? "modal" : "page"}`
                );
              }
            }
          });
          observer.observe(this.element, {
            childList: true,
            characterData: true,
            subtree: true,
          });
          observers.push(observer);

          getOwner(this).lookup("service:a11y").announce("Saved", type);
          await clock.settle();
          assert.deepEqual(
            shown,
            ["Saved in the page"],
            "the message is shown"
          );

          open.value = true;
          await rerender();
          await clock.tick(MIN_ELEMENT_AGE + POLITE_HOLD + 200);
          await clock.settle();
          assert
            .dom(`.outer ${selector}`)
            .exists("the region is inside the modal");
          assert.deepEqual(
            shown,
            ["Saved in the page"],
            "opening the modal does not show it again"
          );

          open.value = false;
          await rerender();
          await clock.tick(MIN_ELEMENT_AGE + POLITE_HOLD + 200);
          await clock.settle();
          assert.deepEqual(
            shown,
            ["Saved in the page"],
            "closing the modal does not show it again"
          );
        });
      });
    });

    // An empty announcement and the modal closing in the same flush: the regions in the modal
    // never see the clear, and the new ones in the page must still honour it.
    test("an empty announcement made as the modal closes still drops the waiting message", async function (assert) {
      await withFakeClock(async (clock) => {
        disableClearA11yAnnouncementsInTests();
        const open = tracked(true);

        await render(
          <template>
            <A11yLiveRegions />
            {{#if open.value}}
              <DModal
                class="outer"
                @inline={{true}}
                @title="Outer"
              >Body</DModal>
            {{/if}}
          </template>
        );
        await clock.tick(MIN_ELEMENT_AGE + 100);

        const texts = [];
        const observer = new MutationObserver(() => {
          const region = find("#a11y-announcements-polite");
          const text = region ? spoken(region.textContent) : "";
          if (text && texts.at(-1) !== text) {
            texts.push(text);
          }
        });
        observer.observe(this.element, {
          childList: true,
          characterData: true,
          subtree: true,
        });
        observers.push(observer);

        const a11y = getOwner(this).lookup("service:a11y");
        a11y.announce("1 result", "polite");
        await clock.tick(POLITE_HOLD / 4);

        a11y.announce("", "polite");
        next(() => (open.value = false));
        clock.busy(20);
        await clock.settle();

        assert.strictEqual(
          find("#a11y-announcements-polite").closest("[aria-modal]"),
          null,
          "the regions are back in the page"
        );
        assert.deepEqual(texts, [], "the cleared message is never shown");
      });
    });
  });
});
