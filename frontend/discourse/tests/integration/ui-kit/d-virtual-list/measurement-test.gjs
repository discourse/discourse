import { tracked } from "@glimmer/tracking";
import { trustHTML } from "@ember/template";
import {
  find,
  findAll,
  getRootElement,
  render,
  settled,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { settledAfterFrame } from "discourse/tests/helpers/qunit-helpers";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import DVirtualList from "discourse/ui-kit/d-virtual-list";

const ESTIMATE_PX = 40;
const COUNT = 100;

// Rows cycle through four DIFFERENT heights, none of them the estimate. Uniform
// rows would let an implementation that reports one hardcoded height, or that
// attributes a measurement to the wrong row, satisfy every assertion here.
const HEIGHTS = [40, 65, 90, 115];

const estimate = () => ESTIMATE_PX;

function buildRows(count) {
  return Array.from({ length: count }, (_, index) => ({
    id: index,
    text: `row ${index}`,
    sizeClass: `row--h${index % HEIGHTS.length}`,
  }));
}

function mountedRows() {
  return findAll(".d-virtual-list__item").sort(
    (a, b) => Number(a.dataset.index) - Number(b.dataset.index)
  );
}

module("Integration | ui-kit | DVirtualList | measurement", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    enableVirtualization();
  });

  hooks.afterEach(function () {
    disableVirtualization();
  });

  test("a short list at its start stays there when new rows measure taller", async function (assert) {
    const short = Array.from({ length: 4 }, (_, index) => ({
      id: `short-${index}`,
      text: `short ${index}`,
      sizeClass: "row--h0",
    }));
    const tall = Array.from({ length: 4 }, (_, index) => ({
      id: `tall-${index}`,
      text: `tall ${index}`,
      sizeClass: "row--h2",
    }));
    const items = tracked(short);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            overflow-y: auto;
          }
          .row--h0 {
            height: 40px;
          }
          .row--h2 {
            height: 90px;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimate}}
          @items={{items.value}}
          @key="id"
          as |item|
        >
          <div class="row {{item.sizeClass}}">{{item.text}}</div>
        </DVirtualList>
      </template>
    );
    await settledAfterFrame();

    items.value = tall;
    await settledAfterFrame();
    await settledAfterFrame();

    const list = find(".d-virtual-list");
    assert.true(
      list.scrollHeight > list.clientHeight,
      "the taller rows overflow the viewport"
    );
    assert.strictEqual(list.scrollTop, 0, "the list stays at its start");
  });

  test("measured rows grow the total beyond the estimated one", async function (assert) {
    const items = buildRows(COUNT);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 400px;
            overflow-y: auto;
          }
          .row--h0 {
            height: 40px;
          }
          .row--h1 {
            height: 65px;
          }
          .row--h2 {
            height: 90px;
          }
          .row--h3 {
            height: 115px;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimate}}
          @items={{items}}
          @key="id"
          as |item|
        >
          <div class="row {{item.sizeClass}}">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    const sizer = document.querySelector(".d-virtual-list__sizer");
    const total = parseFloat(sizer.style.height);

    assert.true(
      total > COUNT * ESTIMATE_PX,
      `the sizer total (${total}px) exceeds the all-estimates total (${
        COUNT * ESTIMATE_PX
      }px), so measured heights reached the engine`
    );
  });

  test("measured rows are stacked contiguously at their measured heights", async function (assert) {
    const items = buildRows(COUNT);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 400px;
            overflow-y: auto;
          }
          .row--h0 {
            height: 40px;
          }
          .row--h1 {
            height: 65px;
          }
          .row--h2 {
            height: 90px;
          }
          .row--h3 {
            height: 115px;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimate}}
          @items={{items}}
          @key="id"
          as |item|
        >
          <div class="row {{item.sizeClass}}">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    const rows = mountedRows();
    assert.true(rows.length > 1, "precondition: several rows are mounted");
    assert.strictEqual(
      getComputedStyle(rows[0]).position,
      "absolute",
      "precondition: rows sit at their virtual offset, not in normal flow"
    );

    // Contiguity, not merely non-overlap. Each row sits exactly where the
    // measured heights of its predecessors put it, so a height attributed to the
    // wrong row, or one uniform guess, shows up as a gap or an overlap.
    const misplaced = [];
    for (let i = 1; i < rows.length; i++) {
      const previous = rows[i - 1].getBoundingClientRect();
      const current = rows[i].getBoundingClientRect();
      const drift = current.top - previous.bottom;
      if (Math.abs(drift) > 1.5) {
        misplaced.push(
          `row ${rows[i].dataset.index} sits ${Math.round(drift)}px from the bottom of row ${rows[i - 1].dataset.index}`
        );
      }
    }

    assert.deepEqual(
      misplaced,
      [],
      "every mounted row starts where its predecessor ends"
    );
  });

  for (const [change, when] of [
    ["render", "on the list's first render"],
    ["replace", "when they replace the list's rows"],
  ]) {
    test(`rows taller than their estimate are measured at the width they keep, ${when}`, async function (assert) {
      // Rows sit at estimated offsets until they are measured. Taller ones stick out below a
      // list sized from those estimates, which would show a scrollbar while they are measured.
      // These rows grow when the list narrows, as wrapping text does next to a scrollbar.
      // Measured narrow, such rows can keep the list switching between two heights, so it
      // never settles: the time limit fails that quickly.
      assert.timeout(5000);
      const items = tracked(
        change === "render" ? buildRows(3) : [{ id: "first", text: "first" }]
      );
      const heights = [];
      const observer = new MutationObserver(() => {
        const sizer = find(".d-virtual-list__sizer");
        if (sizer?.style.height) {
          heights.push(sizer.style.height);
        }
      });
      const watch = () =>
        observer.observe(getRootElement(), {
          attributes: true,
          attributeFilter: ["style"],
          subtree: true,
        });

      try {
        if (change === "render") {
          watch();
        }
        await render(
          <template>
            {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
            <style>
              .test-panel {
                display: flex;
                flex-direction: column;
                width: 300px;
                max-height: 400px;
              }
              .test-panel .d-virtual-list {
                min-height: 40px;
                overflow-y: auto;
              }
              .test-panel .d-virtual-list::-webkit-scrollbar {
                width: 15px;
              }
              .d-virtual-list__sizer {
                container-type: inline-size;
              }
              .row {
                height: 60px;
              }
              @container (max-width: 299px) {
                .row {
                  height: 120px;
                }
              }
            </style>
            <div class="test-panel">
              <DVirtualList
                @estimateSize={{estimate}}
                @items={{items.value}}
                @key="id"
                as |item|
              >
                <div class="row">{{item.text}}</div>
              </DVirtualList>
            </div>
          </template>
        );
        if (change === "replace") {
          await settledAfterFrame();
          watch();
          items.value = buildRows(3);
        }
        await settledAfterFrame();
      } finally {
        observer.disconnect();
      }

      assert.strictEqual(
        heights.at(-1),
        "180px",
        "the list settles at the rows' full-width heights"
      );
      assert.deepEqual(
        heights.filter((height) => parseFloat(height) > 180),
        [],
        `the list never takes a height its rows lose (took ${heights.join(", ")})`
      );
      assert.strictEqual(
        getComputedStyle(find(".d-virtual-list__sizer")).overflow,
        "visible",
        "the rows are no longer clipped once measured"
      );
    });
  }

  test("rows that change element when the list changes keep their own heights", async function (assert) {
    // A plain row is exactly the estimate, so the list never records its size.
    // Rows switch between two elements, as rows with and without a second line
    // do, so a list change inserts new elements while the list still holds the
    // previous items.
    const plainEstimate = () => 38;
    const plain = (id) => ({ id, height: 38 });
    const tall = (id, height) => ({ id, height, tall: true });
    const items = tracked([
      tall("nt", 77),
      plain("am"),
      plain("ev"),
      tall("ed", 116),
    ]);
    const rowStyle = (height) => trustHTML(`height: ${height}px`);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 600px;
            overflow-y: auto;
          }
        </style>
        <DVirtualList
          @estimateSize={{plainEstimate}}
          @items={{items.value}}
          @key="id"
          @ownedRow={{true}}
          as |item row|
        >
          {{#if item.tall}}
            <div
              class="row --tall"
              style={{rowStyle item.height}}
              {{row.place row.start row.index}}
              {{row.measure}}
            >{{item.id}}</div>
          {{else}}
            <div
              class="row"
              style={{rowStyle item.height}}
              {{row.place row.start row.index}}
              {{row.measure}}
            >{{item.id}}</div>
          {{/if}}
        </DVirtualList>
      </template>
    );
    await settledAfterFrame();

    // The fixture is scaled, so read the offset each row is placed at.
    const offset = (element) =>
      Number(element.style.transform.match(/translateY\((-?[\d.]+)px\)/)[1]);
    const misplacedRows = () => {
      const rows = findAll(".row").sort((a, b) => offset(a) - offset(b));
      const misplaced = [];
      for (let i = 1; i < rows.length; i++) {
        const gap =
          offset(rows[i]) - offset(rows[i - 1]) - rows[i - 1].offsetHeight;
        if (Math.abs(gap) > 1) {
          misplaced.push(
            `${rows[i].textContent} sits ${gap}px from the end of ${rows[i - 1].textContent}`
          );
        }
      }
      return misplaced;
    };

    items.value = [plain("none"), tall("nt", 77), plain("am"), plain("ev")];
    await settled();
    assert.deepEqual(
      misplacedRows(),
      [],
      "once the list has placed the new rows, each starts where the row before it ends"
    );

    await settledAfterFrame();
    await settledAfterFrame();
    assert.deepEqual(
      misplacedRows(),
      [],
      "after the browser reports sizes, each row still starts where the row before it ends"
    );
  });

  test("estimateSize receives the item and its index together", async function (assert) {
    const items = buildRows(COUNT);
    const seenIndices = [];
    const mismatches = [];
    const recordingEstimate = (item, index) => {
      seenIndices.push(index);
      if (items[index] !== item) {
        mismatches.push(`index ${index} got ${item?.text ?? String(item)}`);
      }
      return ESTIMATE_PX;
    };

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 400px;
            overflow-y: auto;
          }
          .row--h0 {
            height: 40px;
          }
          .row--h1 {
            height: 65px;
          }
          .row--h2 {
            height: 90px;
          }
          .row--h3 {
            height: 115px;
          }
        </style>
        <DVirtualList
          @estimateSize={{recordingEstimate}}
          @items={{items}}
          @key="id"
          as |item|
        >
          <div class="row {{item.sizeClass}}">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    // Without this the test is vacuous: an implementation that ignores
    // `@estimateSize` entirely records no calls and so records no mismatches.
    assert.true(
      seenIndices.length > 0,
      "precondition: the estimate callback was actually consulted"
    );
    assert.deepEqual(
      mismatches,
      [],
      "every estimateSize call paired an item with its own index"
    );
  });
});

module(
  "Integration | ui-kit | DVirtualList | measurement after a resize",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      enableVirtualization();
    });

    hooks.afterEach(function () {
      disableVirtualization();
    });

    // Every row changing height at once shifts the window, which mounts new rows. When that
    // happens inside the browser's ResizeObserver delivery, the new rows' first notifications
    // cannot be delivered in the same frame and the browser raises a window error.
    test("resizing every measured row at once raises no ResizeObserver loop error", async function (assert) {
      const height = tracked(60);
      const rows = buildRows(COUNT);
      const rowStyle = (size) => trustHTML(`height: ${size}px`);
      await render(
        <template>
          {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
          <style>
            .d-virtual-list {
              height: 200px;
              overflow-y: auto;
            }
          </style>
          <DVirtualList
            @estimateSize={{estimate}}
            @items={{rows}}
            @key="id"
            as |item|
          >
            <div style={{rowStyle height.value}}>{{item.text}}</div>
          </DVirtualList>
        </template>
      );

      height.value = 80;
      // The browser reports the resize in the next frame; the deferred flush is then covered by
      // `settled()` through its waiter.
      await settledAfterFrame();

      assert
        .dom(".d-virtual-list__item[data-index='0']")
        .exists("the list is still rendered after the resize");
      // Compared through the placement rather than rects: the test container is scaled, so
      // rect distances are not layout pixels.
      assert.strictEqual(
        find(".d-virtual-list__item[data-index='1']").style.transform,
        "translateY(80px)",
        "rows are re-laid out at their measured height"
      );
    });
  }
);
