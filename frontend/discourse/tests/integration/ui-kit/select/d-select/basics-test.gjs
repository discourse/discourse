import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { trustHTML } from "@ember/template";
import {
  click,
  fillIn,
  find,
  findAll,
  focus,
  render,
  settled,
  setupOnerror,
  triggerKeyEvent,
  waitFor,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DMenu from "discourse/float-kit/components/d-menu";
import { forceMobile } from "discourse/lib/mobile";
import { resettableTracked } from "discourse/lib/tracked-tools";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { settledAfterFrame } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  ITEMS,
  optionWithText,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import {
  controlledEngine,
  extendSelects,
} from "discourse/tests/helpers/ui-kit/select/select-extension-helpers";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import SelectOptionContent from "discourse/ui-kit/select/-internals/parts/select-option-content";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { renderSelectText } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/** Spies on the a11y service's `announce` for the rest of the test. */
function spyAnnounce(context) {
  return sinon.spy(getOwner(context).lookup("service:a11y"), "announce");
}
module("Integration | ui-kit | select | DSelect | layout", function (hooks) {
  setupRenderingTest(hooks);

  test("trigger frame preserves the DOM structure across variants", async function (assert) {
    await render(
      <template>
        <DSelect class="frame-typeahead" @options={{ITEMS}} @value={{1}} />
        <DSelect
          class="frame-multi"
          @multiple={{true}}
          @options={{ITEMS}}
          @value={{array 1 2}}
        />
        <DSelect
          class="frame-button"
          @options={{ITEMS}}
          @value={{1}}
          @variant="button"
        />
        <DSelect
          class="frame-static"
          @options={{ITEMS}}
          @value={{1}}
          @variant="static"
        />
      </template>
    );

    const variants = [
      ["typeahead", ".frame-typeahead", ".d-select__input"],
      ["multi", ".frame-multi", ".d-select__chips"],
      ["button", ".frame-button", ".d-select__value"],
      ["static", ".frame-static", ".d-select__value"],
    ];

    for (const [name, triggerSelector, middleSelector] of variants) {
      const trigger = find(triggerSelector);
      const caret = find(`${triggerSelector} .d-select__caret`);

      assert
        .dom(`${triggerSelector} .d-select__caret`)
        .exists({ count: 1 }, `${name} renders exactly one caret`);
      assert.strictEqual(
        trigger.lastElementChild,
        caret,
        `${name} renders the caret as the trigger's last element child`
      );
      assert
        .dom(`${triggerSelector} > ${middleSelector}`)
        .exists(
          { count: 1 },
          `${name} keeps its variant middle as a direct trigger child`
        );
    }
  });

  test("empty variants use the same field height", async function (assert) {
    await render(
      <template>
        <DSelect class="layout-typeahead" @options={{ITEMS}} />
        <DSelect class="layout-button" @options={{ITEMS}} @variant="button" />
        <DSelect class="layout-static" @options={{ITEMS}} @variant="static" />
        <DSelect class="layout-multi" @multiple={{true}} @options={{ITEMS}} />
      </template>
    );

    const heights = [
      ".layout-typeahead.d-select__trigger",
      ".layout-button.d-select__trigger",
      ".layout-static.d-select__trigger",
      ".layout-multi.d-select__trigger",
    ].map((selector) => find(selector).getBoundingClientRect().height);

    assert.deepEqual(
      heights,
      Array(heights.length).fill(heights[0]),
      "every empty variant uses the typeahead field height"
    );

    const insets = [
      [".layout-typeahead.d-select__trigger", ".d-select__input"],
      [".layout-button.d-select__trigger", ".d-select__placeholder"],
      [".layout-static.d-select__trigger", ".d-select__placeholder"],
      [".layout-multi.d-select__trigger", ".d-select__input"],
    ].map(([triggerSelector, contentSelector]) => {
      const trigger = find(triggerSelector);
      const content = trigger.querySelector(contentSelector);
      return (
        content.getBoundingClientRect().left -
        trigger.getBoundingClientRect().left
      );
    });

    assert.deepEqual(
      insets,
      Array(insets.length).fill(insets[0]),
      "every empty variant uses the typeahead field inset"
    );

    const typeaheadInput = find(
      ".layout-typeahead.d-select__trigger .d-select__input"
    );
    const colors = [
      getComputedStyle(typeaheadInput, "::placeholder").color,
      getComputedStyle(
        find(".layout-button.d-select__trigger .d-select__placeholder")
      ).color,
      getComputedStyle(
        find(".layout-static.d-select__trigger .d-select__placeholder")
      ).color,
      getComputedStyle(
        find(".layout-multi.d-select__trigger .d-select__input"),
        "::placeholder"
      ).color,
    ];

    assert.deepEqual(
      colors,
      Array(colors.length).fill(colors[0]),
      "every empty variant uses the typeahead placeholder color"
    );
  });

  module("popup width", function (nestedHooks) {
    nestedHooks.beforeEach(() => enableVirtualization());
    nestedHooks.afterEach(() => disableVirtualization());

    const SHORT = [
      { id: 1, name: "Apple" },
      { id: 2, name: "Banana" },
    ];
    const LONG = { id: 3, name: "Mediterranean fig and pomegranate jam" };
    const HUGE = {
      id: 4,
      name: "A very long option name that keeps going well past any width a dropdown should take",
    };
    const contentWidth = () => find(".d-select__content").offsetWidth;
    const rowHeight = (id) =>
      find(`.d-select__content [data-value='${id}']`).offsetHeight;

    async function openAt(width, options, extra = {}) {
      const style = trustHTML(`width: ${width};`);
      await render(
        <template>
          <div style={{style}}>
            <DSelect
              @descriptionField={{extra.descriptionField}}
              @options={{options}}
            />
          </div>
        </template>
      );
      await click(".d-select__trigger");
      await settledAfterFrame();
      return find(".d-select__trigger").offsetWidth;
    }

    test("it is never narrower than the trigger, even past the ceiling", async function (assert) {
      // 500px is wider than the 400px ceiling.
      for (const width of ["24rem", "500px"]) {
        const trigger = await openAt(width, SHORT);
        assert.strictEqual(
          contentWidth(),
          trigger,
          `${width}: short options keep the trigger's width`
        );
      }
    });

    test("it grows to its widest row, up to the ceiling", async function (assert) {
      const trigger = await openAt("14em", [...SHORT, LONG]);
      assert.true(
        contentWidth() > trigger,
        `a wide row widens the popup (${contentWidth()}px, trigger ${trigger}px)`
      );
      assert.strictEqual(
        rowHeight(LONG.id),
        rowHeight(1),
        "the wide row fits on one line"
      );

      await openAt("14em", [...SHORT, HUGE]);
      assert.strictEqual(contentWidth(), 400, "it stops at the ceiling");
      assert.true(
        rowHeight(HUGE.id) > rowHeight(1),
        "past the ceiling the label wraps"
      );
    });

    // The browser raises a window error, which fails the run, when the popup is observed while it
    // takes the trigger's new width inside a ResizeObserver delivery.
    test("a trigger that widens while open raises no ResizeObserver loop error", async function (assert) {
      // Deeper in the page than the popup, as in a form.
      await render(
        <template>
          <div class="grows" style="width: 14em">
            <div><div><div><div><div><div>
                        <DSelect @options={{SHORT}} />
                      </div></div></div></div></div></div>
          </div>
        </template>
      );
      await click(".d-select__trigger");
      await settledAfterFrame();

      find(".grows").style.width = "20em";
      await settledAfterFrame();
      assert.strictEqual(
        contentWidth(),
        find(".d-select__trigger").offsetWidth,
        "the popup follows the trigger"
      );
    });

    test("a window that narrows while open keeps the panel and its rows inside the popup", async function (assert) {
      await openAt("14em", [...SHORT, HUGE]);
      assert.strictEqual(contentWidth(), 400, "precondition: at the ceiling");

      // The window can't be resized here, so the variable stands in for its lower ceiling.
      document.documentElement.style.setProperty(
        "--d-select-menu-max-width",
        "250px"
      );
      try {
        window.dispatchEvent(new Event("resize"));
        await settledAfterFrame();
        const content = find(".d-select__content");
        const panel = find(".d-select__content .d-select__panel");
        const row = find(`.d-select__content [data-value='${HUGE.id}']`);
        assert.strictEqual(content.offsetWidth, 250, "the popup follows it");
        assert.true(
          panel.offsetWidth <= content.clientWidth,
          `the panel fits inside it (${panel.offsetWidth}px in ${content.clientWidth}px)`
        );
        assert.true(
          row.getBoundingClientRect().right <=
            content.getBoundingClientRect().right,
          "so does the widest row"
        );
      } finally {
        document.documentElement.style.removeProperty(
          "--d-select-menu-max-width"
        );
      }
    });

    test("a row just past the ceiling is capped to the popup's width", async function (assert) {
      const open = async (width) => {
        const style = trustHTML(`display: inline-block; width: ${width}px`);
        await render(
          <template>
            <div style="width: 14em">
              <DSelect @options={{SHORT}}>
                <:option as |record|>
                  <span style={{style}}>{{record.name}}</span>
                </:option>
              </DSelect>
            </div>
          </template>
        );
        await click(".d-select__trigger");
        await settledAfterFrame();
      };
      // Counts scrolled and clipped content alike: the list hides sideways overflow.
      const tooWide = () =>
        [find(".d-select__content"), ...findAll(".d-select__content *")].some(
          (element) => element.scrollWidth > element.clientWidth
        );

      await open(300);
      // The content width that brings the popup to its 400px ceiling.
      const edge =
        400 -
        (find(".d-select__content").offsetWidth -
          find(".d-select__option span[style]").offsetWidth);
      const overflowing = tooWide() ? [300] : [];
      for (let width = edge - 1; width <= edge + 1; width++) {
        await open(width);
        if (tooWide()) {
          overflowing.push(width);
        }
      }
      assert.deepEqual(overflowing, [], "no row is wider than the popup");
    });

    test("rows wrap at their final width from the first frame", async function (assert) {
      const widths = [];
      const watcher = new MutationObserver((records) => {
        for (const record of records) {
          for (const node of record.addedNodes) {
            if (node.matches?.(".d-select__content .d-select__option")) {
              widths.push(node.offsetWidth);
            }
          }
        }
      });
      watcher.observe(document.body, { childList: true, subtree: true });
      try {
        await openAt("14em", [...SHORT, HUGE]);
      } finally {
        watcher.disconnect();
      }

      const room = find(".d-virtual-list__sizer").clientWidth;
      assert.true(
        widths.length > 0,
        "the rows were seen as they were inserted"
      );
      assert.true(
        Math.max(...widths) <= room,
        `no row was wider than the ${room}px it ends with (${Math.max(...widths)}px)`
      );
    });

    test("a list that doesn't scroll leaves no room for a scrollbar", async function (assert) {
      await openAt("14em", SHORT);

      const list = find(".d-select__content .d-virtual-list");
      const row = find(".d-select__content .d-select__option");
      assert.strictEqual(
        row.offsetWidth,
        list.offsetWidth,
        "the row reaches the list's edge"
      );
    });

    test("a floor wider than the ceiling stays inside the popup", async function (assert) {
      await render(
        <template>
          {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
          <style>
            .wide-floor {
              --d-select-menu-min-width: 30em;
            }
          </style>
          <div style="width: 14em">
            <DSelect @contentClass="wide-floor" @options={{SHORT}} />
          </div>
        </template>
      );
      await click(".d-select__trigger");
      await settledAfterFrame();

      assert.true(
        find(".d-select__panel").offsetWidth <=
          find(".fk-d-menu__inner-content").clientWidth,
        "the panel fits the popup"
      );
    });

    test("it keeps its width while filtering and when reopened", async function (assert) {
      const trigger = await openAt("14em", [...SHORT, LONG]);
      const widened = contentWidth();
      assert.true(widened > trigger, "the wide row widened it");

      await fillIn("[role='combobox']", "App");
      await settledAfterFrame();
      assert.strictEqual(
        contentWidth(),
        widened,
        "filtering does not shrink it"
      );

      await dSelect().close();
      await click(".d-select__trigger");
      assert.strictEqual(contentWidth(), widened, "reopening keeps the width");
    });

    test("a description widens it like a name, up to the ceiling", async function (assert) {
      const fig = { id: 5, name: "Fig" };
      const trigger = await openAt("14em", [...SHORT, fig]);
      assert.strictEqual(contentWidth(), trigger, "short names keep the floor");

      const described = [
        ...SHORT,
        {
          ...fig,
          description:
            "A soft and sweet fruit that grows in warm places and keeps for a long time once dried",
        },
      ];
      await openAt("14em", described, { descriptionField: "description" });
      assert.strictEqual(contentWidth(), 400, "the description widens it");
    });

    test("a block outside the options widens it too, and hiding the block keeps the width", async function (assert) {
      await render(
        <template>
          <div style="width: 14em">
            <DSelect @options={{SHORT}}>
              <:footer as |state|>
                {{#unless state.appliedFilter}}
                  Showing the first fruit only. Keep typing to narrow them down.
                {{/unless}}
              </:footer>
            </DSelect>
          </div>
        </template>
      );
      await click(".d-select__trigger");
      await settledAfterFrame();
      const trigger = find(".d-select__trigger").offsetWidth;
      const widened = contentWidth();
      assert.true(
        widened > trigger,
        `the footer widens it (${widened}px, trigger ${trigger}px)`
      );

      await fillIn("[role='combobox']", "A");
      await settledAfterFrame();
      assert.strictEqual(contentWidth(), widened, "hiding the footer keeps it");
    });
  });
});
module(
  "Integration | ui-kit | select | DSelect | id references",
  function (hooks) {
    setupRenderingTest(hooks);

    /** Every id an ARIA reference or label names that no element in the test root has. */
    function danglingReferences() {
      const root = document.querySelector("#ember-testing");
      const attributes = [
        "aria-activedescendant",
        "aria-controls",
        "aria-describedby",
        "aria-labelledby",
        "aria-owns",
        "for",
      ];
      const dangling = [];
      for (const attribute of attributes) {
        for (const element of root.querySelectorAll(`[${attribute}]`)) {
          for (const id of element.getAttribute(attribute).split(/\s+/)) {
            if (id && !document.getElementById(id)) {
              dangling.push(`${attribute}="${id}"`);
            }
          }
        }
      }
      return dangling;
    }

    const HOSTS = [
      { name: "typeahead", variant: "typeahead", multiple: false },
      { name: "multi typeahead", variant: "typeahead", multiple: true },
      { name: "button", variant: "button", multiple: false },
      { name: "multi button", variant: "button", multiple: true },
      { name: "static", variant: "static", multiple: false },
    ];

    const OPTION_SETS = [
      ["no options", []],
      ["with options", [{ id: 1, name: "Apple" }]],
    ];

    test("every id reference resolves in each DSelect variant", async function (assert) {
      for (const { name, variant, multiple } of HOSTS) {
        for (const [optionsName, options] of OPTION_SETS) {
          const label = `${name}, ${optionsName}`;
          await render(
            <template>
              <DSelect
                @multiple={{multiple}}
                @options={{options}}
                @texts={{hash ariaLabel="Fruit"}}
                @variant={{variant}}
              />
            </template>
          );
          assert.deepEqual(danglingReferences(), [], `${label}: closed`);

          await dSelect().open();
          assert.deepEqual(danglingReferences(), [], `${label}: open`);
          await dSelect().close();
        }
      }
    });

    test("every id reference resolves in DSelectList", async function (assert) {
      for (const multiple of [false, true]) {
        for (const [optionsName, options] of OPTION_SETS) {
          const label = `multiple: ${multiple}, ${optionsName}`;
          await render(
            <template>
              <DSelectList
                @multiple={{multiple}}
                @options={{options}}
                @texts={{hash ariaLabel="Fruit"}}
              />
            </template>
          );
          assert.deepEqual(danglingReferences(), [], `${label}: at rest`);

          await focus(".d-select__filter");
          assert.deepEqual(danglingReferences(), [], `${label}: focused`);
        }
      }
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | focus after a mouse pick",
  function (hooks) {
    setupRenderingTest(hooks);

    const OPTIONS = [
      { id: 1, name: "Apple" },
      { id: 2, name: "Banana" },
      { id: 3, name: "Cherry" },
    ];

    test("a multi button or static popup keeps focus where the keyboard was", async function (assert) {
      for (const variant of ["button", "static"]) {
        const value = tracked([]);
        const onChange = (next) => (value.value = next);
        await render(
          <template>
            <DSelect
              @multiple={{true}}
              @onChange={{onChange}}
              @options={{OPTIONS}}
              @texts={{hash ariaLabel="Fruit"}}
              @value={{value.value}}
              @variant={{variant}}
            />
          </template>
        );

        await dSelect().open();
        const focused = document.activeElement;
        await click(optionWithText("Banana"));

        assert.deepEqual(
          value.value,
          [2],
          `${variant}: the click picks the option`
        );
        assert
          .dom("[role='listbox']")
          .exists(`${variant}: the multi popup stays open`);
        assert.strictEqual(
          document.activeElement,
          focused,
          `${variant}: focus stays on the element that held it before the click`
        );
        await dSelect().close();
      }
    });

    // Here focus already lives on the options, so the click moves it to the one picked.
    for (const [name, setup] of [
      ["a static list in the mobile modal", () => forceMobile()],
      [
        "a touch screen reader",
        () => sinon.stub(capabilities, "isIOS").value(true),
      ],
    ]) {
      test(`with ${name}, a mouse pick focuses the option`, async function (assert) {
        setup();
        const value = tracked([]);
        const onChange = (next) => (value.value = next);
        await render(
          <template>
            <DSelect
              @multiple={{true}}
              @onChange={{onChange}}
              @options={{OPTIONS}}
              @texts={{hash ariaLabel="Fruit"}}
              @value={{value.value}}
              @variant="static"
            />
          </template>
        );

        find(".d-select__trigger").dispatchEvent(
          new MouseEvent("click", {
            bubbles: true,
            cancelable: true,
            detail: 0,
          })
        );
        await settled();
        await click(optionWithText("Banana"));

        assert.deepEqual(value.value, [2], "the click picks the option");
        assert.strictEqual(
          document.activeElement,
          optionWithText("Banana"),
          "focus moves to the picked option"
        );
      });
    }
  }
);
module(
  "Integration | ui-kit | select | DSelect | passthrough + empty block",
  function (hooks) {
    setupRenderingTest(hooks);

    test("@onShow and @onClose compose with the internal open/close handling", async function (assert) {
      let shown = 0;
      let closed = 0;
      const onShow = () => shown++;
      const onClose = () => closed++;

      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @onClose={{onClose}}
            @onShow={{onShow}}
            @options={{ITEMS}}
          />
        </template>
      );

      await click("[role='combobox']");
      assert.strictEqual(shown, 1, "the consumer @onShow fires on open");

      await fillIn("[role='combobox']", "ban");
      await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
      assert.strictEqual(closed, 1, "the consumer @onClose fires on close");

      await click("[role='combobox']");
      assert
        .dom("[role='option']")
        .exists(
          { count: ITEMS.length },
          "the internal query reset still runs alongside the consumer @onClose"
        );
    });

    test("a consumer :empty block replaces the default text and is not a live region either", async function (assert) {
      await render(
        <template>
          <DSelect @identifier="test-select" @options={{ITEMS}}>
            <:empty><span class="custom-empty">No luck</span></:empty>
          </DSelect>
        </template>
      );

      await fillIn("[role='combobox']", "zzzz");

      assert
        .dom(".custom-empty")
        .exists("the consumer empty block renders for no matches");
      assert.strictEqual(
        find(".custom-empty").closest(
          "[aria-live], [role='status'], [role='alert'], [role='log']"
        ),
        null,
        "the custom empty content is spoken by the announcement alone"
      );
      assert
        .dom(".d-select__empty")
        .doesNotContainText(
          "No results",
          "the default no-results text is replaced by the consumer content"
        );
    });

    test("a consumer :empty block receives the panel state and config", async function (assert) {
      await render(
        <template>
          <DSelect @identifier="test-select" @options={{ITEMS}}>
            <:empty as |state config|>
              <span
                class="custom-empty"
                data-multiple={{if config.multiple "yes" "no"}}
              >No match for {{state.appliedFilter}}</span>
            </:empty>
          </DSelect>
        </template>
      );

      await fillIn("[role='combobox']", "zzzz");

      assert
        .dom(".custom-empty")
        .hasText("No match for zzzz", "the block reads the search it is for")
        .hasAttribute("data-multiple", "no", "and the select's config");
    });

    test("the empty announcement speaks a consumer :empty block's text", async function (assert) {
      const announce = spyAnnounce(this);

      await render(
        <template>
          <DSelect @identifier="test-select" @options={{ITEMS}}>
            <:empty as |state|>
              <span class="custom-empty">No match for
                {{state.appliedFilter}}</span>
            </:empty>
          </DSelect>
        </template>
      );

      await fillIn("[role='combobox']", "zzzz");

      assert.strictEqual(
        announce.withArgs("No match for zzzz", "polite").callCount,
        1,
        "the block's message is spoken once"
      );
      assert.false(
        announce.calledWith(i18n("d_select.no_results_for", { query: "zzzz" })),
        "the default message, which isn't drawn, is not spoken"
      );
    });

    test("@onShow fires once per open even if the open trigger is clicked again", async function (assert) {
      let shown = 0;
      const onShow = () => shown++;

      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @onShow={{onShow}}
            @options={{ITEMS}}
          />
        </template>
      );

      await click("[role='combobox']");
      await click("[role='combobox']");

      assert.strictEqual(
        shown,
        1,
        "clicking the already-open trigger does not re-fire @onShow"
      );
    });

    test("without an :empty block the default no-results still shows", async function (assert) {
      await render(
        <template>
          <DSelect @identifier="test-select" @options={{ITEMS}} />
        </template>
      );

      await fillIn("[role='combobox']", "zzzz");

      assert
        .dom(".d-select__empty")
        .exists("the built-in no-results status remains the default");
    });

    test("@placement forwards to the overlay positioning, and a list falls back through its tail in order", async function (assert) {
      for (const [name, placement] of [
        ["a single @placement", "bottom-end"],
        // The trigger spans the fixture, so nothing fits to its left, and the menu's default
        // fallbacks would try the top and right sides before the bottom.
        ["an @placement list", ["left-start", "bottom-end"]],
      ]) {
        await render(
          <template>
            <DSelect
              @identifier="test-select"
              @options={{ITEMS}}
              @placement={{placement}}
            />
          </template>
        );

        await click("[role='combobox']");

        assert
          .dom("[data-placement]")
          .hasAttribute(
            "data-placement",
            "bottom-end",
            `${name}: the first placement that fits reaches floating-ui (default would be bottom-start)`
          );
        await dSelect().close();
      }
    });

    test("a panel with room on no side shrinks to fit below its trigger instead of covering it", async function (assert) {
      const options = Array.from({ length: 200 }, (_, index) => ({
        id: index,
        name: `Option ${index}`,
      }));
      // Lift the height caps so the panel is taller than the room above and below the trigger,
      // and widen the trigger so the panel has no room beside it either.
      const fixture = document.querySelector("#ember-testing");
      fixture.style.setProperty("--d-select-list-max-height", "2000px");
      fixture.style.setProperty("--d-select-panel-max-height", "2000px");

      try {
        await render(
          <template>
            <div style="height: 160px"></div>
            <DSelect style="width: 1800px" @options={{options}} />
          </template>
        );
        await click("[role='combobox']");

        const trigger = find(".d-select__trigger").getBoundingClientRect();
        const panel = find("[data-placement]").getBoundingClientRect();
        const bounds = document
          .querySelector("#ember-testing-container")
          .getBoundingClientRect();
        // Below the trigger has the most room, so the panel goes there.
        assert.true(
          panel.top >= trigger.bottom,
          `the panel (${panel.top}) starts below the trigger (${trigger.bottom})`
        );
        assert.true(
          panel.bottom <= bounds.bottom + 1,
          `the panel (${panel.bottom}) ends within the visible area (${bounds.bottom})`
        );
      } finally {
        fixture.style.removeProperty("--d-select-list-max-height");
        fixture.style.removeProperty("--d-select-panel-max-height");
      }
    });

    test("@menuGroupIdentifier closes another open menu of the group", async function (assert) {
      await render(
        <template>
          <DMenu
            @groupIdentifier="test-group"
            @identifier="test-menu"
            @inline={{true}}
            @label="Menu"
          >
            <:content>Menu content</:content>
          </DMenu>
          <DSelect
            @menuGroupIdentifier="test-group"
            @options={{ITEMS}}
            @variant="static"
          />
        </template>
      );

      await click("[data-identifier='test-menu'][data-trigger]");
      assert
        .dom("[data-content][data-identifier='test-menu']")
        .exists("the other menu is open");

      await dSelect(".d-select").open();

      assert
        .dom("[data-content][data-identifier='test-menu']")
        .doesNotExist("opening the select closes the other menu of its group");
    });

    test("@offset forwards to the overlay positioning", async function (assert) {
      // The fixture's viewport clamps the exact gap, so assert only that it grows well past the
      // default few pixels.
      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @offset={{200}}
            @options={{ITEMS}}
          />
        </template>
      );

      await click("[role='combobox']");

      assert
        .dom("[data-placement]")
        .hasAttribute(
          "data-placement",
          "bottom-start",
          "the overlay stays below the trigger, so the gap reflects the offset"
        );
      const trigger = find(".d-select__trigger").getBoundingClientRect();
      const content = find("[data-placement]").getBoundingClientRect();
      assert.true(
        content.top - trigger.bottom > 40,
        "the custom offset pushes the overlay well below the trigger (default gap is a few px)"
      );
    });

    test("an @onShow that mutates state does not disturb the open (deferred past positioning)", async function (assert) {
      class ReproHost extends Component {
        @tracked count = 0;
        @tracked value = null;

        @action
        onChange(v) {
          this.value = v;
        }

        @action
        onShow() {
          this.count++;
        }

        <template>
          <DSelect
            @identifier="test-select"
            @onChange={{this.onChange}}
            @onShow={{this.onShow}}
            @options={{ITEMS}}
            @value={{this.value}}
          />
          <p class="repro-count">{{this.count}}</p>
        </template>
      }

      await render(<template><ReproHost /></template>);
      await click("[role='combobox']");

      assert
        .dom(".repro-count")
        .hasText("1", "the consumer @onShow still runs (once, after settling)");
      assert.strictEqual(
        document.activeElement,
        find("[role='combobox']"),
        "the query input keeps focus through the open"
      );
      assert
        .dom("[role='listbox']")
        .exists("the overlay is open and its listbox rendered");
    });

    test("@onShow and @onClose fire once for button and static variants", async function (assert) {
      const buttonOnShow = sinon.spy();
      const buttonOnClose = sinon.spy();
      const staticOnShow = sinon.spy();
      const staticOnClose = sinon.spy();

      await render(
        <template>
          <DSelect
            class="callback-button"
            @onClose={{buttonOnClose}}
            @onShow={{buttonOnShow}}
            @options={{ITEMS}}
            @variant="button"
          />
          <DSelect
            class="callback-static"
            @onClose={{staticOnClose}}
            @onShow={{staticOnShow}}
            @options={{ITEMS}}
            @variant="static"
          />
        </template>
      );

      await click(".callback-button");
      assert.true(buttonOnShow.calledOnce, "button reports one open");
      await triggerKeyEvent(".d-select__filter", "keydown", "Escape");
      assert.true(buttonOnClose.calledOnce, "button reports one close");

      await click(".callback-static");
      assert.true(staticOnShow.calledOnce, "static reports one open");
      await triggerKeyEvent(".callback-static", "keydown", "Escape");
      assert.true(staticOnClose.calledOnce, "static reports one close");
    });

    test("an async source resolving to an empty array renders the consumer :empty block", async function (assert) {
      const load = () => Promise.resolve([]);

      await render(
        <template>
          <DSelect
            @debounce={{false}}
            @identifier="test-select"
            @load={{load}}
            @variant="button"
          >
            <:empty><span class="async-empty">No remote matches</span></:empty>
          </DSelect>
        </template>
      );

      await click(".d-select__trigger");
      await waitFor(".async-empty");

      assert
        .dom(".async-empty")
        .hasText(
          "No remote matches",
          "the resolved empty response reaches the named block"
        );
    });

    test("the consumer :empty block stays hidden while results are available", async function (assert) {
      await render(
        <template>
          <DSelect @options={{ITEMS}} @variant="button">
            <:empty><span class="unexpected-empty">No matches</span></:empty>
          </DSelect>
        </template>
      );

      await click(".d-select__trigger");

      assert
        .dom("[role='option']")
        .exists({ count: ITEMS.length }, "available results render normally");
      assert
        .dom(".unexpected-empty")
        .doesNotExist("the empty block is not rendered alongside results");
    });

    test("@placement and @offset preserve the mobile modal path", async function (assert) {
      forceMobile();

      await render(
        <template>
          <DSelect
            @offset={{200}}
            @options={{ITEMS}}
            @placement="top-end"
            @variant="button"
          />
        </template>
      );

      await click(".d-select__trigger");

      assert
        .dom(".fk-d-menu-modal")
        .exists("the select still opens in a modal");
      assert
        .dom(".fk-d-menu-modal [role='option']")
        .exists({ count: ITEMS.length }, "the modal still renders the list");
      assert
        .dom("[data-placement]")
        .doesNotExist("the modal does not enter the floating-position path");
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | review fixes",
  function (hooks) {
    setupRenderingTest(hooks);

    test("reopening a select clears a previous roving highlight", async function (assert) {
      await render(
        <template><DSelect @options={{ITEMS}} @variant="button" /></template>
      );

      await click(".d-select__trigger");
      assert
        .dom("[role='option'].--active")
        .doesNotExist("a button select opens with no highlight");

      await triggerKeyEvent(".d-select__filter", "keydown", "ArrowDown");
      assert
        .dom("[role='option'].--active")
        .exists("arrowing down seeds the highlight");

      await triggerKeyEvent(".d-select__filter", "keydown", "Escape");
      await click(".d-select__trigger");
      assert
        .dom("[role='option'].--active")
        .doesNotExist("reopening does not restore the stale highlight");
    });

    test("the static and button control roots carry the accessible name from texts.ariaLabel", async function (assert) {
      await render(
        <template>
          <DSelect
            class="lbl-static"
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Category"}}
            @value={{1}}
            @variant="static"
          >
            <:selection as |option|>
              {{~option.record.name~}}
            </:selection>
            <:option as |option|>
              {{~option.record.name~}}
            </:option>
          </DSelect>
          <DSelect
            class="lbl-button"
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Category"}}
            @value={{1}}
            @variant="button"
          >
            <:selection as |option|>
              {{~option.record.name~}}
            </:selection>
            <:option as |option|>
              {{~option.record.name~}}
            </:option>
          </DSelect>
        </template>
      );

      // An author-supplied name replaces a button's name-from-contents, so the button composes
      // the field with its value. The combobox exposes its contents as its value instead.
      assert
        .dom(".lbl-static[role='combobox']")
        .hasAria(
          "label",
          "Category",
          "the static combobox root names the field"
        );
      assert
        .dom(".lbl-button[role='button']")
        .hasAria(
          "label",
          "Category, Apple",
          "the button disclosure root names the field and its value"
        );
    });

    test("locking a control while it is open closes the overlay", async function (assert) {
      class LockHost extends Component {
        @tracked locked = false;

        @action
        lock() {
          this.locked = true;
        }

        <template>
          <button class="do-lock" type="button" {{on "click" this.lock}}>
            lock
          </button>
          <DSelect
            @disabled={{this.locked}}
            @identifier="test-select"
            @options={{ITEMS}}
            @value={{1}}
            @variant="static"
          >
            <:selection as |option|>
              {{~option.record.name~}}
            </:selection>
            <:option as |option|>
              {{~option.record.name~}}
            </:option>
          </DSelect>
        </template>
      }

      await render(<template><LockHost /></template>);

      await click("[role='combobox']");
      assert.dom("[role='listbox']").exists("the control opens");

      await click(".do-lock");
      assert
        .dom("[role='listbox']")
        .doesNotExist(
          "becoming disabled while open closes the overlay so its content can't be used"
        );
    });

    test("a locked option ignores activation until it is unlocked", async function (assert) {
      // Closing on lock awaits the exit animation, so the lock must gate activation itself.
      const { engine } = controlledEngine();
      const descriptor = engine.buildRows(ITEMS)[1];

      class LockedItemHost extends Component {
        @tracked locked = true;

        @action
        unlock() {
          this.locked = false;
        }

        <template>
          <button class="do-unlock" type="button" {{on "click" this.unlock}}>
            unlock
          </button>
          <ul role="listbox">
            <SelectOptionContent
              @descriptor={{descriptor}}
              @engine={{engine}}
              @locked={{this.locked}}
            >
              {{descriptor.record.name}}
            </SelectOptionContent>
          </ul>
        </template>
      }

      await render(<template><LockedItemHost /></template>);

      await click("[role='option']");
      assert.strictEqual(
        engine.value,
        null,
        "activating a locked option does not change the value"
      );

      await click(".do-unlock");
      await click("[role='option']");
      assert.strictEqual(
        engine.value,
        2,
        "the same option activates once the lock is lifted"
      );
    });

    test("multi-select removes the last chip on Backspace only, never Delete", async function (assert) {
      class MultiDeleteHost extends Component {
        @tracked value = [1, 2];

        @action
        onChange(v) {
          this.value = v;
        }

        <template>
          <DSelect
            @identifier="test-select"
            @multiple={{true}}
            @onChange={{this.onChange}}
            @options={{ITEMS}}
            @value={{this.value}}
          >
            <:selection as |option|>
              {{~option.record.name~}}
            </:selection>
            <:option as |option|>
              {{~option.record.name~}}
            </:option>
          </DSelect>
        </template>
      }

      await render(<template><MultiDeleteHost /></template>);
      assert.dom(".d-select__chip").exists({ count: 2 }, "two chips to start");

      await triggerKeyEvent("[role='combobox']", "keydown", "Delete");
      assert
        .dom(".d-select__chip")
        .exists(
          { count: 2 },
          "Delete (forward-delete) leaves the chips: nothing sits after the caret"
        );

      await triggerKeyEvent("[role='combobox']", "keydown", "Backspace");
      assert
        .dom(".d-select__chip")
        .exists(
          { count: 1 },
          "Backspace deletes backward toward the chip before the caret, the token-input convention"
        );
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | @searchIcon",
  function (hooks) {
    setupRenderingTest(hooks);

    test("searchIcon trails the panel search field and stays decorative", async function (assert) {
      await render(
        <template>
          <DSelect
            @options={{ITEMS}}
            @searchIcon="magnifying-glass"
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");

      const input = find(".d-select__panel .d-select__filter");
      const icon = find(".d-select__panel .d-icon-magnifying-glass");
      assert.dom(icon).exists("the icon renders in the panel");
      assert.dom(icon).hasAttribute("aria-hidden", "true");
      assert.strictEqual(
        input.compareDocumentPosition(icon),
        Node.DOCUMENT_POSITION_FOLLOWING,
        "the icon follows the field"
      );
      const field = input.getBoundingClientRect();
      const glyph = icon.getBoundingClientRect();
      assert.true(
        glyph.left > field.left + field.width / 2,
        "the icon sits in the trailing half of the field"
      );
      assert.true(
        glyph.right <= field.right,
        "the icon stays inside the field"
      );
      const fieldMiddle = field.top + field.height / 2;
      const glyphMiddle = glyph.top + glyph.height / 2;
      assert.true(
        Math.abs(fieldMiddle - glyphMiddle) <= 1,
        `the icon is vertically centered on the field (off by ${glyphMiddle - fieldMiddle}px)`
      );
    });

    test("contentClass: the caller's class reaches the portaled overlay", async function (assert) {
      await render(
        <template>
          <DSelect
            @contentClass="fruit-stand"
            @kind="fruit"
            @options={{ITEMS}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom(".d-select__content")
        .hasClass("fruit-stand", "the caller's class is on the overlay");
      assert
        .dom(".d-select__content")
        .hasClass("--kind-fruit", "beside the kind modifier");
    });

    test("searchIcon is absent unless asked for", async function (assert) {
      await render(
        <template><DSelect @options={{ITEMS}} @variant="button" /></template>
      );
      await click(".d-select__trigger");

      assert.dom(".d-select__panel .d-select__filter").exists("panel is open");
      assert.dom(".d-select__panel .d-icon").doesNotExist("no search icon");
    });

    test("searchIcon trails the panel chips search field", async function (assert) {
      const held = [ITEMS[0].id];
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @options={{ITEMS}}
            @panelChips={{true}}
            @searchIcon="magnifying-glass"
            @value={{held}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");

      const field = find(".d-select__panel .d-select__chips");
      const input = find(".d-select__panel .d-select__filter");
      const icon = find(".d-select__panel .d-icon-magnifying-glass");
      assert.dom(icon).exists("the icon renders in the chips field");
      assert.dom(icon).hasAttribute("aria-hidden", "true");
      assert.strictEqual(
        input.compareDocumentPosition(icon),
        Node.DOCUMENT_POSITION_FOLLOWING,
        "the icon follows the input"
      );
      assert.true(field.contains(icon), "the icon sits inside the chips field");
    });

    test("searchIcon never decorates a desktop typeahead trigger", async function (assert) {
      await render(
        <template>
          <DSelect @options={{ITEMS}} @searchIcon="magnifying-glass" />
        </template>
      );
      await click("[role='combobox']");

      assert.dom("[role='listbox']").exists("the panel is open");
      assert.dom(".d-icon-magnifying-glass").doesNotExist();
    });

    test("searchIcon trails the mobile typeahead modal's search field", async function (assert) {
      forceMobile();
      await render(
        <template>
          <DSelect @options={{ITEMS}} @searchIcon="magnifying-glass" />
        </template>
      );
      await click(".d-select__trigger");

      assert
        .dom(".fk-d-menu-modal .d-select__filter")
        .exists("the modal has its search field");
      assert
        .dom(".fk-d-menu-modal .d-icon-magnifying-glass")
        .hasAttribute("aria-hidden", "true");
      const field = find(".fk-d-menu-modal .d-select__filter");
      const search = find(".fk-d-menu-modal .d-select__search");
      assert.strictEqual(
        field.offsetWidth,
        search.offsetWidth,
        "the field fills the search row"
      );
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | @valueRecords builder",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a builder receives the resolved config, so a held label follows a customized text", async function (assert) {
      const label = tracked("No fruit");
      extendSelects((value) =>
        value.forIdentifier("held-builder", (spec) =>
          spec.config(() => ({ texts: { heldName: label.value } }))
        )
      );
      const kindTexts = { heldName: "none" };
      const calls = [];
      const valueRecords = (options) => {
        calls.push(options);
        return [{ id: "none", name: renderSelectText(options, "heldName") }];
      };
      await render(
        <template>
          <DSelect
            @identifier="held-builder"
            @kind="held-builder-kind"
            @kindTexts={{kindTexts}}
            @options={{ITEMS}}
            @value="none"
            @valueRecords={{valueRecords}}
          />
        </template>
      );

      assert.dom(".d-select__trigger").hasAttribute("data-name", "No fruit");
      const built = calls.length;

      await click(".d-select__trigger");
      await click(".d-select__trigger");
      assert.strictEqual(
        calls.length,
        built,
        "an unchanged snapshot reuses the built items"
      );

      label.value = "Nothing picked";
      await settled();
      assert
        .dom(".d-select__trigger")
        .hasAttribute(
          "data-name",
          "Nothing picked",
          "a changed text rebuilds the held item"
        );
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | @clearMode and @ariaRequired",
  function (hooks) {
    setupRenderingTest(hooks);

    /** Where a closed select takes keys: the typeahead's field, or the focusable root. */
    function keyTarget(variant) {
      return variant === "typeahead"
        ? ".d-select [role='combobox']"
        : ".d-select";
    }

    test(`@clearMode="never": Backspace and Delete keep a typeahead, static and button single value`, async function (assert) {
      for (const variant of ["typeahead", "static", "button"]) {
        for (const key of ["Backspace", "Delete"]) {
          const name = `${key}, ${variant}`;
          const value = tracked(2);
          const changes = [];
          const onChange = (next) => {
            changes.push(next);
            value.value = next;
          };

          await render(
            <template>
              <DSelect
                @clearMode="never"
                @onChange={{onChange}}
                @options={{ITEMS}}
                @value={{value.value}}
                @variant={{variant}}
              />
            </template>
          );

          const target = keyTarget(variant);
          await focus(target);
          if (variant === "typeahead") {
            await fillIn(target, "");
          }
          await triggerKeyEvent(target, "keydown", key);

          assert.deepEqual(changes, [], `${name}: nothing is emitted`);
          assert.strictEqual(value.value, 2, `${name}: the value stays`);
          await dSelect().close();
        }
      }
    });

    test(`@clearMode="never": an empty panel search keeps the value`, async function (assert) {
      const changes = [];
      const onChange = (next) => changes.push(next);

      await render(
        <template>
          <DSelect
            @clearMode="never"
            @onChange={{onChange}}
            @options={{ITEMS}}
            @value={{2}}
            @variant="button"
          />
        </template>
      );
      await dSelect().open();
      await triggerKeyEvent(".d-select__filter", "keydown", "Backspace");

      assert.deepEqual(changes, [], "nothing is emitted");
    });

    test(`@clearMode="never": also asking for @noneOption asserts`, async function (assert) {
      const messages = [];
      setupOnerror((error) => messages.push(error.message));

      await render(
        <template>
          <DSelect
            @clearMode="never"
            @noneOption={{true}}
            @options={{ITEMS}}
            @value={{2}}
          />
        </template>
      );

      assert.true(
        messages.some(
          (message) =>
            message.includes(`@clearMode="never"`) &&
            message.includes("@noneOption")
        ),
        `the assertion names both arguments: ${messages}`
      );
    });

    test("@clearMode: an unknown value asserts", async function (assert) {
      const messages = [];
      setupOnerror((error) => messages.push(error.message));

      await render(
        <template>
          <DSelect @clearMode={{true}} @options={{ITEMS}} @value={{2}} />
        </template>
      );

      assert.true(
        messages.some((message) => message.includes("@clearMode")),
        `the assertion names the argument: ${messages}`
      );
    });

    test(`@clearMode="never": doesn't say the field is required`, async function (assert) {
      await render(
        <template>
          <div class="typeahead">
            <DSelect @clearMode="never" @options={{ITEMS}} @value={{2}} />
          </div>
          <div class="static">
            <DSelect
              @clearMode="never"
              @options={{ITEMS}}
              @value={{2}}
              @variant="static"
            />
          </div>
        </template>
      );

      assert.dom(".typeahead [role='combobox']").doesNotHaveAria("required");
      assert.dom(".static [role='combobox']").doesNotHaveAria("required");
    });

    test(`@clearMode="never": a multi-select still removes chips, with no clear-all control, and a static one's root still empties with Backspace`, async function (assert) {
      const value = tracked([1, 2]);
      const onChange = (next) => (value.value = next);

      await render(
        <template>
          <DSelect
            @clearMode="never"
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{ITEMS}}
            @value={{value.value}}
          />
        </template>
      );

      assert.dom(".d-select__clear").doesNotExist();

      const input = ".d-select [role='combobox']";
      await focus(input);
      await triggerKeyEvent(input, "keydown", "Backspace");
      await triggerKeyEvent(input, "keydown", "Backspace");

      assert.deepEqual(value.value, [], "chip removal is unaffected");

      value.value = [1, 2];
      await render(
        <template>
          <DSelect
            @clearMode="never"
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{ITEMS}}
            @value={{value.value}}
            @variant="static"
          />
        </template>
      );
      await focus(".d-select");
      await triggerKeyEvent(".d-select", "keydown", "Backspace");

      assert.deepEqual(value.value, [], "the multi-select is emptied");
    });

    test(`@clearMode="keyboard" (the default) and "button": Backspace empties it, and only "button" shows the clear control`, async function (assert) {
      for (const [clearMode, showsClear] of [
        ["keyboard", false],
        ["button", true],
      ]) {
        const value = tracked(2);
        const onChange = (next) => (value.value = next);

        await render(
          <template>
            <DSelect
              @clearMode={{clearMode}}
              @onChange={{onChange}}
              @options={{ITEMS}}
              @value={{value.value}}
              @variant="static"
            />
          </template>
        );

        assert
          .dom(".d-select__clear")
          .exists(
            { count: showsClear ? 1 : 0 },
            `${clearMode}: the clear control shows only for "button"`
          );

        await focus(".d-select");
        await triggerKeyEvent(".d-select", "keydown", "Backspace");

        assert.strictEqual(
          value.value,
          null,
          `${clearMode}: the value is emptied`
        );
      }
    });

    test("@ariaRequired: says the field is required, on whichever element takes focus", async function (assert) {
      await render(
        <template>
          <div class="typeahead">
            <DSelect @ariaRequired={{true}} @options={{ITEMS}} />
          </div>
          <div class="static">
            <DSelect
              @ariaRequired={{true}}
              @options={{ITEMS}}
              @variant="static"
            />
          </div>
          <div class="multi">
            <DSelect
              @ariaRequired={{true}}
              @multiple={{true}}
              @options={{ITEMS}}
            />
          </div>
          <div class="optional">
            <DSelect @options={{ITEMS}} />
          </div>
        </template>
      );

      assert
        .dom(".typeahead [role='combobox']")
        .hasAria("required", "true", "on the typeahead's field");
      assert
        .dom(".typeahead .d-select")
        .doesNotHaveAria("required", "and not on its root as well");
      assert
        .dom(".static [role='combobox']")
        .hasAria("required", "true", "on the static trigger");
      assert
        .dom(".multi [role='combobox']")
        .hasAria("required", "true", "on a multi-select's field");
      assert
        .dom(".optional [role='combobox']")
        .doesNotHaveAria("required", "not on an optional field");
    });

    test("@ariaRequired: only announces, so the value can still be emptied", async function (assert) {
      const value = tracked(2);
      const onChange = (next) => (value.value = next);

      await render(
        <template>
          <DSelect
            @ariaRequired={{true}}
            @noneOption={{true}}
            @onChange={{onChange}}
            @options={{ITEMS}}
            @value={{value.value}}
            @variant="static"
          />
        </template>
      );

      await focus(".d-select");
      await triggerKeyEvent(".d-select", "keydown", "Backspace");

      assert.strictEqual(value.value, null, "the value is emptied");
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | value that resets on read",
  function (hooks) {
    setupRenderingTest(hooks);

    /**
     * Holds a pick until its source changes, as a filter bar holds a sort until the URL changes.
     * The field writes its new value the first time it is read after the change.
     */
    class ResettingHost extends Component {
      @resettableTracked held = this.args.source.value;

      @action
      pick(value) {
        this.held = value;
      }

      <template>
        <DSelect
          @onChange={{this.pick}}
          @options={{ITEMS}}
          @value={{this.held}}
          @variant={{@variant}}
        />
      </template>
    }

    test("a static, button or typeahead select follows a held value that resets when its source changes", async function (assert) {
      for (const variant of ["static", "button", "typeahead"]) {
        const source = tracked(1);

        await render(
          <template>
            <ResettingHost @source={{source}} @variant={{variant}} />
          </template>
        );

        assert.dSelect().hasValue(1, `${variant}: holds the first value`);

        source.value = 2;
        await settled();

        assert.dSelect().hasValue(2, `${variant}: follows the reset`);
      }
    });
  }
);
