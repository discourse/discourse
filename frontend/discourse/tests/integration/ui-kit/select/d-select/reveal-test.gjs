import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { trackedObject } from "@ember/reactive/collections";
import { later, run as emberRun } from "@ember/runloop";
import {
  click,
  fillIn,
  find,
  findAll,
  render,
  rerender,
  settled,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { withRealDebounceDelaysInTests } from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  EngineProbe,
  probedEngine,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const OPTION_SELECTOR = "ul[role='listbox'] > [role='option']";

function buildItems(count) {
  return Array.from({ length: count }, (_, index) => ({
    id: index + 1,
    name: `Item ${index + 1}`,
  }));
}

async function openSelect() {
  await click("[role='combobox']");
}

/** Fifty rows of `items` from `offset`, with the whole list's length as the total. */
function pageOf(items, offset) {
  return { options: items.slice(offset, offset + 50), total: items.length };
}

const ALL_ITEMS = buildItems(500);

/** Pages through `ALL_ITEMS` fifty rows at a time. */
const pagedLoad = (_filter, { offset = 0 }) => pageOf(ALL_ITEMS, offset);

/**
 * A source over `ALL_ITEMS` whose first page answers at once and whose next page waits for
 * `release()`. `requested()` says whether that page has been asked for.
 */
function heldRevealLoad({ asyncFirstPage = false } = {}) {
  let release;
  let requested = false;
  const held = new Promise((resolve) => (release = resolve));
  const load = (_filter, { offset = 0 }) => {
    if (offset === 0) {
      const first = pageOf(ALL_ITEMS, 0);
      return asyncFirstPage ? Promise.resolve(first) : first;
    }
    requested = true;
    return held;
  };
  return {
    load,
    release: () => release(pageOf(ALL_ITEMS, 50)),
    requested: () => requested,
  };
}

/** A source that answers `first` once and holds every later request until `release(page)`. */
function heldQueryLoad(first) {
  let release;
  let calls = 0;
  const load = () => {
    calls++;
    if (calls === 1) {
      return first;
    }
    return new Promise((resolve) => (release = resolve));
  };
  return {
    load,
    release: (page) => release(page),
    asked: () => Boolean(release),
  };
}

/** Renders an `EngineProbe` over `load` without a debounce, opens it and returns its engine. */
async function openProbe(load) {
  await render(
    <template><EngineProbe @debounce={{false}} @load={{load}} /></template>
  );
  await openSelect();
  return probedEngine();
}

module(
  "Integration | ui-kit | select | DSelect | reveal and set metadata",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a client list renders every row with its true set metadata", async function (assert) {
      // 210 rows: a client list has no cap.
      for (const size of [210, 3]) {
        const name = `${size} rows`;
        const items = buildItems(size);

        await render(<template><DSelect @options={{items}} /></template>);
        await openSelect();

        const options = findAll(OPTION_SELECTOR);
        assert.strictEqual(
          options.length,
          size,
          `${name}: every client row renders`
        );
        assert
          .dom(".d-select__narrow")
          .doesNotExist(
            `${name}: a fully rendered client list never pins a cap`
          );
        assert
          .dom(options[0])
          .hasAttribute(
            "aria-posinset",
            "1",
            `${name}: the first row occupies position 1`
          )
          .hasAttribute(
            "aria-setsize",
            String(size),
            `${name}: the first row exposes the true client total`
          );
        assert
          .dom(options[size - 1])
          .hasAttribute(
            "aria-posinset",
            String(size),
            `${name}: the last row occupies the final position`
          )
          .hasAttribute(
            "aria-setsize",
            String(size),
            `${name}: the set size is the whole list`
          );
      }
    });

    test("raising @maxLoaded while open shows the rows it hid without asking again", async function (assert) {
      const limits = trackedObject({ maxLoaded: 3 });
      const load = sinon.spy(() => Promise.resolve(buildItems(5)));

      await render(
        <template>
          <DSelect @load={{load}} @maxLoaded={{limits.maxLoaded}} />
        </template>
      );
      await openSelect();
      assert.dom(OPTION_SELECTOR).exists({ count: 3 }, "the cap cuts the page");

      limits.maxLoaded = 10;
      await settled();

      assert
        .dom(OPTION_SELECTOR)
        .exists({ count: 5 }, "the raised cap shows the whole page");
      assert.true(load.calledOnce, "the loader isn't asked again");
    });

    test("changing @maxLoaded leaves a request in flight alone", async function (assert) {
      const limits = trackedObject({ maxLoaded: 10 });
      const signals = [];
      let release;
      const held = new Promise((resolve) => (release = resolve));
      const load = (_filter, { signal }) => {
        signals.push(signal);
        return held.then(() => buildItems(15));
      };

      await render(
        <template>
          <DSelect @load={{load}} @maxLoaded={{limits.maxLoaded}} />
        </template>
      );
      find("[role='combobox']").dispatchEvent(
        new MouseEvent("click", { bubbles: true })
      );
      await waitUntil(() => signals.length === 1);

      limits.maxLoaded = 5;
      await rerender();
      const requests = signals.length;
      const aborted = signals[0].aborted;
      release();
      await settled();

      assert.strictEqual(requests, 1, "no second request starts");
      assert.false(aborted, "the first request isn't aborted");
      assert
        .dom(OPTION_SELECTOR)
        .exists({ count: 5 }, "its answer shows under the new cap");
    });

    test("lowering @maxLoaded after a typed search hides rows at once", async function (assert) {
      const limits = trackedObject({ maxLoaded: 20 });
      const load = () => Promise.resolve(buildItems(10));

      await render(
        <template>
          <DSelect @load={{load}} @maxLoaded={{limits.maxLoaded}} />
        </template>
      );
      await openSelect();
      await fillIn("[role='combobox']", "Item");
      assert.dom(OPTION_SELECTOR).exists({ count: 10 }, "the search's rows");

      limits.maxLoaded = 3;
      await settled();

      assert
        .dom(OPTION_SELECTOR)
        .exists({ count: 3 }, "the lowered cap applies");
      assert.dom(".d-select__narrow").exists("and says there are more");
    });

    // A server source caps only when it opts in with `@maxLoaded`. Closing must reset the
    // once-per-query guard, or a reopen with the empty query stays silent.
    test("a capped server list shows and announces the keep-filtering hint on every open", async function (assert) {
      const announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );
      await render(
        <template>
          <EngineProbe
            @debounce={{false}}
            @load={{pagedLoad}}
            @maxLoaded={{200}}
          />
        </template>
      );
      await openSelect();
      const engine = probedEngine();

      for (let index = 0; index < 6; index++) {
        engine.revealMore();
        await settled();
      }

      const narrowCalls = () =>
        announce.withArgs(i18n("d_select.max_loaded"), "polite", 5000)
          .callCount;

      assert
        .dom(OPTION_SELECTOR)
        .exists({ count: 200 }, "the server accumulator fills the cap");
      assert
        .dom(".d-virtual-list + .d-select__narrow[role='status']")
        .exists("the filter-to-narrow hint follows the capped list viewport");
      assert
        .dom("ul[role='listbox'] .d-select__narrow")
        .doesNotExist("the hint is never an invalid listbox child");
      assert.true(
        announce
          .getCalls()
          .some(
            ({ args }) =>
              args[0] === i18n("d_select.max_loaded") && args[1] === "polite"
          ),
        "the hint is announced through the a11y service"
      );
      assert.strictEqual(
        narrowCalls(),
        1,
        "the hint announces on the first cap"
      );

      await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
      await openSelect();

      assert
        .dom(".d-select__narrow")
        .exists("the reopened list is still capped, so the hint is on screen");
      assert.strictEqual(
        narrowCalls(),
        2,
        "a reopened list is a fresh session and re-announces the hint"
      );
    });

    test("each search the cap cuts short announces the keep-filtering hint", async function (assert) {
      const announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );
      const narrowCalls = () =>
        announce.withArgs(i18n("d_select.max_loaded"), "polite", 5000)
          .callCount;

      for (const [name, load] of [
        ["a loader that answers at once", () => buildItems(10)],
        ["a loader that answers later", () => Promise.resolve(buildItems(10))],
      ]) {
        announce.resetHistory();
        await render(
          <template><DSelect @load={{load}} @maxLoaded={{3}} /></template>
        );
        await openSelect();
        assert.strictEqual(narrowCalls(), 1, `${name}: announced on open`);

        await fillIn("[role='combobox']", "Item");
        assert.dom(".d-select__narrow").exists(`${name}: still capped`);
        assert.strictEqual(
          narrowCalls(),
          2,
          `${name}: announced again for the new search`
        );
        await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
      }
    });

    // A close abandons the reveal, so its completion must not be announced on the next open.
    test("closing during a reveal does not pay its completion on the next open", async function (assert) {
      const announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );
      // Async even for page one, so a later re-query gives an observable pending→settled
      // transition with the previous rows retained — the only shape in which the reveal
      // modifier's `didUpdate` fires at all.
      const reveal = heldRevealLoad({ asyncFirstPage: true });
      const engine = await openProbe(reveal.load);

      engine.revealMore();
      await waitUntil(reveal.requested);
      // The announcement waits out the loading-feedback delay, so only a held page speaks.
      await waitUntil(() =>
        announce
          .getCalls()
          .some(({ args }) => args[0] === i18n("d_select.loading_more"))
      );

      assert.strictEqual(
        announce.withArgs(i18n("d_select.loading_more"), "polite").callCount,
        1,
        "the held reveal announces once that it started, so a completion is owed"
      );

      // Dispatched raw rather than through `triggerKeyEvent`, which awaits `settled()` and
      // would deadlock on the still-held reveal. Closing while the debt stands is the point.
      find("[role='combobox']").dispatchEvent(
        new KeyboardEvent("keydown", { key: "Escape", bubbles: true })
      );
      await dSelect().waitForClose();

      reveal.release();
      await settled();

      await openSelect();
      // A re-query is what actually flips `serverPending` with rows retained, so this is the
      // moment a surviving debt would be paid out as a completion nobody started.
      await fillIn("[role='combobox']", "Item 1");

      assert.strictEqual(
        announce.withArgs(i18n("d_select.loading_complete"), "polite")
          .callCount,
        0,
        "the abandoned reveal's completion is never announced"
      );
    });

    test("a filter change re-renders a client list without pinning a cap", async function (assert) {
      const items = buildItems(210);

      await render(<template><DSelect @options={{items}} /></template>);
      await openSelect();
      assert
        .dom(OPTION_SELECTOR)
        .exists({ count: 210 }, "the whole client list renders");
      assert
        .dom(".d-select__narrow")
        .doesNotExist("a full client list never shows the narrow hint");

      // "Item 42" is a unique substring in a 1..210 list (Item 420-429 do not exist).
      await fillIn("[role='combobox']", "Item 42");

      assert
        .dom(OPTION_SELECTOR)
        .exists({ count: 1 }, "the filter narrows the rendered list");
      assert
        .dom(".d-select__narrow")
        .doesNotExist("filtering a client list never pins a cap");
    });

    // A source that declares no paging is taken to have returned the whole set, so its row count
    // is an exact `aria-setsize` — the same number a still-paging source would report, but here it
    // is the true total rather than a running count.
    test("a bare-array server source exposes an exact set size", async function (assert) {
      const load = () => buildItems(3);

      await render(
        <template><DSelect @debounce={{false}} @load={{load}} /></template>
      );
      await openSelect();

      assert
        .dom(OPTION_SELECTOR)
        .exists({ count: 3 }, "the server rows render");
      findAll(OPTION_SELECTOR).forEach((option, index) => {
        assert
          .dom(option)
          .hasAttribute("aria-setsize", "3", "silence sized the set")
          .hasAttribute("aria-posinset", String(index + 1));
      });
    });

    test("the create row leads a set sized by what has loaded", async function (assert) {
      // A source actively mid-paging: it has told us more exists without saying how much.
      const load = () => ({ options: buildItems(2), hasMore: true });
      const createOption = (filter) => ({ id: `new:${filter}`, name: filter });

      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createOption}}
            @debounce={{false}}
            @load={{load}}
          />
        </template>
      );
      await fillIn("[role='combobox']", "Something new");

      const options = findAll(OPTION_SELECTOR);
      assert
        .dom(options[0])
        .hasText(/Something new/, "the create row is first");
      // Sizing by the loaded rows gives every row a slot it could not derive from an unsized
      // set, so the create row keeps position 1 while more pages arrive.
      assert
        .dom(options[0])
        .hasAttribute(
          "aria-setsize",
          "3",
          "two loaded rows plus the create row"
        )
        .hasAttribute("aria-posinset", "1", "the create row opens that set");
      assert
        .dom(options[2])
        .hasAttribute("aria-posinset", "3", "the loaded rows follow it");
    });

    test("a partially-loaded server response reports the declared total as its set size", async function (assert) {
      await render(
        <template><DSelect @debounce={{false}} @load={{pagedLoad}} /></template>
      );
      await openSelect();

      const options = findAll(OPTION_SELECTOR);
      assert.strictEqual(options.length, 50, "the first server page renders");
      assert
        .dom(options[49])
        // 500 rather than 50 is the whole point: a size equal to the loaded count would tell the
        // reader they had reached the end of the list at every page boundary.
        .hasAttribute("aria-posinset", "50", "the page tail has position 50")
        .hasAttribute(
          "aria-setsize",
          "500",
          "the declared total sizes the set while its tail is still loading"
        );
    });

    // A cursor source knows there is more without knowing how many. No number is true there, so
    // the set is sized by what has loaded — the rows the reader can actually reach — and becomes
    // exact the moment the source declares completeness. That last step must reach the template,
    // not merely the getter: a value already read in a render has to be invalidated to reach the
    // DOM. Completing also announces the real count, not the loaded count.
    test("a cursor source sizes its set by what has loaded until it declares completeness", async function (assert) {
      const announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );
      const allItems = buildItems(5);
      const load = (_filter, { offset = 0 }) =>
        offset === 0
          ? { options: allItems.slice(0, 3), hasMore: true }
          : { options: allItems.slice(3, 5), hasMore: false };

      const engine = await openProbe(load);

      assert
        .dom(findAll(OPTION_SELECTOR)[0])
        .hasAttribute(
          "aria-setsize",
          "3",
          "a source still paging sizes its set by the rows it has loaded"
        );
      // On open the seeded row carries the size, which for an unsized source is the rows loaded
      // so far. The count *announcement* below is the channel that must not pass 3 off as the
      // total — the two are deliberately different answers to different questions.
      assert
        .dom(`${OPTION_SELECTOR}.--active`)
        .hasAttribute(
          "aria-setsize",
          "3",
          "the seeded row is sized by the rows loaded so far"
        );

      assert.strictEqual(
        announce.withArgs(
          i18n("d_select.results_loaded", { count: 3 }),
          "polite"
        ).callCount,
        0,
        "and announces no count over the seeded row"
      );

      engine.revealMore();
      await settled();

      assert.strictEqual(
        announce.withArgs(
          i18n("d_select.results_count", { count: 5 }),
          "polite"
        ).callCount,
        1,
        "the final page announces the true result count"
      );

      const options = findAll(OPTION_SELECTOR);
      assert.strictEqual(options.length, 5, "the final page is mounted");
      options.forEach((option, index) => {
        assert
          .dom(option)
          .hasAttribute(
            "aria-setsize",
            "5",
            "completeness re-renders every row with the real set size"
          )
          .hasAttribute("aria-posinset", String(index + 1));
      });
    });

    test("an uncapped server list pages past 200 rows with no narrow hint", async function (assert) {
      const engine = await openProbe(pagedLoad);

      for (let index = 0; index < 6; index++) {
        engine.revealMore();
        await settled();
      }

      assert
        .dom(OPTION_SELECTOR)
        .exists({ count: 350 }, "every revealed page stays in the list");
      assert
        .dom(".d-select__narrow")
        .doesNotExist("no keep-filtering hint without @maxLoaded");
    });

    test("a reveal that settles quickly announces nothing", async function (assert) {
      const announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );
      const engine = await openProbe(pagedLoad);
      const before = announce.callCount;

      engine.revealMore();
      await settled();

      assert.dom(OPTION_SELECTOR).exists({ count: 100 }, "the page landed");
      assert.deepEqual(
        announce
          .getCalls()
          .slice(before)
          .map(({ args }) => args[0])
          .filter(
            (text) =>
              text === i18n("d_select.loading_more") ||
              text === i18n("d_select.loading_complete")
          ),
        [],
        "a page that lands before the loading delay is not announced"
      );
    });

    test("a held server reveal makes the retained listbox busy and announces its transitions", async function (assert) {
      const a11y = getOwner(this).lookup("service:a11y");
      const announce = sinon.spy(a11y, "announce");
      const reveal = heldRevealLoad();
      const engine = await openProbe(reveal.load);

      const initialAnnouncements = announce.callCount;
      engine.revealMore();
      await waitUntil(reveal.requested);
      // The announcement waits out the loading-feedback delay, so only a held page speaks.
      await waitUntil(() =>
        announce
          .getCalls()
          .slice(initialAnnouncements)
          .some(({ args }) => args[0] === i18n("d_select.loading_more"))
      );

      assert
        .dom("ul[role='listbox']")
        .hasAttribute(
          "aria-busy",
          "true",
          "the already-rendered listbox becomes busy while reveal is held"
        );
      assert.true(
        announce
          .getCalls()
          .slice(initialAnnouncements)
          .some(
            ({ args }) =>
              args[0] === i18n("d_select.loading_more") && args[1] === "polite"
          ),
        "server reveal announces loading more through the a11y service"
      );

      reveal.release();
      await settled();

      const busy = find("ul[role='listbox']").getAttribute("aria-busy");
      assert.true(
        [null, "false"].includes(busy),
        "aria-busy clears after the held reveal settles"
      );
      assert.true(
        announce
          .getCalls()
          .slice(initialAnnouncements)
          .some(
            ({ args }) =>
              args[0] === i18n("d_select.loading_complete") &&
              args[1] === "polite"
          ),
        "server reveal announces completion through the a11y service"
      );
    });

    test("a held reveal is announced in the render that draws its placeholder rows", async function (assert) {
      const skeletonsWhenSpoken = [];
      const a11y = getOwner(this).lookup("service:a11y");
      const announce = a11y.announce.bind(a11y);
      sinon.stub(a11y, "announce").callsFake((message, ...rest) => {
        if (message === i18n("d_select.loading_more")) {
          skeletonsWhenSpoken.push(
            findAll("ul[role='listbox'] .d-select__skeleton").length
          );
        }
        return announce(message, ...rest);
      });
      const reveal = heldRevealLoad();
      const engine = await openProbe(reveal.load);

      engine.revealMore();
      await waitUntil(reveal.requested);
      try {
        await waitUntil(() =>
          document.querySelector("ul[role='listbox'] .d-select__skeleton")
        );
        assert.strictEqual(
          skeletonsWhenSpoken.length,
          1,
          "the reveal is announced once, by the time its placeholders show"
        );
        assert.true(
          skeletonsWhenSpoken[0] > 0,
          "the announcement never runs ahead of the placeholders"
        );
      } finally {
        reveal.release();
        await settled();
      }
    });

    test("special and create rows keep flat positions around the source rows", async function (assert) {
      const items = buildItems(5);
      const extraOptions = () => [
        { id: "all", name: "All items" },
        { id: "none", name: "No item" },
      ];
      const createOption = (filter) => ({
        id: `create-${filter}`,
        name: filter,
      });

      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createOption}}
            @extraOptions={{extraOptions}}
            @options={{items}}
          />
        </template>
      );
      await fillIn("[role='combobox']", "Item");

      // Two specials, the create row, then all five source rows: 8 rows, all rendered.
      const options = findAll(OPTION_SELECTOR);
      assert.strictEqual(
        options.length,
        8,
        "specials, every source row, and the create row all render"
      );
      assert
        .dom(options[0])
        .hasText("All items", "special rows remain prepended")
        .hasAttribute("aria-posinset", "1", "the first special owns slot 1")
        .hasAttribute("aria-setsize", "8", "synthetic rows join the true set");
      assert
        .dom(options[2])
        .hasClass("--create", "the create row follows the specials")
        .hasAttribute("aria-posinset", "3", "after the special rows' slots")
        .hasAttribute(
          "aria-setsize",
          "8",
          "the create row shares the true set size"
        );
      assert
        .dom(options[3])
        .hasText("Item 1", "source rows follow the create row")
        .hasAttribute(
          "aria-posinset",
          "4",
          "the source offset includes specials and create"
        );
      assert
        .dom(options[7])
        .hasText("Item 5")
        .hasAttribute(
          "aria-posinset",
          "8",
          "the last source row closes the set"
        );
    });

    test("opening announces no count over the seeded row, and an inert client reveal stays silent", async function (assert) {
      const announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );
      const items = buildItems(60);
      const trueCountMessage = i18n("d_select.results_count", { count: 60 });

      await render(<template><EngineProbe @options={{items}} /></template>);
      await openSelect();

      // Opening seeds a cursor, so the set size reaches the reader through the seeded row's own
      // position rather than a competing live-region count — the two in one moment leave
      // assistive tech speaking only one of them. Read before the click below, which closes the
      // list and takes the cursor with it.
      assert
        .dom(`${OPTION_SELECTOR}.--active`)
        .hasAttribute("aria-posinset", "1")
        .hasAttribute(
          "aria-setsize",
          "60",
          "the seeded row carries the true client total"
        );

      const engine = probedEngine();

      assert.strictEqual(
        announce.withArgs(trueCountMessage, "polite").callCount,
        0,
        "opening does not announce a count over the row"
      );

      assert.false(engine.revealMore(), "a client reveal is an inert no-op");
      await settled();

      assert.strictEqual(
        announce.withArgs(trueCountMessage, "polite").callCount,
        0,
        "the inert reveal does not announce the unchanged total either"
      );
    });

    test("a held server reveal shows skeleton rows below the mounted options", async function (assert) {
      const reveal = heldRevealLoad();
      const engine = await openProbe(reveal.load);
      assert
        .dom("ul[role='listbox'] .d-select__skeleton")
        .doesNotExist("a settled list shows no placeholder rows");

      engine.revealMore();
      await waitUntil(reveal.requested);

      // Released in `finally`: a throwing assertion would otherwise leave the load pending,
      // hanging teardown until the qunit timeout and poisoning the next test.
      try {
        // Retained rows plus a placeholder for the page in flight: without this the list just
        // stops with no sighted feedback, since aria-busy is only exposed to assistive tech.
        assert
          .dom(OPTION_SELECTOR)
          .exists({ count: 50 }, "the already-loaded rows stay mounted");

        // Only a load slow enough to read as stuck earns visible feedback. Tests shorten that
        // wait to a few milliseconds, so its absence before then is pinned in the unit tests.
        await waitUntil(() =>
          document.querySelector("ul[role='listbox'] .d-select__skeleton")
        );
        const skeletons = findAll("ul[role='listbox'] .d-select__skeleton");
        assert.true(
          skeletons.length > 0,
          "placeholder rows mark the pending page"
        );
        assert
          .dom(skeletons[0])
          .hasAttribute(
            "aria-hidden",
            "true",
            "placeholders are hidden from AT"
          )
          // A listbox admits only option and group children, so a bare list item would be
          // an invalid child even though aria-hidden already removes it from the tree.
          .hasAttribute(
            "role",
            "presentation",
            "placeholders carry no list semantics"
          );
        assert.false(
          skeletons.some((el) => el.matches("[role='option']")),
          "placeholders never enter the roving-focus option set"
        );
      } finally {
        reveal.release();
        await settled();
      }

      assert
        .dom("ul[role='listbox'] .d-select__skeleton")
        .doesNotExist("placeholders clear once the page lands");
      assert.dom(OPTION_SELECTOR).exists({ count: 100 }, "the page appended");
    });

    // A reopen has to describe the list again rather than inherit the previous open's silence.
    // The set size travels with the seeded row, so what must survive a reopen is the seed — a
    // reopen that restored no cursor would leave the reader with a list and no way to know what
    // is in it, which is the failure a count-based assertion here used to stand in for.
    test("reopening the list describes it again through the seeded row", async function (assert) {
      const a11y = getOwner(this).lookup("service:a11y");
      const announce = sinon.spy(a11y, "announce");
      const items = buildItems(60);
      const message = i18n("d_select.results_count", { count: 60 });

      await render(<template><DSelect @options={{items}} /></template>);
      await openSelect();
      assert
        .dom(`${OPTION_SELECTOR}.--active`)
        .hasAttribute("aria-setsize", "60", "opening describes the set");

      await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
      assert.dom("ul[role='listbox']").doesNotExist("the overlay closed");
      await openSelect();

      assert
        .dom(`${OPTION_SELECTOR}.--active`)
        .hasAttribute("aria-posinset", "1")
        .hasAttribute(
          "aria-setsize",
          "60",
          "reopening seeds a cursor that describes the set again"
        );
      assert.strictEqual(
        announce.withArgs(message, "polite").callCount,
        0,
        "and does not announce a count over it"
      );
    });

    test("a new query is not announced as loading more results", async function (assert) {
      const a11y = getOwner(this).lookup("service:a11y");
      const announce = sinon.spy(a11y, "announce");
      const query = heldQueryLoad(pageOf(ALL_ITEMS, 0));

      await render(
        <template>
          <DSelect @debounce={{false}} @load={{query.load}} />
        </template>
      );
      await openSelect();

      const before = announce.callCount;
      // Deliberately un-awaited: `fillIn` settles the runloop, which would block on the
      // held promise. The point is to observe the mid-flight state.
      const querying = fillIn("[role='combobox']", "Item 4");
      await waitUntil(query.asked);

      const during = announce.getCalls().slice(before);
      // A re-query also holds the old rows and also reads as pending, but it is a
      // replacement, not more results — and its rows/total are stale until it lands.
      assert.false(
        during.some(({ args }) => args[0] === i18n("d_select.loading_more")),
        "a replacement query never announces loading more"
      );
      assert.false(
        during.some(({ args }) => /result/i.test(String(args[0]))),
        "the retained previous rows are never announced as the new count"
      );

      query.release({ options: ALL_ITEMS.slice(0, 7), total: 7 });
      await querying;
      await settled();

      // Reported by the row, not by a count over it. The query keeps the cursor on the first
      // row, so the set it changed is announced by asking for that row again — which reports
      // the match and the new size together.
      assert
        .dom("[role='option'].--active")
        .hasAttribute(
          "aria-setsize",
          "7",
          "the settled query reports its own true count"
        );
    });

    // A short outgoing list is distinguishable from a viewport-filling default. Mirroring an
    // empty one exactly would render a blank panel, which reads as a broken list rather than a
    // loading one, so that case alone gets a floor of one row.
    test("a reload's skeleton stands in for the list it replaces", async function (assert) {
      const cases = [
        { name: "four outgoing rows", outgoing: 4, skeletons: 4 },
        { name: "an empty outgoing list", outgoing: 0, skeletons: 1 },
      ];

      for (const { name, outgoing, skeletons } of cases) {
        const query = heldQueryLoad({
          options: buildItems(outgoing),
          total: outgoing,
        });

        await render(
          <template>
            <DSelect @debounce={{false}} @load={{query.load}} />
          </template>
        );
        await openSelect();
        assert
          .dom(OPTION_SELECTOR)
          .exists(
            { count: outgoing },
            `${name}: the outgoing rows are showing`
          );

        const querying = fillIn("[role='combobox']", "Item 4");
        await waitUntil(query.asked);
        await waitUntil(() => find(".d-select__skeleton"));

        assert
          .dom(".d-select__skeleton")
          .exists(
            { count: skeletons },
            `${name}: the skeleton matches the outgoing row count, with a floor of one`
          );

        query.release({ options: buildItems(2), total: 2 });
        await querying;
        await settled();
      }
    });

    test("a slow re-query replaces the superseded rows with the skeleton", async function (assert) {
      const query = heldQueryLoad(Promise.resolve(pageOf(ALL_ITEMS, 0)));

      await render(
        <template>
          <DSelect @debounce={{false}} @load={{query.load}} />
        </template>
      );
      await openSelect();

      assert.dom(".d-select__skeleton").doesNotExist("settled rows are shown");

      // Un-awaited: settling would block on the held promise, and the whole point is the
      // mid-flight state.
      const querying = fillIn("[role='combobox']", "Item 4");
      await waitUntil(query.asked);

      // Retention still absorbs the first moments, so a source that answers quickly never
      // flickers; only a wait long enough to read as stuck gives the rows up.
      assert
        .dom("[role='option']")
        .exists("the previous rows are retained before the threshold");

      await waitUntil(() => find(".d-select__skeleton"));

      assert
        .dom("[role='option']")
        .doesNotExist(
          "past the threshold no superseded row is left to click or arrow onto"
        );

      query.release({ options: ALL_ITEMS.slice(0, 7), total: 7 });
      await querying;
      await settled();

      assert.dom(".d-select__skeleton").doesNotExist("the skeleton clears");
      assert
        .dom(OPTION_SELECTOR)
        .exists({ count: 7 }, "and the new query's rows replace it");
    });
  }
);

function loaderState() {
  return trackedObject({
    calls: 0,
    scope: "a",
  });
}

module(
  "Integration | ui-kit | select | DSelect | load timing",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a loader may read and write tracked state", async function (assert) {
      const state = loaderState();
      const load = () => {
        state.calls++;
        return [{ id: 1, name: "One" }];
      };

      await render(
        <template>
          <span class="loader-calls">{{state.calls}}</span>
          <DSelect @load={{load}} />
        </template>
      );
      await openSelect();

      assert
        .dom(OPTION_SELECTOR)
        .exists({ count: 1 }, "the rows the loader returned render");
      assert
        .dom(".loader-calls")
        .hasText("1", "the loader's own write reaches the page");
    });

    test("state a loader reads does not restart its request", async function (assert) {
      const releases = [];
      const signals = [];
      const scopes = [];
      const state = loaderState();
      const allItems = buildItems(100);
      const load = (_filter, { offset = 0, signal }) => {
        scopes.push(state.scope);
        signals.push(signal);
        if (offset === 0) {
          return pageOf(allItems, offset);
        }
        return new Promise((resolve) => {
          releases.push(() => resolve(pageOf(allItems, offset)));
        });
      };

      const engine = await openProbe(load);

      engine.revealMore();
      await rerender();
      assert.strictEqual(
        signals.length,
        2,
        "the reveal asks for the next page"
      );

      state.scope = "b";
      await rerender();

      assert.strictEqual(
        signals.length,
        2,
        "changing what the loader read does not ask again"
      );
      assert.false(signals[1].aborted, "the reveal request keeps running");

      releases.forEach((release) => release());
      await settled();
    });

    test("a reveal or a reload fetches without waiting for the filter debounce", async function (assert) {
      const cases = [
        {
          name: "revealMore",
          run: (engine) => engine.revealMore(),
          expected: [0, 50],
          message: "the next page is requested at once",
        },
        {
          name: "reload",
          run: (engine) => engine.reload(),
          expected: [0, 0],
          message: "the first page is requested again at once",
        },
      ];

      for (const { name, run, expected, message } of cases) {
        const offsets = [];
        const allItems = buildItems(100);
        const load = (_filter, { offset = 0 }) => {
          offsets.push(offset);
          return Promise.resolve(pageOf(allItems, offset));
        };

        await render(<template><EngineProbe @load={{load}} /></template>);
        await openSelect();

        run(probedEngine());
        await rerender();

        assert.deepEqual(offsets, expected, `${name}: ${message}`);
        await settled();
      }
    });

    test("a filter change waits for the debounce, but clearing the search does not", async function (assert) {
      const one = [{ id: 1, name: "One" }];
      const top = [{ id: 9, name: "Top" }];
      const resolveLater = (rows) =>
        new Promise((resolve) => setTimeout(() => resolve(rows), 50));
      const cases = [
        {
          name: "an async loader",
          result: (filter) =>
            filter ? Promise.resolve(one) : resolveLater(top),
          debounce: undefined,
          sentAtOnce: false,
          message:
            "the new query is not sent while the reader may still be typing",
          clearedRows: ["1"],
          clearedMessage: "the previous rows stay while the answer loads",
        },
        {
          name: "a synchronous loader with an explicit debounce",
          result: (filter) => (filter ? one : top),
          debounce: true,
          sentAtOnce: false,
          message: "the consumer's delay wins",
          clearedRows: ["9"],
          clearedMessage: "the first render after clearing shows its answer",
        },
        {
          name: "a loader that answers only the empty search at once",
          result: (filter) => (filter ? Promise.resolve(one) : top),
          debounce: undefined,
          sentAtOnce: true,
          message:
            "its last answer came at once, so the new query is asked at once",
          clearedRows: ["9"],
          clearedMessage: "the first render after clearing shows its answer",
        },
      ];

      for (const {
        name,
        result,
        debounce,
        sentAtOnce,
        message,
        clearedRows,
        clearedMessage,
      } of cases) {
        const filters = [];
        const load = (filter) => {
          filters.push(filter);
          return result(filter);
        };

        await render(
          <template>
            <DSelect @debounce={{debounce}} @load={{load}} @variant="button" />
          </template>
        );
        await click(".d-select__trigger");

        const clock = sinon.useFakeTimers({
          now: Date.now(),
          shouldAdvanceTime: false,
          toFake: ["setTimeout", "clearTimeout", "Date"],
        });

        try {
          // These searches don't settle: settling would end the debounce before the checks.
          let searched;
          withRealDebounceDelaysInTests(() => {
            emberRun(() => {
              searched = dSelect().search("on", { settle: false });
            });
          });
          await searched;
          assert.strictEqual(
            filters.includes("on"),
            sentAtOnce,
            `${name}: ${message}`
          );

          await clock.tickAsync(INPUT_DELAY - 1);
          await rerender();

          assert.strictEqual(
            filters.includes("on"),
            sentAtOnce,
            `${name}: still waiting before the debounce deadline`
          );

          await clock.tickAsync(1);
          await rerender();

          assert.strictEqual(
            filters.at(-1),
            "on",
            `${name}: it is sent once the debounce ends`
          );

          let cleared;
          withRealDebounceDelaysInTests(() => {
            emberRun(() => {
              cleared = dSelect().search("", { settle: false });
            });
          });
          assert.strictEqual(
            filters.at(-1),
            "",
            `${name}: clearing the search asks for it at once`
          );
          await cleared;
          assert.deepEqual(
            findAll("[role='option']").map((option) => option.dataset.value),
            clearedRows,
            `${name}: ${clearedMessage}`
          );
          await clock.runAllAsync();
        } finally {
          clock.restore();
        }
        await settled();
      }
    });

    test("a loader that answers synchronously filters without the debounce", async function (assert) {
      const filters = [];
      const load = (filter) => {
        filters.push(filter);
        return [
          { id: 1, name: "One" },
          { id: 2, name: "Two" },
        ].filter((item) => item.name.toLowerCase().includes(filter));
      };

      await render(
        <template><DSelect @load={{load}} @variant="button" /></template>
      );
      await click(".d-select__trigger");

      // Don't settle: settling would wait out a debounce, so the check couldn't show there is none.
      const typed = dSelect().search("tw", { settle: false });
      assert.true(filters.includes("tw"), "the query is asked at once");
      await typed;
      assert.deepEqual(
        findAll("[role='option']").map((option) => option.dataset.value),
        ["2"],
        "the first render after the keystroke shows its answer"
      );
      await settled();
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | windowed paging",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      enableVirtualization();
    });

    hooks.afterEach(function () {
      disableVirtualization();
    });

    test("raising @maxLoaded pages on from where the list stopped", async function (assert) {
      const items = buildItems(6);
      for (const [name, firstPage, raisedTo, expected] of [
        ["a page that fills the cap", 2, 4, [0, 2]],
        ["a page the cap cuts", 3, 5, [0, 3]],
      ]) {
        const limits = trackedObject({ maxLoaded: 2 });
        const calls = [];
        const load = (_filter, { offset = 0, cursor, page }) => {
          calls.push({ offset, cursor, page });
          const size = offset === 0 ? firstPage : 2;
          return Promise.resolve({
            options: items.slice(offset, offset + size),
            hasMore: offset + size < items.length,
            cursor: `after-${offset + size}`,
          });
        };

        await render(
          <template>
            <DSelect @load={{load}} @maxLoaded={{limits.maxLoaded}} />
          </template>
        );
        await openSelect();
        assert.dom(OPTION_SELECTOR).exists({ count: 2 }, `${name}: capped`);

        limits.maxLoaded = raisedTo;
        await settled();

        assert.deepEqual(
          calls.map((call) => call.offset),
          expected,
          `${name}: the next page starts after the rows already loaded`
        );
        assert.deepEqual(
          calls.at(-1),
          { offset: expected[1], cursor: `after-${expected[1]}`, page: 2 },
          `${name}: with the cursor and page number it was given`
        );
        assert
          .dom(OPTION_SELECTOR)
          .exists({ count: raisedTo }, `${name}: the raised cap fills up`);
        await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
      }
    });

    test("a pick that clears the search reloads the list without rebuilding the outgoing rows", async function (assert) {
      const items = buildItems(5);
      const load = (filter) =>
        new Promise((resolve) =>
          later(
            () =>
              resolve({
                options: items.filter((item) => item.name.includes(filter)),
              }),
            20
          )
        );
      const value = tracked([]);
      const onChange = (next) => (value.value = next);

      await render(
        <template>
          {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
          <style>
            .d-virtual-list {
              height: 400px;
              overflow-y: auto;
            }
          </style>
          <DSelect
            @load={{load}}
            @loadContext={{value.value}}
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{value.value}}
          />
        </template>
      );
      const select = dSelect();
      await select.open();
      await select.search("Item 1");
      await select.select(1);

      assert.deepEqual(value.value, [1], "the pick is held");
      assert.dSelect().hasOptionNames(
        items.map((item) => item.name),
        "the whole list is back"
      );
    });

    test("a page that adds no rows does not stall paging at the end of the list", async function (assert) {
      const pages = [buildItems(10), [], buildItems(20).slice(10)];
      let calls = 0;
      const load = () => {
        const items = pages[calls] ?? [];
        calls++;
        return { options: items, hasMore: calls < pages.length };
      };

      await render(
        <template>
          {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
          <style>
            .d-virtual-list {
              height: 400px;
              overflow-y: auto;
            }
          </style>
          <EngineProbe @debounce={{false}} @load={{load}} />
        </template>
      );
      await openSelect();
      await waitUntil(() => calls >= 3, { timeout: 2000 }).catch(() => {});
      await settled();

      assert.strictEqual(
        calls,
        3,
        "the short list stays at its end, so the page after the empty one is fetched"
      );
      assert.strictEqual(
        probedEngine().loadedCount,
        20,
        "the rows after the empty page are loaded"
      );
    });
  }
);
