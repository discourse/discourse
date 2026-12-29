import { tracked } from "@glimmer/tracking";
import {
  click,
  fillIn,
  find,
  focus,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { settledAfterFrame } from "discourse/tests/helpers/qunit-helpers";
import {
  activeRow,
  chips,
  FRUIT,
  fruitLoader,
  gatedLoader,
  input,
  listbox,
  recordHeaderFrames,
  renderList,
  rowNames,
  rows,
  type,
} from "discourse/tests/helpers/ui-kit/select/d-select-list-helpers";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import DSelectList from "discourse/ui-kit/select/d-select-list";

module("Integration | ui-kit | select | DSelectList", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.a11y = this.owner.lookup("service:a11y");
    this.announce = sinon.spy(this.a11y, "announce");
  });

  module("loading", function () {
    test("DSelectList list header state reports the query its results answer", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const gate = gatedLoader();
      const load = gate.load;
      await render(
        <template>
          <DSelectList
            @debounce={{false}}
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          >
            <:listHeader as |state|>
              {{#unless state.appliedFilter}}
                <span class="test-suggested">Suggested</span>
              {{/unless}}
            </:listHeader>
          </DSelectList>
        </template>
      );

      await focus(input());
      gate.hold();
      try {
        fillIn(input(), "an");
        await new Promise((resolve) => setTimeout(resolve, 50));
        assert
          .dom(".test-suggested")
          .exists(
            "the header stays while the shown rows still answer the empty query"
          );
      } finally {
        gate.release();
      }
      await settled();
      assert
        .dom(".test-suggested")
        .doesNotExist("the header changes with the rows it describes");
    });
    test("DSelectList builds no options below @minChars", async function (assert) {
      let builds = 0;
      const options = () => {
        builds++;
        return [{ id: 1, name: "One" }];
      };
      await render(
        <template>
          <DSelectList @minChars={{3}} @options={{options}} />
        </template>
      );
      assert.strictEqual(
        builds,
        0,
        "only the hint shows, so nothing is listed"
      );
    });

    test("DSelectList state reports no search and no results below @minChars", async function (assert) {
      const options = [
        { id: 1, name: "Apple" },
        { id: 2, name: "Apricot" },
      ];
      await render(
        <template>
          <DSelectList
            @minChars={{2}}
            @options={{options}}
            @texts={{hash ariaLabel="Fruit"}}
          >
            <:listHeader as |state|>
              <span class="test-state">
                {{~state.appliedFilter}}|{{state.total}}|{{state.loadedCount~}}
              </span>
            </:listHeader>
          </DSelectList>
        </template>
      );

      await fillIn(input(), "ap");
      assert.dom(".test-state").hasText("ap|2|2", "precondition: results show");

      await fillIn(input(), "a");
      assert
        .dom(".test-state")
        .hasText("|0|0", "only the hint shows, so nothing describes results");
    });

    test("DSelectList state is not pending after a pick clears a search below @minChars", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = async (filter) => [
        { id: 1, name: `${filter} one` },
        { id: 2, name: `${filter} two` },
      ];
      await render(
        <template>
          <DSelectList
            @debounce={{false}}
            @load={{load}}
            @minChars={{2}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          >
            <:listHeader as |state|>
              <span class="test-pending">{{if state.pending "yes" "no"}}</span>
            </:listHeader>
          </DSelectList>
        </template>
      );

      await fillIn(input(), "an");
      await click("[role='option']");

      assert.deepEqual(held.value, [1], "precondition: the pick landed");
      assert
        .dom(input())
        .hasValue("", "precondition: the pick cleared the search");
      assert
        .dom(".test-pending")
        .hasText("no", "nothing loads below @minChars, so nothing is pending");

      await fillIn(input(), "a");
      assert
        .dom(".test-pending")
        .hasText("no", "a search still below @minChars is not pending either");
    });

    /**
     * Records the header at every painted frame, which is what a reader can see, unlike a DOM
     * mutation that a second render replaces before the browser paints.
     */
    function recordPaintedHeaders() {
      const frames = [];
      let recording = true;
      const current = () =>
        ["query", "pending", "skeleton"]
          .map((key) => find(`.test-${key}`)?.textContent.trim())
          .join("|");
      const sample = () => {
        if (!recording) {
          return;
        }
        const frame = current();
        if (find(".test-skeleton") && frames.at(-1) !== frame) {
          frames.push(frame);
        }
        requestAnimationFrame(sample);
      };
      requestAnimationFrame(sample);
      /** Waits until a painted frame has shown the header as it reads now. */
      const untilPainted = () => waitUntil(() => frames.at(-1) === current());
      return {
        untilPainted,
        async stop() {
          await untilPainted();
          recording = false;
          return frames;
        },
      };
    }

    /** A loader that holds every request, and rejects on abort as fetch does. */
    function heldRequests() {
      const answers = [];
      const load = (filter, { signal, offset = 0 }) =>
        new Promise((resolve, reject) => {
          answers.push({ resolve, offset });
          signal?.addEventListener("abort", () =>
            reject(new DOMException("Aborted", "AbortError"))
          );
        });
      return { answers, load };
    }

    test("DSelectList clips a skeleton taller than its cap, with no scrollbar", async function (assert) {
      const { answers, load } = heldRequests();
      render(
        <template>
          <DSelectList @load={{load}} @texts={{hash ariaLabel="Fruit"}} />
        </template>
      );
      await waitUntil(() => answers.length === 1);
      const list = find(".d-select__listbox.--loading");
      assert.true(
        list.scrollHeight > list.clientHeight,
        "the bars overflow the list's cap"
      );
      assert.strictEqual(
        list.offsetWidth - list.clientWidth,
        0,
        "no scrollbar takes the bars' room"
      );
      answers[0].resolve([]);
      await settled();
    });

    test("DSelectList state counts a first page's placeholders as showing", async function (assert) {
      const { answers, load } = heldRequests();
      const frames = recordPaintedHeaders();
      render(
        <template>
          <DSelectList @load={{load}} @texts={{hash ariaLabel="Fruit"}}>
            <:listHeader as |state|>
              <span class="test-query">{{state.appliedFilter}}</span>
              <span class="test-pending">{{if state.pending "yes" "no"}}</span>
              <span class="test-skeleton">
                {{~if state.showingSkeleton "yes" "no"~}}
              </span>
            </:listHeader>
          </DSelectList>
        </template>
      );
      await waitUntil(() => answers.length === 1);
      // Wait until a frame paints the header while the first page loads.
      await frames.untilPainted();
      answers[0].resolve([{ id: 1, name: "One" }]);
      await settled();

      assert.deepEqual(
        await frames.stop(),
        ["|yes|yes", "|no|no"],
        "placeholders are all that shows until the first page lands"
      );
    });

    test("DSelectList state counts placeholders behind hidden rows as showing", async function (assert) {
      const { answers, load } = heldRequests();
      const held = [1, 2];
      const heldRecords = [
        { id: 1, name: "One" },
        { id: 2, name: "Two" },
      ];
      render(
        <template>
          <DSelectList
            @hideSelected={{true}}
            @load={{load}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held}}
            @valueRecords={{heldRecords}}
          >
            <:listHeader as |state|>
              <span class="test-query">{{state.appliedFilter}}</span>
              <span class="test-pending">{{if state.pending "yes" "no"}}</span>
              <span class="test-skeleton">
                {{~if state.showingSkeleton "yes" "no"~}}
              </span>
            </:listHeader>
          </DSelectList>
        </template>
      );
      await waitUntil(() => answers.length === 1);
      answers[0].resolve({ options: heldRecords, hasMore: true });
      await waitUntil(() => answers.length === 2);
      const frames = recordPaintedHeaders();
      // Wait until a frame paints the header while the next page loads.
      await frames.untilPainted();
      answers[1].resolve({
        options: [{ id: 3, name: "Three" }],
        hasMore: false,
      });
      await settled();

      assert.deepEqual(
        await frames.stop(),
        ["|yes|yes", "|no|no"],
        "every loaded row is held, so placeholders show until a visible row lands"
      );
      assert.dom("[role='option']").exists({ count: 1 });
    });

    test("DSelectList state separates a pending search from a showing skeleton", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const gate = gatedLoader();
      const load = gate.load;
      await render(
        <template>
          <DSelectList
            @debounce={{false}}
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          >
            <:listHeader as |state|>
              <span class="test-query">{{state.appliedFilter}}</span>
              <span class="test-pending">{{if state.pending "yes" "no"}}</span>
              <span class="test-skeleton">
                {{~if state.showingSkeleton "yes" "no"~}}
              </span>
            </:listHeader>
          </DSelectList>
        </template>
      );

      await focus(input());
      assert.dom(".test-pending").hasText("no", "nothing is in flight at rest");
      gate.hold();
      try {
        const frames = recordHeaderFrames();
        fillIn(input(), "an");
        await waitUntil(
          () => find(".test-skeleton")?.textContent.trim() === "yes",
          { timeout: 2000 }
        );
        assert.deepEqual(
          frames.stop(),
          ["|yes|no", "|yes|yes"],
          "a search is pending at once with the previous results still answering the empty search; the skeleton replaces them later, and query keeps naming the last search that finished"
        );
      } finally {
        gate.release();
      }
      await settled();
      assert.dom(".test-pending").hasText("no");
      assert.dom(".test-skeleton").hasText("no");
      assert
        .dom(".test-query")
        .hasText("an", "the new results answer the new search");
    });
  });

  module("rows", function () {
    test("DSelectList loads the next page at the end", async function (assert) {
      // The suite renders lists unwindowed by default; the end-of-list signal needs windowing.
      enableVirtualization();
      try {
        const held = tracked([]);
        const setHeld = (next) => (held.value = next);
        const many = Array.from({ length: 120 }, (_, i) => ({
          id: i + 1,
          name: `Item ${i + 1}`,
        }));
        const offsets = [];
        const load = async (filter, { offset = 0, limit = 50 }) => {
          offsets.push(offset);
          return {
            options: many.slice(offset, offset + limit),
            hasMore: offset + limit < many.length,
          };
        };
        await render(
          <template>
            <DSelectList
              @load={{load}}
              @onChange={{setHeld}}
              @texts={{hash ariaLabel="Items"}}
              @value={{held.value}}
            />
          </template>
        );

        const scroller = find(".d-select.--list .d-virtual-list");
        assert.true(rows().length < many.length, "the list mounts a window");
        scroller.scrollTop = scroller.scrollHeight;
        await triggerEvent(scroller, "scroll");
        await settledAfterFrame();

        assert.true(offsets.length > 1, "scrolling to the end loaded a page");
      } finally {
        disableVirtualization();
      }
    });

    test("DSelectList scrolls the active row into view", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const many = Array.from({ length: 60 }, (_, i) => ({
        id: i + 1,
        name: `Item ${i + 1}`,
      }));
      await render(
        <template>
          <DSelectList
            @onChange={{setHeld}}
            @options={{many}}
            @texts={{hash ariaLabel="Items"}}
            @value={{held.value}}
          />
        </template>
      );

      await focus(input());
      await type("Item");
      await triggerKeyEvent(input(), "keydown", "PageDown");

      const active = activeRow();
      assert.dom(active).hasText("Item 60", "the last row is active");
      const box = active.getBoundingClientRect();
      const view = listbox().closest(".d-virtual-list").getBoundingClientRect();
      assert.true(box.bottom <= view.bottom + 1, "the row's bottom is visible");
      assert.true(box.top >= view.top - 1, "the row's top is visible");
    });
  });

  module("lifecycle and reload", function () {
    test("DSelectList reloads when its load context changes, focused or not, and as focus leaves", async function (assert) {
      const held = tracked([]);
      const context = tracked({ scope: "a" });
      const calls = [];
      const load = async (filter, { context: requestContext }) => {
        calls.push(requestContext?.scope);
        return FRUIT;
      };
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @loadContext={{context.value}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
          <button class="elsewhere" type="button">Elsewhere</button>
        </template>
      );

      context.value = { scope: "b" };
      await settled();
      assert.strictEqual(calls.at(-1), "b", "reloaded while unfocused");

      await focus(input());
      context.value = { scope: "c" };
      await settled();
      assert.strictEqual(calls.at(-1), "c", "reloaded while focused");

      // One action moves focus out of the list and changes the context.
      document.querySelector(".elsewhere").focus();
      context.value = { scope: "d" };
      await settled();
      assert.strictEqual(calls.at(-1), "d", "reloaded as focus left");
    });

    test("DSelectList footer state has no close", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      let footer;
      const capture = (state) => {
        footer = state;
      };
      await render(
        <template>
          <DSelectList
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          >
            <:footer as |state|>
              {{capture state}}
            </:footer>
          </DSelectList>
        </template>
      );

      assert.strictEqual(footer?.close, undefined, "no close in the state");
      assert.false(footer?.hasValue, "nothing is held");
    });

    test("DSelectList searchIcon trails its search field", async function (assert) {
      const held = tracked([]);
      await renderList(held, {
        options: FRUIT,
        searchIcon: "magnifying-glass",
      });

      const filter = find(".d-select__filter");
      const icon = find(".d-icon-magnifying-glass");
      assert.dom(icon).hasAttribute("aria-hidden", "true");
      assert.strictEqual(
        filter.compareDocumentPosition(icon),
        Node.DOCUMENT_POSITION_FOLLOWING,
        "the icon follows the input"
      );
    });

    test("DSelectList suppressFooter drops a passed footer", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      await render(
        <template>
          <DSelectList
            @onChange={{setHeld}}
            @options={{FRUIT}}
            @suppressFooter={{true}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          >
            <:footer>
              <span class="test-footer">Footer</span>
            </:footer>
          </DSelectList>
        </template>
      );

      assert.dom("[role='listbox']").exists("the list renders");
      assert.dom(".d-select__footer").doesNotExist("no footer region");
      assert.dom(".test-footer").doesNotExist("no footer content");
    });
  });

  module("hideSelected and listHeader", function () {
    test("DSelectList hideSelected moves picked rows out of the list without a reload", async function (assert) {
      const held = tracked([]);
      const calls = [];
      const load = fruitLoader(calls);
      await renderList(held, { hideSelected: true, load });

      const requests = calls.length;
      await click(rows().find((row) => row.textContent.includes("Banana")));
      assert.deepEqual(held.value, [2], "Banana was picked");
      assert.false(
        rowNames().includes("Banana"),
        "the picked row left the list"
      );

      await click(chips()[0].querySelector("button"));
      assert.true(rowNames().includes("Banana"), "the removed row came back");
      assert.strictEqual(calls.length, requests, "no request in between");
    });

    test("DSelectList hideSelected loads on while every loaded row is held", async function (assert) {
      const held = tracked([1, 2]);
      const offsets = [];
      const load = async (filter, { offset = 0 }) => {
        offsets.push(offset);
        return {
          options: FRUIT.slice(offset, offset + 2),
          hasMore: offset + 2 < FRUIT.length,
        };
      };
      const resolveValue = async (id) => FRUIT.find((item) => item.id === id);
      await renderList(held, { hideSelected: true, load, resolveValue });
      await settled();

      assert.deepEqual(
        rowNames(),
        ["Cherry", "Date"],
        "the next page fills the list in"
      );
      assert.deepEqual(offsets, [0, 2], "the source is asked for it");
      assert
        .dSelect()
        .hasNoMessage("empty", "the list never claims there are no results");
    });

    test("DSelectList hideSelected shows the narrow hint when the cap stops paging over held rows", async function (assert) {
      const held = tracked([1, 2]);
      const setHeld = (next) => (held.value = next);
      const load = async (filter, { offset = 0 }) => ({
        options: FRUIT.slice(offset, offset + 2),
        hasMore: offset + 2 < FRUIT.length,
      });
      const resolveValue = async (id) => FRUIT.find((item) => item.id === id);
      await render(
        <template>
          <DSelectList
            @hideSelected={{true}}
            @load={{load}}
            @maxLoaded={{2}}
            @onChange={{setHeld}}
            @resolveValue={{resolveValue}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          />
        </template>
      );

      assert
        .dom(".d-select__narrow")
        .exists("the hint says narrowing the search finds more");
      assert
        .dSelect()
        .hasNoMessage("empty", "the list doesn't claim there are no results");

      await type("a");
      assert
        .dom(".d-select__narrow")
        .exists("a search held back by the cap shows the hint too");
      assert
        .dSelect()
        .hasNoMessage("empty", "and doesn't claim there are no results either");
    });

    test("DSelectList hideSelected shows the narrow hint when a lowered cap leaves only held rows", async function (assert) {
      const cap = tracked(10);
      const held = [FRUIT[0].id, FRUIT[1].id];
      const heldRecords = FRUIT.slice(0, 2);
      const load = async () => FRUIT;
      await render(
        <template>
          <DSelectList
            @hideSelected={{true}}
            @load={{load}}
            @maxLoaded={{cap.value}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held}}
            @valueRecords={{heldRecords}}
          />
        </template>
      );
      assert.deepEqual(
        rowNames(),
        FRUIT.slice(2).map((fruit) => fruit.name),
        "the complete answer shows its unheld rows"
      );

      cap.value = 2;
      await settled();

      assert.deepEqual(rowNames(), [], "the cap now shows only held rows");
      assert
        .dom(".d-select__narrow")
        .exists("the hint says narrowing the search finds more");
      assert
        .dSelect()
        .hasNoMessage("empty", "the list doesn't claim there are no results");
    });

    test("DSelectList hideSelected drops the per-row selection marker", async function (assert) {
      const held = tracked([1]);
      await renderList(held, { hideSelected: true, options: FRUIT });

      assert.strictEqual(rows().length, 3, "the held row is left out");
      assert
        .dom(".d-select.--list .d-select__option-selected-icon")
        .doesNotExist(
          "no row carries a marker that could only ever read unselected"
        );
    });

    test("DSelectList listHeader shows with an empty query from a load source", async function (assert) {
      const held = tracked([]);
      const setHeld = (next) => (held.value = next);
      const load = fruitLoader();
      await render(
        <template>
          <DSelectList
            @load={{load}}
            @onChange={{setHeld}}
            @texts={{hash ariaLabel="Fruit"}}
            @value={{held.value}}
          >
            <:listHeader as |state|>
              {{#unless state.filter}}
                <span class="test-suggested">Suggested</span>
              {{/unless}}
            </:listHeader>
          </DSelectList>
        </template>
      );

      assert.dom(".test-suggested").exists("shown with an empty query");
      assert
        .dom(".d-select.--list [role='listbox'] .test-suggested")
        .doesNotExist("the header sits outside the listbox");

      await focus(input());
      await type("an");
      assert.dom(".test-suggested").doesNotExist("hidden while typing");
    });
  });
});
