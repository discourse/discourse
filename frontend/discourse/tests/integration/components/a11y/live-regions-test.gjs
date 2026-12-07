import Component from "@glimmer/component";
import { getOwner } from "@ember/owner";
import { run } from "@ember/runloop";
import { service } from "@ember/service";
import { find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import A11yLiveRegions from "discourse/components/a11y/live-regions";
import { disableClearA11yAnnouncementsInTests } from "discourse/services/a11y";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const REGION = "#a11y-announcements";

// Chromium batches accessibility updates up to 150 ms apart; the service spaces changes
// past that.
const UPDATE_SPACING = 175;

module("Integration | Component | A11y | LiveRegions", function (hooks) {
  setupRenderingTest(hooks);

  let observers = [];

  hooks.afterEach(function () {
    observers.forEach((observer) => observer.disconnect());
    observers = [];
  });

  /**
   * Records every text the region holds, with the time it changed. A screen reader is
   * told only text that differs from the text before, so the sequence is what it hears.
   */
  function watchRegion() {
    const region = find(REGION);
    const changes = [];
    const observer = new MutationObserver(() => {
      const text = region.textContent.trim();
      if (changes.at(-1)?.text !== text) {
        changes.push({ text, at: Date.now() });
      }
    });

    observer.observe(region, {
      childList: true,
      characterData: true,
      subtree: true,
    });
    observers.push(observer);

    return changes;
  }

  test("renders one persistent live region with no role", async function (assert) {
    await render(<template><A11yLiveRegions /></template>);

    assert.dom("[aria-live]").exists({ count: 1 }, "there is one live region");
    assert
      .dom(REGION)
      .hasAttribute("aria-live", "polite")
      .hasAttribute("aria-atomic", "true")
      .doesNotHaveAttribute(
        "role",
        "no alert role, which is announced on load even while empty"
      )
      .hasNoText("it is empty at rest");
  });

  test("a polite message is written with a polite region", async function (assert) {
    disableClearA11yAnnouncementsInTests();
    await render(<template><A11yLiveRegions /></template>);

    getOwner(this).lookup("service:a11y").announce("1 result", "polite");
    await settled();

    assert.dom(REGION).hasAttribute("aria-live", "polite").hasText("1 result");
  });

  test("an assertive message switches the region to assertive", async function (assert) {
    disableClearA11yAnnouncementsInTests();
    await render(<template><A11yLiveRegions /></template>);

    const a11y = getOwner(this).lookup("service:a11y");
    a11y.announce("Saved", "polite");
    await settled();
    a11y.announce("Upload failed", "assertive");
    await settled();

    assert
      .dom(REGION)
      .hasAttribute("aria-live", "assertive")
      .hasText("Upload failed");
    assert.strictEqual(a11y.assertiveMessage, "Upload failed");
    assert.strictEqual(
      a11y.politeMessage,
      undefined,
      "the polite message is no longer in the region"
    );
  });

  test("announce called during render does not trigger a backtracking assertion", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    // A getter read during render calls `announce`. <A11yLiveRegions /> renders first and
    // reads the tracked region, so a synchronous write later in the same render would trip
    // Ember's backtracking-rerender assertion.
    class RenderTimeAnnouncer extends Component {
      @service a11y;

      get announced() {
        this.a11y.announce("Announced during render", "polite");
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
      .dom(REGION)
      .hasText(
        "Announced during render",
        "the render-time announcement is shown without a backtracking error"
      );
  });

  test("the same message again is cleared first, so it is read again", async function (assert) {
    disableClearA11yAnnouncementsInTests();
    await render(<template><A11yLiveRegions /></template>);

    const changes = watchRegion();
    const a11y = getOwner(this).lookup("service:a11y");

    a11y.announce("No results", "polite");
    await settled();
    a11y.announce("No results", "polite");
    await settled();

    assert.deepEqual(
      changes.map(({ text }) => text),
      ["No results", "", "No results"],
      "the region empties between the two, so the repeat is new text"
    );
  });

  test("every change is spaced past the browser's update batching", async function (assert) {
    disableClearA11yAnnouncementsInTests();
    await render(<template><A11yLiveRegions /></template>);

    const changes = watchRegion();
    const a11y = getOwner(this).lookup("service:a11y");

    a11y.announce("Saved", "polite");
    await settled();
    a11y.announce("Saved", "polite");
    a11y.announce("Deleted", "assertive");
    await settled();

    assert.true(changes.length > 1, "the region changed more than once");
    for (let i = 1; i < changes.length; i++) {
      assert.true(
        changes[i].at - changes[i - 1].at >= UPDATE_SPACING,
        `change ${i} comes at least ${UPDATE_SPACING} ms after the one before`
      );
    }
  });

  test("a burst is read as its first and last messages", async function (assert) {
    disableClearA11yAnnouncementsInTests();
    await render(<template><A11yLiveRegions /></template>);

    const changes = watchRegion();
    const a11y = getOwner(this).lookup("service:a11y");

    a11y.announce("1 result", "polite");
    await settled();
    a11y.announce("2 results", "polite");
    a11y.announce("3 results", "polite");
    a11y.announce("4 results", "polite");
    await settled();

    const texts = changes.map(({ text }) => text);
    assert.deepEqual(
      texts,
      ["1 result", "4 results"],
      "messages replaced while waiting are never written"
    );
    assert.dom(REGION).hasText("4 results", "the last message is always read");
  });

  test("a waiting assertive message is not replaced by a polite one", async function (assert) {
    disableClearA11yAnnouncementsInTests();
    await render(<template><A11yLiveRegions /></template>);

    const changes = watchRegion();
    const a11y = getOwner(this).lookup("service:a11y");

    a11y.announce("1 result", "polite");
    await settled();
    a11y.announce("Upload failed", "assertive");
    a11y.announce("2 results", "polite");
    await settled();

    assert.deepEqual(
      changes.map(({ text }) => text),
      ["1 result", "Upload failed", "2 results"],
      "the assertive message is written first, then the polite one"
    );
  });

  test("the region clears once a message has been sent", async function (assert) {
    await render(<template><A11yLiveRegions /></template>);

    const changes = watchRegion();
    getOwner(this).lookup("service:a11y").announce("Saved", "polite");
    await settled();

    assert.deepEqual(
      changes.map(({ text }) => text),
      ["Saved", ""],
      "the message is written, then cleared"
    );
    assert.dom(REGION).hasNoText("nothing is left in the page afterwards");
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
});
