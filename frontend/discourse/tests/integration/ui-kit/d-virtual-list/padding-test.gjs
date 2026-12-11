import { tracked } from "@glimmer/tracking";
import { trustHTML } from "@ember/template";
import {
  find,
  focus,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import DVirtualList from "discourse/ui-kit/d-virtual-list";
import dRovingFocus from "discourse/ui-kit/modifiers/d-roving-focus";

const ROW_PX = 40;
const ROW_COUNT = 100;
const estimate = () => ROW_PX;

function buildRows(count) {
  return Array.from({ length: count }, (_, index) => ({
    id: index,
    text: `row ${index}`,
  }));
}

function scroller() {
  return find(".d-virtual-list");
}

function row(index) {
  return find(`.d-virtual-list__item[data-index='${index}']`);
}

/**
 * The test container is scaled with a transform. This converts rect distances back
 * to layout pixels, the unit of `scrollTop` and the token.
 */
function layoutScale() {
  return scroller().offsetHeight / scroller().getBoundingClientRect().height;
}

function gapAbove(element) {
  const top =
    element.getBoundingClientRect().top -
    scroller().getBoundingClientRect().top;
  return Math.round(top * layoutScale());
}

function gapBelow(element) {
  const bottom =
    scroller().getBoundingClientRect().bottom -
    element.getBoundingClientRect().bottom;
  return Math.round(bottom * layoutScale());
}

function maxScrollTop() {
  return scroller().scrollHeight - scroller().clientHeight;
}

async function scrollTo(top) {
  scroller().scrollTop = top;
  await triggerEvent(scroller(), "scroll");
}

/**
 * Renders an empty list whose scroller sets the token, so a test can check that
 * the empty block gets no gap.
 */
async function renderEmptyList() {
  await render(
    <template>
      {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
      <style>
        .d-virtual-list {
          height: 200px;
          --d-virtual-list-padding-block: 16px;
        }
      </style>
      <DVirtualList @estimateSize={{estimate}} @items={{(array)}}>
        <:empty>
          <p class="empty-message" style="margin: 0">Nothing here</p>
        </:empty>
      </DVirtualList>
    </template>
  );
}

/** Asserts that the sizer adds no gap around the empty block. */
function assertEmptyHasNoGap(assert) {
  const sizer = find(".d-virtual-list__sizer");
  assert.strictEqual(
    gapAbove(find(".empty-message")),
    0,
    "the empty block starts at the top edge"
  );
  assert.strictEqual(
    getComputedStyle(sizer).paddingBlockStart,
    "0px",
    "no gap above the empty block"
  );
  assert.strictEqual(
    getComputedStyle(sizer).paddingBlockEnd,
    "0px",
    "no gap below the empty block"
  );
}

/** Lets a ResizeObserver deliver, then lets the flush it causes settle. */
async function afterResizeDelivery() {
  await new Promise((resolve) =>
    requestAnimationFrame(() => requestAnimationFrame(resolve))
  );
  await settled();
}

module("Integration | ui-kit | DVirtualList | padding", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(() => enableVirtualization());
  hooks.afterEach(() => disableVirtualization());

  test("padding token: the list starts and ends that far from the scroller's edges", async function (assert) {
    const items = buildRows(ROW_COUNT);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            font-size: 16px;
            --d-virtual-list-padding-block: 1em;
          }
        </style>
        <DVirtualList @estimateSize={{estimate}} @items={{items}} as |item|>
          <div style="height: 40px">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    assert.strictEqual(
      gapAbove(row(0)),
      16,
      "the first row starts the token's computed length below the top edge"
    );
    assert.strictEqual(
      scroller().scrollHeight,
      ROW_COUNT * ROW_PX + 32,
      "the scroll height holds the gap at both ends"
    );

    await scrollTo(maxScrollTop());

    assert.strictEqual(
      gapBelow(row(ROW_COUNT - 1)),
      16,
      "the list ends the token's length above the bottom edge"
    );
  });

  test("padding token: scrollToEdge('start') returns to the gap above the first row", async function (assert) {
    const items = buildRows(ROW_COUNT);
    let api;
    const register = (value) => (api = value);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 16px;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimate}}
          @items={{items}}
          @onRegisterApi={{register}}
          as |item|
        >
          <div style="height: 40px">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    await scrollTo(maxScrollTop());
    api.scrollToEdge("start");
    await settled();

    assert.strictEqual(scroller().scrollTop, 0, "the scroller is at its top");
    assert.strictEqual(gapAbove(row(0)), 16, "the gap is visible again");
  });

  test("padding token: a pinned row sticks at the scroller's top edge once scrolled", async function (assert) {
    const items = buildRows(ROW_COUNT);
    let api;
    const register = (value) => (api = value);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 16px;
          }
          .d-virtual-list__item {
            background: white;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimate}}
          @items={{items}}
          @onRegisterApi={{register}}
          @stickyCount={{1}}
          as |item|
        >
          <div style="height: 40px">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    assert.strictEqual(
      gapAbove(row(0)),
      16,
      "at the top, the pinned row starts below the gap"
    );
    assert.strictEqual(
      gapAbove(row(1)),
      56,
      "the next row follows the pinned row without a gap of its own"
    );

    await scrollTo(400);

    assert.strictEqual(
      gapAbove(row(0)),
      0,
      "once scrolled, the pinned row sticks at the top edge"
    );
    assert.strictEqual(
      getComputedStyle(scroller()).scrollPaddingTop,
      "56px",
      "the keyboard reveal reserves the pinned row's height and the gap"
    );

    api.scrollToIndex(50, { align: "start" });
    await settled();

    assert.strictEqual(
      gapAbove(row(50)),
      56,
      "a revealed row lands the gap below the pinned row"
    );

    api.scrollToIndex(0);
    await settled();

    assert.strictEqual(
      gapAbove(row(0)),
      16,
      "revealing the pinned row shows the gap above it"
    );
  });

  test("padding token: scrollToIndex keeps the gap below the last rows", async function (assert) {
    const items = buildRows(ROW_COUNT);
    let api;
    const register = (value) => (api = value);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 16px;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimate}}
          @items={{items}}
          @onRegisterApi={{register}}
          as |item|
        >
          <div style="height: 40px">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    api.scrollToIndex(ROW_COUNT - 1);
    await settled();

    assert.strictEqual(
      scroller().scrollTop,
      maxScrollTop(),
      "revealing the last row reaches the end of the list"
    );
    assert.strictEqual(
      gapBelow(row(ROW_COUNT - 1)),
      16,
      "the gap stays below the last row"
    );

    await scrollTo(0);
    api.scrollToIndex(ROW_COUNT - 2, { align: "end" });
    await settled();

    assert.strictEqual(
      gapBelow(row(ROW_COUNT - 2)),
      16,
      "an end-aligned row keeps the same distance from the bottom edge"
    );
  });

  test("padding token: the keyboard cursor's reveal keeps the gap below the last row", async function (assert) {
    const items = buildRows(8);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 16px;
          }
        </style>
        <div
          aria-controls="padding-listbox"
          class="controller"
          role="combobox"
          tabindex="0"
        ></div>
        <div
          {{dRovingFocus
            focusStrategy="active-descendant"
            entryFocus="none"
            controllerElement=".controller"
            itemSelector="[role=option]"
            activeClass="--active"
          }}
        >
          <DVirtualList
            id="padding-listbox"
            @estimateSize={{estimate}}
            @itemRole="option"
            @items={{items}}
            @role="listbox"
            as |item|
          >
            <div style="height: 40px">{{item.text}}</div>
          </DVirtualList>
        </div>
      </template>
    );

    await focus(".controller");
    await triggerKeyEvent(".controller", "keydown", "ArrowDown");
    await triggerKeyEvent(".controller", "keydown", "End");

    assert.dom(row(7)).hasClass("--active", "the cursor is on the last row");
    assert.strictEqual(
      scroller().scrollTop,
      maxScrollTop(),
      "the reveal scrolls to the end of the list"
    );
    assert.strictEqual(
      gapBelow(row(7)),
      16,
      "the gap stays below the last row"
    );
  });

  test("padding token: scrollToIndex keeps the gap above the first rows", async function (assert) {
    const items = buildRows(ROW_COUNT);
    let api;
    const register = (value) => (api = value);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 16px;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimate}}
          @items={{items}}
          @onRegisterApi={{register}}
          as |item|
        >
          <div style="height: 40px">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    await scrollTo(2000);
    api.scrollToIndex(0);
    await settled();

    assert.strictEqual(
      scroller().scrollTop,
      0,
      "revealing the first row reaches the start"
    );
    assert.strictEqual(
      gapAbove(row(0)),
      16,
      "the gap stays above the first row"
    );

    await scrollTo(2000);
    api.scrollToIndex(20, { align: "start" });
    await settled();

    assert.strictEqual(
      gapAbove(row(20)),
      16,
      "a start-aligned row keeps the same distance from the top edge"
    );
  });

  test("padding token: an initial index of 0 opens with the gap above the first row", async function (assert) {
    const items = buildRows(ROW_COUNT);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 16px;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimate}}
          @initialIndex={{0}}
          @items={{items}}
          as |item|
        >
          <div style="height: 40px">{{item.text}}</div>
        </DVirtualList>
      </template>
    );
    await afterResizeDelivery();

    assert.strictEqual(scroller().scrollTop, 0, "the list opens at its start");
    assert.strictEqual(
      gapAbove(row(0)),
      16,
      "the gap shows above the first row"
    );
  });

  test("padding token: the keyboard cursor's reveal keeps the gap above the first row", async function (assert) {
    const items = buildRows(8);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 16px;
          }
        </style>
        <div
          aria-controls="padding-listbox"
          class="controller"
          role="combobox"
          tabindex="0"
        ></div>
        <div
          {{dRovingFocus
            focusStrategy="active-descendant"
            entryFocus="none"
            controllerElement=".controller"
            itemSelector="[role=option]"
            activeClass="--active"
          }}
        >
          <DVirtualList
            id="padding-listbox"
            @estimateSize={{estimate}}
            @itemRole="option"
            @items={{items}}
            @role="listbox"
            as |item|
          >
            <div style="height: 40px">{{item.text}}</div>
          </DVirtualList>
        </div>
      </template>
    );

    await focus(".controller");
    await triggerKeyEvent(".controller", "keydown", "ArrowDown");
    await triggerKeyEvent(".controller", "keydown", "End");
    await triggerKeyEvent(".controller", "keydown", "Home");

    assert.dom(row(0)).hasClass("--active", "the cursor is on the first row");
    assert.strictEqual(
      scroller().scrollTop,
      0,
      "the reveal scrolls to the start"
    );
    assert.strictEqual(
      gapAbove(row(0)),
      16,
      "the gap stays above the first row"
    );
  });

  test("padding token: stylesheet padding never reaches the scroller", async function (assert) {
    const items = buildRows(ROW_COUNT);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            padding-block: 30px !important;
          }
        </style>
        <DVirtualList @estimateSize={{estimate}} @items={{items}} as |item|>
          <div style="height: 40px">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    const computed = getComputedStyle(scroller());
    assert.strictEqual(computed.paddingTop, "0px", "no padding at the top");
    assert.strictEqual(
      computed.paddingBottom,
      "0px",
      "no padding at the bottom"
    );
    assert.strictEqual(gapAbove(row(0)), 0, "the first row starts at the edge");
    assert.strictEqual(
      scroller().scrollHeight,
      ROW_COUNT * ROW_PX,
      "the scroll height is the rows alone"
    );
  });

  test("padding token: without the token, the scroller's own scroll-padding-bottom applies", async function (assert) {
    const items = buildRows(ROW_COUNT);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            scroll-padding-bottom: 24px;
          }
        </style>
        <DVirtualList @estimateSize={{estimate}} @items={{items}} as |item|>
          <div style="height: 40px">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    assert.strictEqual(
      scroller().style.scrollPaddingBottom,
      "",
      "nothing is written inline"
    );
    assert.strictEqual(
      getComputedStyle(scroller()).scrollPaddingBottom,
      "24px",
      "the stylesheet's value applies"
    );
  });

  test("padding token: a token that changes with the scroller's size is picked up", async function (assert) {
    const items = buildRows(ROW_COUNT);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .padding-host {
            container-type: inline-size;
            width: 300px;
          }
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 8px;
          }
          @container (min-width: 400px) {
            .d-virtual-list {
              --d-virtual-list-padding-block: 24px;
            }
          }
        </style>
        <div class="padding-host">
          <DVirtualList @estimateSize={{estimate}} @items={{items}} as |item|>
            <div style="height: 40px">{{item.text}}</div>
          </DVirtualList>
        </div>
      </template>
    );

    assert.strictEqual(gapAbove(row(0)), 8, "the narrow value applies first");

    find(".padding-host").style.width = "500px";
    await afterResizeDelivery();

    assert.strictEqual(
      gapAbove(row(0)),
      24,
      "the first row moves to the wide value"
    );
    assert.strictEqual(
      scroller().scrollHeight,
      ROW_COUNT * ROW_PX + 48,
      "the scroll height follows at both ends"
    );
    assert.strictEqual(
      getComputedStyle(scroller()).scrollPaddingBottom,
      "24px",
      "the keyboard reveal follows the new value"
    );
  });

  test("padding token: an empty list gets no gap", async function (assert) {
    await renderEmptyList();

    assertEmptyHasNoGap(assert);
  });

  test("padding token: a bottom-anchored list at its end stays there when the token changes", async function (assert) {
    const items = tracked(buildRows(ROW_COUNT));

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .padding-host {
            container-type: inline-size;
            width: 300px;
          }
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 8px;
          }
          @container (min-width: 400px) {
            .d-virtual-list {
              --d-virtual-list-padding-block: 24px;
            }
          }
        </style>
        <div class="padding-host">
          <DVirtualList
            @anchor="bottom"
            @estimateSize={{estimate}}
            @items={{items.value}}
            @key="id"
            as |item|
          >
            <div style="height: 40px">{{item.text}}</div>
          </DVirtualList>
        </div>
      </template>
    );
    await afterResizeDelivery();

    assert.strictEqual(
      scroller().scrollTop,
      maxScrollTop(),
      "precondition: the list rests at the end"
    );

    find(".padding-host").style.width = "500px";
    await afterResizeDelivery();

    assert.strictEqual(
      getComputedStyle(scroller()).scrollPaddingBottom,
      "24px",
      "precondition: the new token applies"
    );
    assert.strictEqual(
      scroller().scrollTop,
      maxScrollTop(),
      "the list still rests at the end"
    );

    items.value = [
      ...items.value,
      ...buildRows(ROW_COUNT + 1).slice(ROW_COUNT),
    ];
    await afterResizeDelivery();
    await afterResizeDelivery();

    assert.strictEqual(
      gapBelow(row(ROW_COUNT)),
      24,
      "the list follows the appended row"
    );
  });

  test("padding token: a list at its end stays there when the token changes as the viewport shrinks", async function (assert) {
    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .padding-host {
            container-type: inline-size;
            width: 300px;
          }
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 8px;
          }
          @container (min-width: 400px) {
            .d-virtual-list {
              height: 180px;
              --d-virtual-list-padding-block: 24px;
            }
          }
        </style>
        <div class="padding-host">
          <DVirtualList
            @anchor="bottom"
            @estimateSize={{estimate}}
            @items={{buildRows ROW_COUNT}}
            @key="id"
            as |item|
          >
            <div style="height: 40px">{{item.text}}</div>
          </DVirtualList>
        </div>
      </template>
    );
    await afterResizeDelivery();

    assert.strictEqual(
      scroller().scrollTop,
      maxScrollTop(),
      "precondition: the list rests at the end"
    );

    find(".padding-host").style.width = "500px";
    await afterResizeDelivery();

    assert.strictEqual(
      scroller().clientHeight,
      180,
      "precondition: the viewport shrank"
    );
    assert.strictEqual(
      maxScrollTop() - scroller().scrollTop,
      0,
      "the list still rests at the end"
    );
  });

  test("padding token: a list at its end stays there when the token changes as the viewport grows", async function (assert) {
    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .padding-host {
            container-type: inline-size;
            width: 300px;
          }
          .d-virtual-list {
            height: 180px;
            --d-virtual-list-padding-block: 8px;
          }
          @container (min-width: 400px) {
            .d-virtual-list {
              height: 200px;
              --d-virtual-list-padding-block: 24px;
            }
          }
        </style>
        <div class="padding-host">
          <DVirtualList
            @anchor="bottom"
            @estimateSize={{estimate}}
            @items={{buildRows ROW_COUNT}}
            @key="id"
            as |item|
          >
            <div style="height: 40px">{{item.text}}</div>
          </DVirtualList>
        </div>
      </template>
    );
    await afterResizeDelivery();

    assert.strictEqual(
      scroller().scrollTop,
      maxScrollTop(),
      "precondition: the list rests at the end"
    );

    find(".padding-host").style.width = "500px";
    await afterResizeDelivery();

    assert.strictEqual(
      scroller().clientHeight,
      200,
      "precondition: the viewport grew"
    );
    assert.strictEqual(
      maxScrollTop() - scroller().scrollTop,
      0,
      "the list still rests at the end"
    );
  });

  test("padding token: a short list stays at its start when the token grows", async function (assert) {
    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .padding-host {
            container-type: inline-size;
            width: 300px;
          }
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 8px;
          }
          @container (min-width: 400px) {
            .d-virtual-list {
              --d-virtual-list-padding-block: 32px;
            }
          }
        </style>
        <div class="padding-host">
          <DVirtualList
            @estimateSize={{estimate}}
            @items={{buildRows 4}}
            as |item|
          >
            <div style="height: 40px">{{item.text}}</div>
          </DVirtualList>
        </div>
      </template>
    );
    await afterResizeDelivery();

    find(".padding-host").style.width = "500px";
    await afterResizeDelivery();

    assert.strictEqual(
      maxScrollTop(),
      24,
      "precondition: the bigger gap makes the list overflow"
    );
    assert.strictEqual(scroller().scrollTop, 0, "the list stays at its start");
    assert.strictEqual(gapAbove(row(0)), 32, "the whole new gap shows above");
  });

  test("padding token: a token set through the list's own class applies", async function (assert) {
    const items = buildRows(ROW_COUNT);
    let api;
    const register = (value) => (api = value);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
          }
          .padded-list {
            --d-virtual-list-padding-block: 16px;
          }
        </style>
        <DVirtualList
          class="padded-list"
          @estimateSize={{estimate}}
          @items={{items}}
          @onRegisterApi={{register}}
          as |item|
        >
          <div style="height: 40px">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    assert.strictEqual(
      gapAbove(row(0)),
      16,
      "the gap shows above the first row"
    );

    api.scrollToEdge("end");
    await settled();

    assert.strictEqual(
      scroller().scrollHeight,
      ROW_COUNT * ROW_PX + 32,
      "the scroll height counts both gaps"
    );
    assert.strictEqual(
      gapBelow(row(ROW_COUNT - 1)),
      16,
      "the gap shows below the last row"
    );
  });

  test("padding token: a pinned row stays at the top edge at the end of a short viewport", async function (assert) {
    const items = buildRows(20);
    const estimateTall = (item, index) => (index === 0 ? 48 : 20);
    let api;
    const register = (value) => (api = value);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 60px;
            --d-virtual-list-padding-block: 24px;
          }
          .d-virtual-list__item {
            background: white;
          }
          .short-row {
            height: 20px;
          }
          .d-virtual-list__item[data-index="0"] .short-row {
            height: 48px;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimateTall}}
          @items={{items}}
          @onRegisterApi={{register}}
          @stickyCount={{1}}
          as |item|
        >
          <div class="short-row">{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    api.scrollToEdge("end");
    await settled();

    assert.strictEqual(
      scroller().scrollTop,
      maxScrollTop(),
      "precondition: at the end"
    );
    assert.strictEqual(
      gapAbove(row(0)),
      0,
      "the pinned row stays at the top edge"
    );
  });

  test("padding token: a list scrolled up stays put when the token changes", async function (assert) {
    const items = buildRows(ROW_COUNT);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .padding-host {
            container-type: inline-size;
            width: 300px;
          }
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 8px;
          }
          @container (min-width: 400px) {
            .d-virtual-list {
              --d-virtual-list-padding-block: 24px;
            }
          }
        </style>
        <div class="padding-host">
          <DVirtualList
            @anchor="bottom"
            @estimateSize={{estimate}}
            @items={{items}}
            @key="id"
            as |item|
          >
            <div style="height: 40px">{{item.text}}</div>
          </DVirtualList>
        </div>
      </template>
    );
    await afterResizeDelivery();
    await scrollTo(1000);
    await afterResizeDelivery();

    find(".padding-host").style.width = "500px";
    await afterResizeDelivery();

    assert.strictEqual(
      getComputedStyle(scroller()).scrollPaddingBottom,
      "24px",
      "precondition: the new token applies"
    );
    assert.strictEqual(
      scroller().scrollTop,
      1000,
      "the reader is not moved to the end"
    );
  });

  test("padding token: a token changed without a resize leaves the layout as the engine sees it", async function (assert) {
    const items = buildRows(2);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 40px;
          }
          .padding-host--padded {
            --d-virtual-list-padding-block: 64px;
          }
        </style>
        <div class="padding-host">
          <DVirtualList @estimateSize={{estimate}} @items={{items}} as |item|>
            <div style="height: 24px">{{item.text}}</div>
          </DVirtualList>
        </div>
      </template>
    );
    await afterResizeDelivery();

    // A class change on an ancestor sets the token without resizing the scroller,
    // so the engine keeps the gap it last read, which is none.
    find(".padding-host").classList.add("padding-host--padded");
    await afterResizeDelivery();

    assert.strictEqual(
      scroller().scrollHeight,
      48,
      "the scroll height is the engine's total"
    );

    await scrollTo(maxScrollTop());

    assert.strictEqual(
      gapBelow(row(1)),
      0,
      "scrolling to the bottom shows the last row at the edge"
    );
  });

  test("padding token: a list at its start stays there when the token and the viewport grow past its rows", async function (assert) {
    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .padding-host {
            container-type: inline-size;
            width: 300px;
          }
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 8px;
          }
          @container (min-width: 400px) {
            .d-virtual-list {
              height: 420px;
              --d-virtual-list-padding-block: 40px;
            }
          }
        </style>
        <div class="padding-host">
          <DVirtualList
            @estimateSize={{estimate}}
            @items={{buildRows 10}}
            @key="id"
            as |item|
          >
            <div style="height: 40px">{{item.text}}</div>
          </DVirtualList>
        </div>
      </template>
    );
    await afterResizeDelivery();

    assert.strictEqual(scroller().scrollTop, 0, "precondition: at the start");

    find(".padding-host").style.width = "500px";
    await afterResizeDelivery();

    assert.strictEqual(
      scroller().clientHeight,
      420,
      "precondition: the viewport grew"
    );
    assert.strictEqual(maxScrollTop(), 60, "precondition: the list overflows");
    assert.strictEqual(scroller().scrollTop, 0, "the list stays at its start");
  });

  test("padding token: scrollToIndex shows a row that does not fit between the gaps from its start", async function (assert) {
    const items = buildRows(20).map((item) => ({
      ...item,
      height: item.id === 5 ? 96 : 40,
    }));
    let api;
    const register = (value) => (api = value);
    const rowStyle = (item) => trustHTML(`height: ${item.height}px`);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 100px;
            --d-virtual-list-padding-block: 24px;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimate}}
          @items={{items}}
          @key="id"
          @onRegisterApi={{register}}
          as |item|
        >
          <div style={{rowStyle item}}>{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    api.scrollToIndex(5);
    await afterResizeDelivery();

    assert.strictEqual(
      gapAbove(row(5)),
      24,
      "the row starts one gap below the top edge"
    );

    await scrollTo(0);
    api.scrollToIndex(5, { align: "end" });
    await afterResizeDelivery();

    assert.strictEqual(
      gapBelow(row(5)),
      24,
      "an explicit end alignment is kept"
    );
  });

  test("padding token: scrollToIndex shows a row taller than the viewport from its start once measured", async function (assert) {
    const items = buildRows(60).map((item) => ({
      ...item,
      height: item.id === 40 ? 160 : 40,
    }));
    let api;
    const register = (value) => (api = value);
    const rowStyle = (item) => trustHTML(`height: ${item.height}px`);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 100px;
            --d-virtual-list-padding-block: 24px;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimate}}
          @items={{items}}
          @key="id"
          @onRegisterApi={{register}}
          as |item|
        >
          <div style={{rowStyle item}}>{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    assert.dom(row(40)).doesNotExist("precondition: the row is not measured");

    api.scrollToIndex(40);
    await afterResizeDelivery();

    assert.strictEqual(
      gapAbove(row(40)),
      24,
      "the row starts one gap below the top edge"
    );
  });

  test("padding token: scrollToEdge('end') after revealing a tall last row reaches the end", async function (assert) {
    const items = buildRows(20).map((item) => ({
      ...item,
      height: item.id === 19 ? 160 : 40,
    }));
    let api;
    const register = (value) => (api = value);
    const rowStyle = (item) => trustHTML(`height: ${item.height}px`);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 100px;
            --d-virtual-list-padding-block: 24px;
          }
        </style>
        <DVirtualList
          @estimateSize={{estimate}}
          @items={{items}}
          @key="id"
          @onRegisterApi={{register}}
          as |item|
        >
          <div style={{rowStyle item}}>{{item.text}}</div>
        </DVirtualList>
      </template>
    );

    api.scrollToIndex(19);
    await afterResizeDelivery();

    assert.strictEqual(
      gapAbove(row(19)),
      24,
      "precondition: the reveal shows the row's start"
    );

    api.scrollToEdge("end");
    await afterResizeDelivery();

    assert.strictEqual(
      scroller().scrollTop,
      maxScrollTop(),
      "the list reaches its end"
    );
  });

  test("padding token: the keyboard cursor's reveal shows a row taller than the viewport from its start", async function (assert) {
    const items = buildRows(8).map((item) => ({
      ...item,
      height: item.id === 3 ? 240 : 40,
    }));
    const rowStyle = (item) => trustHTML(`height: ${item.height}px`);

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 16px;
          }
        </style>
        <div
          aria-controls="padding-listbox"
          class="controller"
          role="combobox"
          tabindex="0"
        ></div>
        <div
          {{dRovingFocus
            focusStrategy="active-descendant"
            entryFocus="none"
            controllerElement=".controller"
            itemSelector="[role=option]"
            activeClass="--active"
          }}
        >
          <DVirtualList
            id="padding-listbox"
            @estimateSize={{estimate}}
            @itemRole="option"
            @items={{items}}
            @key="id"
            @role="listbox"
            as |item|
          >
            <div style={{rowStyle item}}>{{item.text}}</div>
          </DVirtualList>
        </div>
      </template>
    );

    await focus(".controller");
    for (let step = 0; step < 4; step++) {
      await triggerKeyEvent(".controller", "keydown", "ArrowDown");
    }

    assert.dom(row(3)).hasClass("--active", "the cursor is on the tall row");
    assert.strictEqual(
      gapAbove(row(3)),
      16,
      "the row starts one gap below the top edge"
    );
  });

  test("padding token: a last row growing at the end keeps the gap below it", async function (assert) {
    const items = buildRows(ROW_COUNT);
    const lastHeight = tracked(ROW_PX);
    const rowStyle = (item) =>
      trustHTML(
        `height: ${item.id === ROW_COUNT - 1 ? lastHeight.value : ROW_PX}px`
      );

    await render(
      <template>
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .d-virtual-list {
            height: 200px;
            --d-virtual-list-padding-block: 16px;
          }
        </style>
        <DVirtualList @estimateSize={{estimate}} @items={{items}} as |item|>
          <div style={{rowStyle item}}>{{item.text}}</div>
        </DVirtualList>
      </template>
    );
    await scrollTo(maxScrollTop());
    await afterResizeDelivery();

    lastHeight.value = ROW_PX + 8;
    await afterResizeDelivery();
    await afterResizeDelivery();

    assert.strictEqual(
      gapBelow(row(ROW_COUNT - 1)),
      16,
      "the gap stays below the grown row"
    );
  });
});

module(
  "Integration | ui-kit | DVirtualList | padding (render-all)",
  function (hooks) {
    setupRenderingTest(hooks);

    test("padding token: the list starts and ends that far from the scroller's edges", async function (assert) {
      const items = buildRows(20);

      await render(
        <template>
          {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
          <style>
            .d-virtual-list {
              height: 200px;
              font-size: 16px;
              --d-virtual-list-padding-block: 1em;
            }
          </style>
          <DVirtualList @estimateSize={{estimate}} @items={{items}} as |item|>
            <div style="height: 40px">{{item.text}}</div>
          </DVirtualList>
        </template>
      );

      assert.strictEqual(
        gapAbove(row(0)),
        16,
        "the first row starts the token's length below the top edge"
      );
      assert.strictEqual(
        scroller().scrollHeight,
        20 * ROW_PX + 32,
        "the scroll height holds the gap at both ends"
      );

      await scrollTo(maxScrollTop());

      assert.strictEqual(
        gapBelow(row(19)),
        16,
        "the list ends the token's length above the bottom edge"
      );
    });

    test("padding token: an empty list gets no gap", async function (assert) {
      await renderEmptyList();

      assertEmptyHasNoGap(assert);
    });
  }
);
