import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import {
  click,
  fillIn,
  find,
  findAll,
  focus,
  render,
  rerender,
  settled,
  triggerKeyEvent,
  waitFor,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import { Promise as RsvpPromise } from "rsvp";
import sinon from "sinon";
import A11yLiveRegions from "discourse/components/a11y/live-regions";
import { forceMobile } from "discourse/lib/mobile";
import { disableClearA11yAnnouncementsInTests } from "discourse/services/a11y";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { settledAfterFrame } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  DefaultHost,
  ITEMS,
  optionWithText,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import {
  finishExits,
  normalMotion,
  slowMotion,
} from "discourse/tests/helpers/ui-kit/select/d-select-motion";
import { extendSelects } from "discourse/tests/helpers/ui-kit/select/select-extension-helpers";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/** The chips in field order, each marked when it is exiting. */
function chipStates() {
  return findAll(".d-select__chip").map(
    (chip) =>
      `${chip.dataset.name}${chip.classList.contains("--exiting") ? " (exiting)" : ""}`
  );
}

class MultiHost extends Component {
  @tracked value = this.args.value ?? [];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="test-multi"
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{ITEMS}}
      @texts={{hash placeholder="Pick some"}}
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

class MultiValueCoercionHost extends Component {
  @tracked value = this.args.value ?? [];

  @action
  onChange(value, payload) {
    this.args.onChange?.(value, payload, this.value);
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="test-multi-value-coercion"
      @kind="test-multi-value-coercion"
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{ITEMS}}
      @texts={{hash placeholder="Pick some"}}
      @value={{this.value}}
    />
  </template>
}

module(
  "Integration | ui-kit | select | DSelect | multi narrow field",
  function (hooks) {
    setupRenderingTest(hooks);

    test("the caret stays inside a narrow typeahead trigger", async function (assert) {
      await render(
        <template>
          <div style="width: 200px"><MultiHost /></div>
        </template>
      );

      const trigger = find(".d-select__trigger").getBoundingClientRect();
      const caret = find(".d-select__trigger > svg").getBoundingClientRect();
      assert.true(
        caret.right <= trigger.right + 0.5,
        `caret right ${caret.right} within trigger right ${trigger.right}`
      );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | multi typeahead",
  function (hooks) {
    setupRenderingTest(hooks);

    // A `label` forwards its clicks to its first labelable descendant, which in a multi-select
    // would be the first chip's remove button.
    test("a surrounding label does not delete a chip", async function (assert) {
      await render(
        <template>
          <label class="field-label">
            <span class="field-text">Tags</span>
            <MultiHost @value={{array 1 2}} />
          </label>
        </template>
      );

      assert.dom(".d-select__chip").exists({ count: 2 }, "two chips to start");

      // Asserted directly so a labelable element added ahead of the sink fails here.
      assert.strictEqual(
        find(".field-label").control,
        find(".d-select__label-sink"),
        "the label's control is the sink, not a chip's remove button"
      );

      await click(".field-text");
      assert
        .dom(".d-select__chip")
        .exists({ count: 2 }, "clicking the label's text removes nothing");

      await click(".field-label");
      assert
        .dom(".d-select__chip")
        .exists({ count: 2 }, "nor does clicking the label itself");
    });

    test("an empty select shows the placeholder; selecting adds a chip, keeps the menu open, and keeps the picked row flagged", async function (assert) {
      await render(<template><MultiHost /></template>);
      assert.dom(".d-select__input").hasAttribute("placeholder", "Pick some");
      assert.dom(".d-select__chip").doesNotExist();

      await click(".d-select__input");
      assert.dom("[role='option']").exists({ count: 3 });

      await click("[role='option']");
      assert.dom("[role='listbox']").exists("multi stays open after a pick");
      assert
        .dom("[role='listbox']")
        .hasAttribute(
          "aria-multiselectable",
          "true",
          "a multi listbox declares multi-select semantics"
        );
      assert.dom(".d-select__chip").exists({ count: 1 }, "a chip is added");
      assert
        .dom("[role='option']")
        .exists({ count: 3 }, "the picked item stays in the list");
      assert
        .dom("[role='option'][aria-selected='true']")
        .exists({ count: 1 }, "the picked row is flagged selected");
      assert
        .dom(
          "[role='option'][aria-selected='true'] .d-select__option-selected-icon"
        )
        .exists("the selected row carries a check");

      await click("[role='option'][aria-selected='false']");
      assert.dom(".d-select__chip").exists({ count: 2 });
    });

    test("removing a chip deselects it", async function (assert) {
      await render(<template><MultiHost @value={{array 1 2}} /></template>);
      assert.dom(".d-select__chip").exists({ count: 2 });

      await click(".d-select__chip .d-select__chip-remove");
      assert.dom(".d-select__chip").exists({ count: 1 }, "one chip removed");
    });

    test("with motion on, a removed chip stays out of reach of keys and assistive technology until its exit ends", async function (assert) {
      slowMotion();
      try {
        await render(<template><MultiHost @value={{array 1 2 3}} /></template>);
        await click(
          ".d-select__chip[data-name='Banana'] .d-select__chip-remove"
        );

        assert
          .dom(".d-select__chip:not(.--exiting)")
          .exists({ count: 2 }, "two chips are held");
        const exiting = find(".d-select__chip.--exiting");
        assert
          .dom(exiting)
          .hasAttribute("data-name", "Banana", "the removed chip is exiting");
        assert.true(exiting.inert, "nothing in it can be reached");
        assert
          .dom(exiting)
          .hasAttribute("aria-hidden", "true", "and it is not announced");
        assert
          .dom("[id]", exiting)
          .doesNotExist("it has no ids that a held chip could share");
        assert.true(
          accessibleName(
            find(
              ".d-select__chip[data-name='Cherry pie'] .d-select__chip-remove"
            )
          ).startsWith("Cherry"),
          "the next chip is still named after its own label"
        );

        const apple = find(
          ".d-select__chip[data-name='Apple'] .d-select__chip-remove"
        );
        apple.focus();
        await triggerKeyEvent(apple, "keydown", "ArrowRight");
        assert
          .dom(document.activeElement.closest(".d-select__chip"))
          .hasAttribute("data-name", "Cherry pie", "arrow keys pass over it");

        await finishExits();
        assert.dom(".d-select__chip").exists({ count: 2 }, "then it is gone");
      } finally {
        normalMotion();
      }
    });

    test("with motion on, a value set from outside lets only the dropped chips exit, in their places", async function (assert) {
      slowMotion();
      try {
        const held = tracked([1, 2, 3]);
        const onChange = (next) => (held.value = next);
        await render(
          <template>
            <DSelect
              @multiple={{true}}
              @onChange={{onChange}}
              @options={{ITEMS}}
              @value={{held.value}}
            />
          </template>
        );

        held.value = [1, 3];
        await settled();
        assert.deepEqual(
          chipStates(),
          ["Apple", "Banana (exiting)", "Cherry pie"],
          "a chip dropped from the middle exits between its neighbours"
        );

        held.value = [3];
        await settled();
        assert.deepEqual(
          chipStates(),
          ["Apple (exiting)", "Banana (exiting)", "Cherry pie"],
          "the kept chip shows once, after the two exiting"
        );

        held.value = [];
        await settled();
        assert.deepEqual(
          chipStates(),
          ["Apple (exiting)", "Banana (exiting)", "Cherry pie (exiting)"],
          "chips removed one after another exit in their original order"
        );

        held.value = [1, 2, 3];
        await settled();
        assert.deepEqual(
          chipStates(),
          ["Apple", "Banana", "Cherry pie"],
          "values set back while exiting are present again, each once"
        );

        await finishExits();
        assert.deepEqual(
          chipStates(),
          ["Apple", "Banana", "Cherry pie"],
          "and nothing exits afterwards"
        );
      } finally {
        normalMotion();
      }
    });

    test("each chip is a list item with an inner remove button named for its label", async function (assert) {
      await render(<template><MultiHost @value={{array 1}} /></template>);

      assert
        .dom("li.d-select__chip")
        .exists({ count: 1 }, "the chip is a list item, not a button");
      assert
        .dom("ul.d-select__chip-list")
        .hasAttribute("aria-label", /.+/, "the chips are a labelled list");

      const removeButton = find(".d-select__chip .d-select__chip-remove");
      assert
        .dom(removeButton)
        .hasTagName("button", "removal is a dedicated inner button");

      const ids = removeButton.getAttribute("aria-labelledby").split(" ");
      assert.strictEqual(
        ids.length,
        2,
        "the button is named by two referenced nodes"
      );
      assert
        .dom(`#${ids[0]}`)
        .hasText(
          "Apple",
          "the first referenced node is the chip label (item-first)"
        );
      assert
        .dom(`#${ids[1]}`)
        .hasText(
          "Press Backspace or Delete to remove",
          "the second is the removal hint, so the name reads 'Apple, Press Backspace or Delete to remove'"
        );
    });

    test("a chip whose value contains a space still names its remove button", async function (assert) {
      const spacedItems = [{ id: "bug fix", name: "Bug fix" }];
      await render(
        <template>
          <DefaultHost
            @multiple={{true}}
            @options={{spacedItems}}
            @value={{array "bug fix"}}
          />
        </template>
      );

      const labelledby = find(".d-select__chip-remove").getAttribute(
        "aria-labelledby"
      );
      assert.strictEqual(
        labelledby.split(" ").length,
        2,
        "ids are minted from the index, so a spaced value does not tokenize the IDREF list"
      );
      labelledby.split(" ").forEach((id) => {
        assert
          .dom(`#${CSS.escape(id)}`)
          .exists(`the referenced node #${id} resolves`);
      });
    });

    test("uses default labels when presentation blocks are omitted", async function (assert) {
      await render(
        <template>
          <DefaultHost @multiple={{true}} @value={{array 1 2}} />
        </template>
      );

      assert
        .dom(".d-select__chip")
        .exists({ count: 2 }, "one fallback chip renders for each selection");
      assert
        .dom(".d-select__chip:first-child")
        .includesText("Apple", "chips use the selection fallback");

      await click(".d-select__input");
      assert
        .dom("[role='option']")
        .exists({ count: 3 }, "selected items stay in the list");
      assert
        .dom("[role='option'][aria-selected='true']")
        .exists({ count: 2 }, "the two selected rows are flagged");
      assert
        .dom("[role='option'][aria-selected='false']")
        .hasText("Cherry pie", "the unselected row uses the item fallback");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | multi value coercion",
  function (hooks) {
    setupRenderingTest(hooks);

    test("coerces held string ids when adding a native-id item and aligns the payload with them", async function (assert) {
      const onChange = sinon.spy();
      await render(
        <template>
          <MultiValueCoercionHost @onChange={{onChange}} @value={{array "1"}} />
        </template>
      );

      await click(".d-select__input");
      await click(optionWithText("Banana"));

      assert.strictEqual(onChange.callCount, 1, "the selection emits once");
      const [emittedValue, payloadItems] = onChange.firstCall.args;
      assert.deepEqual(
        emittedValue,
        [1, 2],
        "the held string id and native picked id are emitted as native ids"
      );
      assert.deepEqual(
        emittedValue.map((id) => typeof id),
        ["number", "number"],
        "every emitted id has the source item's runtime type"
      );
      assert.true(
        emittedValue.every(Number.isInteger),
        "every emitted numeric id remains an integer"
      );
      assert.deepEqual(
        payloadItems,
        [ITEMS[0], ITEMS[1]],
        "the payload contains the items resolved for the emitted value"
      );
      assert.deepEqual(
        payloadItems.map((item) => item.id),
        emittedValue,
        "payload item ids line up positionally with the coerced value"
      );
      assert.true(
        payloadItems.every((item) => Number.isInteger(item.id)),
        "payload ids retain their native numeric type"
      );
    });

    test("coerces the remaining ids when deselecting", async function (assert) {
      const onChange = sinon.spy();
      await render(
        <template>
          <MultiValueCoercionHost
            @onChange={{onChange}}
            @value={{array "1" "2"}}
          />
        </template>
      );

      await click(".d-select__chip .d-select__chip-remove");

      assert.strictEqual(onChange.callCount, 1, "the deselection emits once");
      const emittedValue = onChange.firstCall.args[0];
      assert.deepEqual(
        emittedValue,
        [2],
        "deselecting emits the remaining resolved id in its native form"
      );
      assert.strictEqual(
        typeof emittedValue[0],
        "number",
        "the remaining id has the source item's runtime type"
      );
      assert.true(
        Number.isInteger(emittedValue[0]),
        "the remaining numeric id is an integer"
      );
    });

    test("preserves unresolved ids unchanged and in order", async function (assert) {
      const onChange = sinon.spy();
      await render(
        <template>
          <MultiValueCoercionHost
            @onChange={{onChange}}
            @value={{array "999" "1"}}
          />
        </template>
      );

      await click(".d-select__input");
      await click(optionWithText("Banana"));

      assert.strictEqual(onChange.callCount, 1, "the selection emits once");
      const emittedValue = onChange.firstCall.args[0];
      assert.deepEqual(
        emittedValue,
        ["999", 1, 2],
        "the unresolved id stays first while resolved ids use native values"
      );
      assert.deepEqual(
        emittedValue.map((id) => typeof id),
        ["string", "number", "number"],
        "only ids resolved from source items are coerced"
      );
      assert.true(
        emittedValue.slice(1).every(Number.isInteger),
        "the resolved numeric ids remain integers"
      );
    });

    test("keeps value coercion scoped to multi-select", async function (assert) {
      const singleOnChange = sinon.spy();
      const multiOnChange = sinon.spy();
      await render(
        <template>
          <DSelect
            @onChange={{singleOnChange}}
            @options={{ITEMS}}
            @texts={{hash placeholder="Pick one"}}
            @value="1"
          />
          <MultiValueCoercionHost
            @onChange={{multiOnChange}}
            @value={{array "1"}}
          />
        </template>
      );

      const [singleController, multiController] = findAll("[role='combobox']");
      await click(singleController);
      await click(optionWithText("Banana"));

      assert.strictEqual(
        singleOnChange.callCount,
        1,
        "the single selection emits once"
      );
      const singleValue = singleOnChange.firstCall.args[0];
      assert.strictEqual(
        singleValue,
        2,
        "single-select continues to emit the picked item's native id"
      );
      assert.strictEqual(
        typeof singleValue,
        "number",
        "single-select emits a scalar with the native runtime type"
      );
      assert.true(
        Number.isInteger(singleValue),
        "the emitted single-select id remains an integer"
      );

      await click(multiController);
      await click(optionWithText("Banana"));

      assert.strictEqual(
        multiOnChange.callCount,
        1,
        "the multi selection emits once"
      );
      const multiValue = multiOnChange.firstCall.args[0];
      assert.deepEqual(
        multiValue,
        [1, 2],
        "multi-select applies native-id coercion to its emitted array"
      );
      assert.deepEqual(
        multiValue.map((id) => typeof id),
        ["number", "number"],
        "multi-select emits native runtime types without changing single-select shape"
      );
    });

    test("communicates a coerced change without mutating the bound value", async function (assert) {
      const boundValue = ["1"];
      const onChange = sinon.spy();
      await render(
        <template>
          <MultiValueCoercionHost
            @onChange={{onChange}}
            @value={{boundValue}}
          />
        </template>
      );

      await click(".d-select__input");
      await click(optionWithText("Banana"));

      assert.strictEqual(onChange.callCount, 1, "the selection emits once");
      const [emittedValue, , valueAtOnChange] = onChange.firstCall.args;
      assert.deepEqual(
        emittedValue,
        [1, 2],
        "onChange communicates the coerced next value"
      );
      assert.deepEqual(
        valueAtOnChange,
        ["1"],
        "the host still owns the original bound value when onChange begins"
      );
      assert.deepEqual(
        boundValue,
        ["1"],
        "the engine never mutates the array supplied as @value"
      );
      assert.strictEqual(
        typeof boundValue[0],
        "string",
        "the original bound id retains its runtime type"
      );
      assert
        .dom(".d-select__chip")
        .exists(
          { count: 2 },
          "the host displays the next value only after accepting onChange"
        );
    });

    test("coerces values emitted through the control", async function (assert) {
      let control;
      const onChange = sinon.spy();
      extendSelects((selects) =>
        selects.forKind("test-multi-value-coercion", (spec) =>
          spec.content((items) => [
            selectOption(
              { id: "capture", name: "Capture control" },
              { onSelect: (_record, handle) => (control = handle) }
            ),
            ...items,
          ])
        )
      );

      await render(
        <template>
          <MultiValueCoercionHost @onChange={{onChange}} @value={{array "1"}} />
        </template>
      );
      await click(".d-select__input");
      await click(optionWithText("Capture control"));

      assert.notStrictEqual(
        control,
        undefined,
        "the action row exposes the control"
      );
      control.select(ITEMS[1]);
      await settled();

      assert.strictEqual(
        onChange.callCount,
        1,
        "the control selection emits once"
      );
      const emittedValue = onChange.firstCall.args[0];
      assert.deepEqual(
        emittedValue,
        [1, 2],
        "the control emits held and picked ids in their native source types"
      );
      assert.deepEqual(
        emittedValue.map((id) => typeof id),
        ["number", "number"],
        "the control emission contains only native-typed resolved ids"
      );
      assert.true(
        emittedValue.every(Number.isInteger),
        "the control emission retains integer ids"
      );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | chip keys, control variants",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a static trigger's chips are display-only", async function (assert) {
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @options={{ITEMS}}
            @value={{array 1 2}}
            @variant="static"
          />
        </template>
      );

      assert
        .dom(".d-select__chip")
        .exists({ count: 2 }, "the held values render as chips");
      assert
        .dom(".d-select__trigger button.d-select__chip-remove")
        .doesNotExist(
          "no remove buttons are nested in the select-only combobox"
        );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | multi checkbox indicator",
  function (hooks) {
    setupRenderingTest(hooks);

    test("multi rows draw a box, and only a selected row shows its tick", async function (assert) {
      await render(
        <template>
          <DefaultHost @multiple={{true}} @value={{array 1}} />
        </template>
      );
      await click("[role='combobox']");

      const tick = (state) =>
        find(
          `[role='option'][aria-selected='${state}'] .d-select__option-selected-icon .d-icon-far-square-check`
        );
      assert
        .dom("[role='option'][aria-selected='false'] .d-icon-far-square")
        .exists("an unselected row draws an empty box rather than a gap");
      assert.strictEqual(
        getComputedStyle(tick(true)).opacity,
        "1",
        "the selected row shows its tick"
      );
      assert.strictEqual(
        getComputedStyle(tick(false)).opacity,
        "0",
        "an unselected row hides its tick"
      );
      assert
        .dom(".d-select__option-selected-icon svg")
        .hasAttribute(
          "aria-hidden",
          "true",
          "the glyphs stay hidden from assistive tech, leaving aria-selected as the state channel"
        );

      const row = find("[role='option'][aria-selected='false']");
      const unselected = tick(false);
      await click(row);
      assert.dom(row).hasAttribute("aria-selected", "true");
      assert.strictEqual(
        row.querySelector(".d-icon-far-square-check"),
        unselected,
        "selecting a row keeps its tick, so the tick can animate in and out"
      );
      assert.strictEqual(getComputedStyle(unselected).opacity, "1");
    });

    test("a consumer @selectedIcon keeps its show-when-selected behaviour", async function (assert) {
      await render(
        <template>
          <DSelect
            @identifier="test-select"
            @multiple={{true}}
            @options={{ITEMS}}
            @selectedIcon="star"
            @value={{array 1}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom(".d-select__option-selected-icon.--checkbox")
        .doesNotExist("a supplied glyph is not replaced by the checkbox pair");
      assert
        .dom("[role='option'][aria-selected='true'] .d-icon-star")
        .exists("the supplied glyph still marks the selection");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | multi placeholder",
  function (hooks) {
    setupRenderingTest(hooks);

    const FRUITS = [
      { id: 1, name: "Apple" },
      { id: 2, name: "Banana" },
    ];
    const TRIGGER = ".d-select__trigger";

    test("an empty mobile multi shows its placeholder, or the default text without one, and a held value replaces it", async function (assert) {
      forceMobile();
      const empty = [];

      for (const { name, texts, expected } of [
        {
          name: "with a placeholder",
          texts: { placeholder: "Pick fruit" },
          expected: "Pick fruit",
        },
        {
          name: "without a placeholder",
          texts: undefined,
          expected: i18n("d_select.add_placeholder"),
        },
      ]) {
        await render(
          <template>
            <DSelect
              @multiple={{true}}
              @options={{FRUITS}}
              @texts={{texts}}
              @value={{empty}}
            />
          </template>
        );

        assert
          .dom(`${TRIGGER} .d-select__placeholder`)
          .hasText(expected, `${name}: the trigger says what to do`);
      }

      const held = [1];
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @options={{FRUITS}}
            @texts={{hash placeholder="Pick fruit"}}
            @value={{held}}
          />
        </template>
      );

      assert.dom(".d-select__chip").exists("a held value shows its chip");
      assert
        .dom(`${TRIGGER} .d-select__placeholder`)
        .doesNotExist("and no placeholder sits beside it");
    });

    test("an empty desktop button or static multi shows its placeholder, and a typeahead keeps it on the input, once", async function (assert) {
      const empty = [];

      for (const variant of ["button", "static"]) {
        await render(
          <template>
            <DSelect
              @multiple={{true}}
              @options={{FRUITS}}
              @texts={{hash placeholder="Pick fruit"}}
              @value={{empty}}
              @variant={{variant}}
            />
          </template>
        );

        assert
          .dom(`${TRIGGER} .d-select__placeholder`)
          .hasText("Pick fruit", `${variant}: the trigger shows it`);
      }

      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @options={{FRUITS}}
            @texts={{hash placeholder="Pick fruit"}}
            @value={{empty}}
          />
        </template>
      );

      assert
        .dom(`${TRIGGER} [role='combobox']`)
        .hasAttribute("placeholder", "Pick fruit", "the input carries it");
      assert
        .dom(`${TRIGGER} .d-select__placeholder`)
        .doesNotExist("with no second copy beside it");
    });
  }
);

/** A promise whose settlement the test controls. */
function deferred() {
  let resolve, reject;
  const promise = new Promise((done, fail) => {
    resolve = done;
    reject = fail;
  });
  return { promise, resolve, reject };
}

/** Dispatches a paste carrying `text` on the element. */
function paste(selector, text) {
  const data = new DataTransfer();
  data.setData("text", text);
  data.setData("text/plain", text);
  const event = new ClipboardEvent("paste", {
    clipboardData: data,
    bubbles: true,
    cancelable: true,
  });
  find(selector).dispatchEvent(event);
  return event;
}

const FRUIT = [
  { id: 1, name: "Apple" },
  { id: 2, name: "Banana" },
  { id: 3, name: "Cherry" },
  selectOption({ id: 4, name: "Damson" }, { disabled: true }),
];

/** Renders a multi-select over FRUIT with the given arguments. */
function renderFruit({
  extraOptions,
  onChange,
  parsePaste,
  value = [],
  variant,
} = {}) {
  return render(
    <template>
      <DSelect
        @extraOptions={{extraOptions}}
        @multiple={{true}}
        @onChange={{onChange}}
        @options={{FRUIT}}
        @parsePaste={{parsePaste}}
        @value={{value}}
        @variant={{variant}}
      />
    </template>
  );
}

/** The option whose text includes `name`. */
function optionNamed(name) {
  return findAll("[role='option']").find((row) =>
    row.textContent.includes(name)
  );
}

/** An action row that hands `batch` to `control.selectMany`. */
function bulkRow(batch) {
  return () => [
    selectOption(
      { id: "bulk", name: "Add several" },
      {
        onSelect(_record, control) {
          control.selectMany?.(batch);
        },
      }
    ),
  ];
}

module(
  "Integration | ui-kit | select | DSelect | multi bulk add",
  function (hooks) {
    setupRenderingTest(hooks);

    test("selectMany adds a batch in one change", async function (assert) {
      const onChange = sinon.spy();
      const extraOptions = bulkRow([FRUIT[0], FRUIT[1], FRUIT[2]]);

      await renderFruit({ extraOptions, onChange, variant: "button" });
      await dSelect().open();
      await dSelect().selectByName("Add several");

      assert.true(onChange.calledOnce, "one emit");
      assert.deepEqual(onChange.lastCall.args[0], [1, 2, 3]);
    });

    test("selectMany stops at the cap and says what was left out", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      const onChange = sinon.spy();
      const extraOptions = bulkRow([FRUIT[1], FRUIT[2]]);

      await render(
        <template>
          <A11yLiveRegions />
          <DSelect
            @extraOptions={{extraOptions}}
            @maximum={{2}}
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{FRUIT}}
            @value={{array 1}}
            @variant="button"
          />
        </template>
      );
      await dSelect().open();
      await dSelect().selectByName("Add several");

      assert.deepEqual(
        onChange.lastCall.args[0],
        [1, 2],
        "truncated to the cap"
      );
      const polite = find("#a11y-announcements-polite").textContent;
      assert.true(/1 added/.test(polite), `reports the addition: ${polite}`);
      assert.true(/1 not added/.test(polite), `reports the skip: ${polite}`);
    });

    test("a batch that adds nothing still cancels an older update", async function (assert) {
      const gate = deferred();
      const onChange = sinon.spy();
      const extraOptions = () => [
        selectOption(
          { id: "slow", name: "Slow add" },
          {
            onSelect(_record, control) {
              control.update(async (scope) => {
                await gate.promise;
                scope.select(FRUIT[2]);
              });
            },
          }
        ),
        selectOption(
          { id: "bulk", name: "Add held" },
          {
            onSelect(_record, control) {
              control.selectMany?.([FRUIT[0]]);
            },
          }
        ),
      ];

      await renderFruit({
        extraOptions,
        onChange,
        value: [1],
        variant: "button",
      });
      await dSelect().open();
      try {
        optionNamed("Slow add").click();
        optionNamed("Add held").click();
      } finally {
        gate.resolve();
        await settled();
      }

      assert.true(onChange.notCalled, "the newer, empty intent wins");
    });

    for (const [answer, wrap] of [
      ["a list", (list) => list],
      ["a promise", (list) => Promise.resolve(list)],
      ["an RSVP promise", (list) => RsvpPromise.resolve(list)],
    ]) {
      test(`a parsed paste adds every item and clears the query, given ${answer}`, async function (assert) {
        const onChange = sinon.spy();
        const parsePaste = (text) =>
          text.includes("|")
            ? wrap(
                text
                  .split("|")
                  .map((name) => FRUIT.find((f) => f.name === name))
              )
            : null;

        await renderFruit({ onChange, parsePaste });
        await click("[role='combobox']");
        await fillIn("[role='combobox']", "x");
        const event = paste("[role='combobox']", "Apple|Cherry");
        await settled();

        assert.true(event.defaultPrevented, "the paste is consumed");
        assert.true(onChange.calledOnce);
        assert.deepEqual(onChange.lastCall.args[0], [1, 3]);
        assert.dom("[role='combobox']").hasValue("", "the query is cleared");
      });
    }

    test("the open list shows as loading while a paste resolves, so no row can be picked", async function (assert) {
      const parsed = deferred();
      const onChange = sinon.spy();
      const parsePaste = () => parsed.promise;

      await renderFruit({ onChange, parsePaste, variant: "button" });
      await dSelect().open();
      try {
        paste(".d-select__filter", "Apple|Cherry");
        await waitFor(".d-select__listbox.--loading", { timeout: 2000 });
        assert
          .dom("[role='option']")
          .doesNotExist("the rows give way to loading placeholders");
        assert
          .dom(".d-select__listbox.--loading")
          .hasAttribute("aria-busy", "true");
        find(".d-select__filter").dispatchEvent(
          new KeyboardEvent("keydown", {
            key: "Enter",
            bubbles: true,
            cancelable: true,
          })
        );
      } finally {
        parsed.resolve([FRUIT[0], FRUIT[2]]);
        await settled();
      }

      assert.deepEqual(
        onChange.args.map(([value]) => value),
        [[1, 3]],
        "only the paste lands"
      );
      assert.dom("[role='option']").exists("the rows come back");
    });

    test("a rejected paste changes nothing and brings the rows back", async function (assert) {
      const parsed = deferred();
      const onChange = sinon.spy();
      const parsePaste = () => parsed.promise;

      await renderFruit({ onChange, parsePaste, variant: "button" });
      await dSelect().open();
      paste(".d-select__filter", "Apple|Cherry");
      await waitFor(".d-select__listbox.--loading", { timeout: 2000 });
      parsed.reject(new Error("parse failed"));
      await settled();

      assert.true(onChange.notCalled, "nothing is added");
      assert.dom("[role='option']").exists("the rows come back");
    });

    test("typing while a paste resolves keeps the list loading and the typed text", async function (assert) {
      const parsed = deferred();
      const onChange = sinon.spy();
      const parsePaste = () => parsed.promise;

      await renderFruit({ onChange, parsePaste, variant: "button" });
      await dSelect().open();
      try {
        paste(".d-select__filter", "Apple|Cherry");
        await waitFor(".d-select__listbox.--loading", { timeout: 2000 });
        const input = find(".d-select__filter");
        input.value = "Ban";
        input.dispatchEvent(new Event("input", { bubbles: true }));
        await new Promise((done) => setTimeout(done, 0));
        assert
          .dom("[role='option']")
          .doesNotExist("the typed query's rows stay hidden");
      } finally {
        parsed.resolve([FRUIT[0], FRUIT[2]]);
        await settled();
      }

      assert.deepEqual(onChange.lastCall.args[0], [1, 3]);
      assert.dom(".d-select__filter").hasValue("Ban", "the typed text stays");
      assert.dom(optionNamed("Banana")).exists("its rows show once it lands");
    });

    test("typing while a single select's paste resolves keeps the list open and the typed text", async function (assert) {
      const parsed = deferred();
      const onChange = sinon.spy();
      const parsePaste = () => parsed.promise;

      await render(
        <template>
          <DSelect
            @onChange={{onChange}}
            @options={{FRUIT}}
            @parsePaste={{parsePaste}}
            @variant="button"
          />
        </template>
      );
      await dSelect().open();
      try {
        paste(".d-select__filter", "Apple");
        await waitFor(".d-select__listbox.--loading", { timeout: 2000 });
        const input = find(".d-select__filter");
        input.value = "Ban";
        input.dispatchEvent(new Event("input", { bubbles: true }));
        await new Promise((done) => setTimeout(done, 0));
      } finally {
        parsed.resolve([FRUIT[0]]);
        await settled();
      }

      assert.strictEqual(onChange.lastCall?.args[0], 1, "the paste lands");
      assert.dom(".d-select__filter").hasValue("Ban", "the typed text stays");
      assert.dom(optionNamed("Banana")).exists("the list stays open");
    });

    test("held chips stay while a paste resolves, followed by one placeholder", async function (assert) {
      const parsed = deferred();
      const parsePaste = () => parsed.promise;
      const held = [2];

      await renderFruit({ parsePaste, value: held });
      try {
        paste("[role='combobox']", "Apple|Cherry");
        await waitFor(".d-select__pending-icon", { timeout: 2000 });
        assert
          .dom(".d-select__chip")
          .exists({ count: 2 }, "the held chip and one placeholder");
        assert
          .dom(".d-select__chip:first-child .d-select__chip-label")
          .hasText("Banana", "the held chip is still drawn");
        assert
          .dom(".d-select__chip.--loading:last-child .d-skeleton")
          .exists("the placeholder comes after it, marked as loading");
      } finally {
        parsed.resolve([FRUIT[0], FRUIT[2]]);
        await settled();
      }
    });

    test("removing a chip while a paste resolves cancels the paste", async function (assert) {
      const parsed = deferred();
      const onChange = sinon.spy();
      const parsePaste = () => parsed.promise;
      const held = [2];

      await renderFruit({ onChange, parsePaste, value: held });
      try {
        paste("[role='combobox']", "Apple|Cherry");
        await waitFor(".d-select__pending-icon", { timeout: 2000 });
        find(".d-select__chip-remove").click();
      } finally {
        parsed.resolve([FRUIT[0], FRUIT[2]]);
        await settled();
      }

      assert.deepEqual(
        onChange.args.map(([value]) => value),
        [[]],
        "only the removal lands"
      );
    });

    test("the button variant's filter takes a parsed paste", async function (assert) {
      const onChange = sinon.spy();
      const parsePaste = (text) =>
        text.split("|").map((name) => FRUIT.find((f) => f.name === name));

      await renderFruit({ onChange, parsePaste, variant: "button" });
      await dSelect().open();
      paste(".d-select__filter", "Apple|Banana");
      await settled();

      assert.deepEqual(onChange.lastCall?.args[0], [1, 2]);
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | default paste",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a paste the select does not parse is left to the browser", async function (assert) {
      for (const { name, multiple, parsePaste, text, declined } of [
        {
          name: "a paste the parser declines is left alone",
          multiple: true,
          parsePaste: () => null,
          text: "Apple",
          declined: "default paste proceeds",
        },
        {
          name: "a single name is pasted as text",
          multiple: true,
          text: "Apple",
          declined: "default paste proceeds",
        },
        {
          name: "a single-select leaves pastes alone",
          multiple: false,
          text: "Apple|Cherry",
          declined: "default paste proceeds",
        },
        {
          name: "a call site's parser replaces the default",
          multiple: true,
          parsePaste: () => null,
          text: "Apple|Cherry",
          declined: "the parser declined it",
        },
      ]) {
        const onChange = sinon.spy();

        await render(
          <template>
            <DSelect
              @multiple={{multiple}}
              @onChange={{onChange}}
              @options={{FRUIT}}
              @parsePaste={{parsePaste}}
              @value={{if multiple (array)}}
              @variant="typeahead"
            />
          </template>
        );
        await click("[role='combobox']");
        const event = paste("[role='combobox']", text);
        await settled();

        assert.false(event.defaultPrevented, `${name}: ${declined}`);
        assert.true(onChange.notCalled, `${name}: nothing is selected`);
      }
    });

    test("a multi-select adds the pipe-separated names it lists, matching labels ignoring case or values", async function (assert) {
      const onChange = sinon.spy();

      await renderFruit({ onChange });
      await click("[role='combobox']");
      await fillIn("[role='combobox']", "x");
      const event = paste("[role='combobox']", "Apple|Cherry");
      await settled();

      assert.true(event.defaultPrevented, "the paste is consumed");
      assert.deepEqual(onChange.lastCall.args[0], [1, 3]);
      assert.dom("[role='combobox']").hasValue("", "the query is cleared");

      const matched = sinon.spy();
      await renderFruit({ onChange: matched });
      await click("[role='combobox']");
      paste("[role='combobox']", "apple|3");
      await settled();
      assert.deepEqual(
        matched.lastCall.args[0],
        [1, 3],
        "a pasted name matches a label ignoring case, or a value"
      );
    });

    test("a name the select doesn't list is skipped unless creation is allowed", async function (assert) {
      const onChange = sinon.spy();
      const createOption = (name) => ({ id: `new:${name}`, name });
      const allowCreate = tracked(false);

      await render(
        <template>
          <DSelect
            @allowCreate={{allowCreate.value}}
            @createOption={{createOption}}
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{FRUIT}}
            @value={{(array)}}
          />
        </template>
      );
      await click("[role='combobox']");
      paste("[role='combobox']", "Apple|Kiwi");
      await settled();
      assert.deepEqual(onChange.lastCall.args[0], [1], "Kiwi is skipped");

      allowCreate.value = true;
      await settled();
      paste("[role='combobox']", "Cherry|Kiwi");
      await settled();
      assert.deepEqual(
        onChange.lastCall.args[0],
        [3, "new:Kiwi"],
        "Kiwi is created"
      );
    });

    test("a server source matches the rows it has loaded", async function (assert) {
      const onChange = sinon.spy();
      const load = async () => FRUIT;

      await render(
        <template>
          <DSelect
            @load={{load}}
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{(array)}}
          />
        </template>
      );
      await click("[role='combobox']");
      paste("[role='combobox']", "Banana|Cherry");
      await settled();

      assert.deepEqual(onChange.lastCall.args[0], [2, 3]);
    });
  }
);

/** A controlled multi host for the strip tests. */
class StripHost extends Component {
  @tracked value = this.args.value ?? [];

  @action
  onChange(value) {
    this.args.onChange?.(value);
    this.value = value;
  }

  <template>
    <A11yLiveRegions />
    <DSelect
      @multiple={{@multiple}}
      @onChange={{this.onChange}}
      @options={{ITEMS}}
      @texts={{hash ariaLabel="Fruit"}}
      @value={{this.value}}
      @variant={{@variant}}
    />
  </template>
}

const MODAL = ".fk-d-menu-modal";

/** An element's accessible name from aria-labelledby, aria-label or its text. */
function accessibleName(element) {
  const ids = element?.getAttribute("aria-labelledby");
  if (ids) {
    return ids
      .split(/\s+/)
      .map((id) => document.getElementById(id)?.textContent.trim() ?? "")
      .join(" ")
      .trim();
  }
  return (
    element?.getAttribute("aria-label") ??
    element?.textContent ??
    ""
  ).trim();
}

/** Whether `first` precedes `second` in document order. */
function isBefore(first, second) {
  const range = document.createRange();
  range.setStartBefore(first);
  return range.comparePoint(second, 0) === 1;
}

/** The panel field's remove buttons, in held order. */
function fieldChipButtons() {
  return findAll(`${MODAL} .d-select__chips .d-select__chip-remove`);
}

function stripButtons() {
  return findAll(`${MODAL} .d-select__strip button`);
}

module(
  "Integration | ui-kit | select | DSelect | selection strip",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      forceMobile();
    });

    test("the mobile modal's search field lines up with the rows' content", async function (assert) {
      for (const [kind, multiple, field] of [
        ["multiple", true, ".d-select__chips"],
        ["single", false, ".d-select__search"],
      ]) {
        await render(
          <template>
            <StripHost @multiple={{multiple}} @variant="button" />
          </template>
        );
        await click(".d-select__trigger");

        const box = find(`${MODAL} ${field}`).getBoundingClientRect();
        const option = find(`${MODAL} .d-select__option`);
        const row = option.getBoundingClientRect();
        const style = getComputedStyle(option);
        // The test container is scaled, so rects and computed padding differ by that factor.
        const scale = row.width / option.offsetWidth;
        const start = parseFloat(style.paddingLeft) * scale;
        const end = parseFloat(style.paddingRight) * scale;
        assert.true(
          Math.abs(box.left - (row.left + start)) < 1,
          `${kind}: left edge ${box.left} vs ${row.left} + ${start}`
        );
        assert.true(
          Math.abs(box.right - (row.right - end)) < 1,
          `${kind}: right edge ${box.right} vs ${row.right} - ${end}`
        );
      }
    });

    test("the mobile modal lists held items inside the field", async function (assert) {
      await render(
        <template>
          <StripHost @multiple={{true}} @value={{array 1 2}} />
        </template>
      );
      await click(".d-select__trigger");

      const strip = find(`${MODAL} .d-select__chips`);
      assert.dom(strip).exists("a multi-select shows its field in the modal");
      assert
        .dom(strip.matches("ul") ? strip : strip.querySelector("ul"))
        .hasAttribute("aria-label", "Selected items");
      const names = fieldChipButtons().map(accessibleName);
      assert.strictEqual(names.length, 2, "one remove button per held item");
      assert.true(
        names[0].startsWith("Apple"),
        `named for its item: ${names[0]}`
      );
      assert.true(names[1].startsWith("Banana"), `in held order: ${names[1]}`);

      const input = find(`${MODAL} .d-select__filter`);
      const listbox = find(`${MODAL} [role='listbox']`);
      assert.true(strip.contains(input), "the input is inside the field");
      assert.true(
        isBefore(strip.querySelector(".d-select__chip-list"), input),
        "chips come before the query input"
      );
      assert.true(isBefore(strip, listbox), "and before the list");
    });

    test("the field is one tab stop with arrow-roving chips", async function (assert) {
      await render(
        <template>
          <StripHost @multiple={{true}} @value={{array 1 2 3}} />
        </template>
      );
      await click(".d-select__trigger");

      const buttons = fieldChipButtons();
      assert.deepEqual(
        buttons.map((button) => button.tabIndex),
        [-1, -1, -1],
        "chip buttons are not tab stops"
      );
      buttons[0].focus();
      await triggerKeyEvent(buttons[0], "keydown", "ArrowRight");
      assert.strictEqual(
        document.activeElement,
        fieldChipButtons()[1],
        "ArrowRight moves to the next chip"
      );
    });

    test("Delete removes a chip, announces it and keeps focus in the field", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      const onChange = sinon.spy();
      await render(
        <template>
          <StripHost
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{array 1 2 3}}
          />
        </template>
      );
      await click(".d-select__trigger");

      fieldChipButtons()[1].focus();
      await triggerKeyEvent(fieldChipButtons()[1], "keydown", "Delete");

      assert.deepEqual(onChange.lastCall?.args[0], [1, 3], "Banana is removed");
      assert
        .dom("#a11y-announcements-polite")
        .includesText("Removed Banana", "the removal is announced");
      assert.true(
        accessibleName(document.activeElement).startsWith("Apple"),
        "focus moves to the previous chip"
      );
    });

    test("removing the first chip focuses the next one", async function (assert) {
      await render(
        <template>
          <StripHost @multiple={{true}} @value={{array 1 2}} />
        </template>
      );
      await click(".d-select__trigger");

      fieldChipButtons()[0].focus();
      await triggerKeyEvent(fieldChipButtons()[0], "keydown", "Backspace");

      assert.true(
        accessibleName(document.activeElement).startsWith("Banana"),
        "focus moves to the next chip"
      );
    });

    test("removing the last held item hands focus to the query input", async function (assert) {
      await render(
        <template><StripHost @multiple={{true}} @value={{array 1}} /></template>
      );
      await click(".d-select__trigger");

      fieldChipButtons()[0].focus();
      await triggerKeyEvent(fieldChipButtons()[0], "keydown", "Delete");

      assert
        .dom(`${MODAL} .d-select__chip`)
        .doesNotExist("the final chip goes away");
      assert.strictEqual(
        document.activeElement,
        find(`${MODAL} .d-select__filter`),
        "focus lands on the query input, never the body"
      );
    });

    test("in the static modal, removing the last item focuses the list", async function (assert) {
      await render(
        <template>
          <StripHost @multiple={{true}} @value={{array 1}} @variant="static" />
        </template>
      );
      await click(".d-select__trigger");

      stripButtons()[0].focus();
      await triggerKeyEvent(stripButtons()[0], "keydown", "Delete");

      assert.notStrictEqual(
        document.activeElement,
        document.body,
        "never the body"
      );
      assert.true(
        Boolean(document.activeElement?.closest(`${MODAL} [role='listbox']`)),
        "focus lands in the list"
      );
    });

    test("a pointer removal works and the field follows the value", async function (assert) {
      const onChange = sinon.spy();
      await render(
        <template>
          <StripHost
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{array 1 2}}
          />
        </template>
      );
      await click(".d-select__trigger");
      await click(fieldChipButtons()[0]);

      assert.deepEqual(onChange.lastCall?.args[0], [2]);
      assert.strictEqual(fieldChipButtons().length, 1);
    });

    test("a single select, or a multi-select holding nothing, has no strip", async function (assert) {
      for (const { name, multiple, value } of [
        { name: "single", multiple: undefined, value: 1 },
        { name: "empty multiple", multiple: true, value: undefined },
      ]) {
        await render(
          <template>
            <StripHost @multiple={{multiple}} @value={{value}} />
          </template>
        );
        await click(".d-select__trigger");

        assert
          .dom(`${MODAL} .d-select__strip`)
          .doesNotExist(`${name}: there is no strip`);
      }
    });

    test("the mobile modal is named after the field", async function (assert) {
      await render(<template><StripHost @multiple={{true}} /></template>);
      await click(".d-select__trigger");

      assert
        .dom(MODAL)
        .hasAttribute("aria-label", "Fruit", "the dialog has a name");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | Escape focus",
  function (hooks) {
    setupRenderingTest(hooks);

    test("Escape from a panel control returns focus to the typeahead input", async function (assert) {
      await render(
        <template>
          <DSelect @options={{ITEMS}}>
            <:footer>
              <button class="test-footer-btn" type="button">Act</button>
            </:footer>
          </DSelect>
        </template>
      );
      await click("[role='combobox']");
      find(".test-footer-btn").focus();
      await triggerKeyEvent(".test-footer-btn", "keydown", "Escape");

      assert.dom("[role='listbox']").doesNotExist("the panel closes");
      assert.strictEqual(
        document.activeElement,
        find("[role='combobox']"),
        "focus returns to the input, not the body"
      );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | field ownership",
  function (hooks) {
    setupRenderingTest(hooks);

    test("trigger chips use the logical previous key, which their hint names", async function (assert) {
      const root = document.documentElement;
      root.classList.add("rtl");
      try {
        await render(
          <template>
            <div dir="rtl"><MultiHost @value={{array 1 2}} /></div>
          </template>
        );
        assert
          .dom(".d-select__chip-list")
          .hasAttribute("role", "list", "the chips say they are a list");
        const input = find(".d-select__input");
        const hints = input
          .getAttribute("aria-describedby")
          .split(" ")
          .map((id) => document.getElementById(id)?.textContent.trim());
        assert.true(
          hints.includes(i18n("d_select.chips_hint_rtl")),
          "the hint names the Right arrow"
        );
        await focus(input);
        input.setSelectionRange(0, 0);
        await triggerKeyEvent(input, "keydown", "ArrowRight");
        assert
          .dom(document.activeElement)
          .hasClass("d-select__chip-remove", "RTL entry reaches a chip");
      } finally {
        root.classList.remove("rtl");
      }
    });

    test("Tab in either direction leaves trigger chips through the input", async function (assert) {
      await render(<template><MultiHost @value={{array 1 2}} /></template>);
      const input = find(".d-select__input");
      for (const shiftKey of [false, true]) {
        await focus(findAll(".d-select__chip-remove")[1]);
        const event = new KeyboardEvent("keydown", {
          key: "Tab",
          shiftKey,
          bubbles: true,
          cancelable: true,
        });
        document.activeElement.dispatchEvent(event);
        assert.false(event.defaultPrevented, "the browser owns Tab");
        assert.strictEqual(
          document.activeElement,
          input,
          "Tab continues from the input in either direction"
        );
      }
    });

    test("Tab from the panel's chip field leaves the popup like inline content", async function (assert) {
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @options={{ITEMS}}
            @panelChips={{true}}
            @value={{array 1}}
            @variant="button"
          />
          <button class="test-after" type="button">After</button>
        </template>
      );
      await click(".d-select__trigger");
      await focus(".d-select__panel .d-select__filter");
      const event = new KeyboardEvent("keydown", {
        key: "Tab",
        bubbles: true,
        cancelable: true,
      });
      document.activeElement.dispatchEvent(event);
      await settled();

      assert
        .dom(".test-after")
        .isFocused("Tab continues after the trigger in the page order");
      assert.dom(".d-select__panel").doesNotExist("leaving closes the popup");
    });

    test("trigger chip focus clears the active row until query navigation resumes", async function (assert) {
      await render(<template><MultiHost @value={{array 1 2}} /></template>);
      await click(".d-select__trigger");
      assert
        .dom(".d-select__option.--active")
        .exists("query navigation has an active row");
      await focus(findAll(".d-select__chip-remove")[1]);
      assert
        .dom(".d-select__option.--active")
        .doesNotExist("a chip is the only active item");
      await triggerKeyEvent(document.activeElement, "keydown", "ArrowRight");
      await triggerKeyEvent(".d-select__input", "keydown", "ArrowDown");
      assert
        .dom(".d-select__option.--active")
        .exists("query navigation resumes");
    });

    test("Delete on a chip that no longer holds focus leaves focus where it is", async function (assert) {
      await render(
        <template>
          <MultiHost @value={{array 1 2 3}} /><button
            class="after-field"
            type="button"
          >After</button>
        </template>
      );
      await focus(findAll(".d-select__chip-remove")[2]);
      const removing = triggerKeyEvent(
        document.activeElement,
        "keydown",
        "Delete"
      );
      find(".after-field").focus();
      await removing;
      await settled();
      assert
        .dom(".d-select__chip")
        .exists({ count: 2 }, "the requested item was removed");
      assert
        .dom(".after-field")
        .isFocused("a late restore cannot reclaim focus");
    });

    test("disabled trigger chips remain focusable and refuse every removal gesture", async function (assert) {
      const onChange = sinon.spy();
      await render(
        <template>
          <DSelect
            @disabled={{true}}
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{ITEMS}}
            @value={{array 1 2}}
          />
        </template>
      );
      const chip = find(".d-select__chip-remove");
      assert.dom(chip).isNotDisabled("a locked chip remains reachable");
      assert.dom(chip).hasAria("disabled", "true", "removal is unavailable");
      await focus(chip);
      assert.dom(chip).isFocused("the chip can receive focus");
      for (const key of ["Backspace", "Delete", "Enter", " "]) {
        await triggerKeyEvent(chip, "keydown", key);
      }
      await click(chip);
      assert.false(onChange.called, "every removal path respects the lock");
    });

    test("closing right after a chip removal leaves focus on the neighbour chip", async function (assert) {
      await render(<template><MultiHost @value={{array 1 2 3}} /></template>);
      await click(".d-select__trigger");
      const chip = findAll(".d-select__chip-remove")[2];
      await focus(chip);
      chip.dispatchEvent(
        new KeyboardEvent("keydown", {
          key: "Delete",
          bubbles: true,
          cancelable: true,
        })
      );
      document.dispatchEvent(
        new KeyboardEvent("keydown", {
          key: "Escape",
          code: "Escape",
          keyCode: 27,
          bubbles: true,
          cancelable: true,
        })
      );
      await settled();
      assert.dom("[role='listbox']").doesNotExist("the session ended");
      assert.deepEqual(
        findAll(".d-select__chip").map((held) => held.dataset.value),
        ["1", "2"],
        "the focused chip's item was removed"
      );
      assert.strictEqual(
        document.activeElement,
        findAll(".d-select__chip-remove")[1],
        "focus moved to the neighbour chip at removal and stays there, never on the page"
      );
    });

    test("a capped panel wraps the input and keeps the caret and focused chips visible", async function (assert) {
      const items = Array.from({ length: 45 }, (_, id) => ({
        id,
        name: `Held fruit ${id}`,
      }));
      const held = tracked(items.slice(0, 40).map((item) => item.id));
      const change = (next) => (held.value = next);
      await render(
        <template>
          <DSelect
            style="width: 250px"
            @multiple={{true}}
            @onChange={{change}}
            @options={{items}}
            @panelChips={{true}}
            @value={{held.value}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");
      const field = find(".d-select__panel .d-select__chips");
      const input = find(".d-select__filter");
      const firstChip = find(".d-select__panel .d-select__chip-remove");
      assert.true(
        field.scrollHeight > field.clientHeight,
        "the field caps its height"
      );
      assert.true(
        input.offsetWidth >= 8 * parseFloat(getComputedStyle(input).fontSize),
        "the input retains its minimum width"
      );
      assert.true(
        input.offsetTop > firstChip.offsetTop,
        "the caret wraps below the chips"
      );
      assert.true(
        input.getBoundingClientRect().bottom <=
          field.getBoundingClientRect().bottom + 1,
        `the focused caret line is visible: ${JSON.stringify({ scroll: field.scrollTop, height: field.clientHeight, input: input.getBoundingClientRect().toJSON(), field: field.getBoundingClientRect().toJSON(), focused: document.activeElement?.className })}`
      );
      await click(findAll("[role='option'][aria-selected='false']").at(-1));
      assert.true(
        input.getBoundingClientRect().bottom <=
          field.getBoundingClientRect().bottom + 1,
        "a pick that adds a chip keeps the caret line visible"
      );
      await focus(firstChip);
      assert.true(
        firstChip.getBoundingClientRect().top >=
          field.getBoundingClientRect().top - 1,
        "a focused chip scrolls into view"
      );
      await triggerKeyEvent(firstChip, "keydown", "Tab");
      assert.true(
        input.getBoundingClientRect().bottom <=
          field.getBoundingClientRect().bottom + 1,
        "returning to the input reveals the caret"
      );
    });

    test("a mobile search field controls its list before virtual focus is seeded", async function (assert) {
      forceMobile();
      const warn = sinon.spy(console, "warn");
      await render(<template><DSelect @options={{ITEMS}} /></template>);
      await click(".d-select__trigger");
      assert.false(
        warn
          .getCalls()
          .some((call) =>
            String(call.args[0]).includes(
              "does not reach through aria-controls"
            )
          ),
        "virtual focus never points outside the field's controlled list"
      );
    });

    test("helpers remove a selected row where the panel lists held items only as rows", async function (assert) {
      const onChange = sinon.spy();
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{ITEMS}}
            @value={{array 1}}
            @variant="static"
          />
        </template>
      );
      const select = dSelect(".d-select");
      await assert.rejects(
        select.removeSelectedRow(2),
        /selected row for 2 was not found/,
        "an unheld row is not a removal target"
      );
      assert.false(onChange.called, "the unheld row was not selected");

      await select.removeSelectedRow(1);
      assert.true(onChange.calledOnceWith([]), "the held row is deselected");
    });

    test("helpers reject a missing retained strip instead of toggling a server row", async function (assert) {
      const onChange = sinon.spy();
      const load = async () => ITEMS;
      const resolveValues = () => [ITEMS[0]];
      await render(
        <template>
          <DSelect
            @load={{load}}
            @multiple={{true}}
            @onChange={{onChange}}
            @resolveValues={{resolveValues}}
            @value={{array 1}}
            @variant="static"
          />
        </template>
      );
      const select = dSelect(".d-select");
      await select.open();
      find(".d-select__strip").remove();
      await assert.rejects(
        select.remove(1),
        /strip item for 1 was not found/,
        "missing strip markup cannot change the removal model"
      );
      assert.false(onChange.called, "the selected row was not toggled");
    });

    test("helpers reject a missing field chip instead of toggling a row", async function (assert) {
      const onChange = sinon.spy();
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{ITEMS}}
            @panelChips={{true}}
            @value={{array 1}}
            @variant="button"
          />
        </template>
      );
      const select = dSelect(".d-select");
      await assert.rejects(
        select.remove(2),
        /panel field chip for 2 was not found/,
        "an unheld option is not a removal target"
      );
      assert.false(onChange.called, "no row was accidentally selected");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | action rows",
  function (hooks) {
    setupRenderingTest(hooks);

    const ROWS = [
      selectOption({ id: "act", name: "Run an action" }, { onSelect() {} }),
      { id: 1, name: "Apple" },
    ];

    test("action rows carry no selection marker in a multi- or single-select", async function (assert) {
      for (const { name, multiple, value } of [
        { name: "multi-select", multiple: true, value: undefined },
        { name: "single-select", multiple: undefined, value: 1 },
      ]) {
        await render(
          <template>
            <DSelect
              @multiple={{multiple}}
              @options={{ROWS}}
              @value={{value}}
            />
          </template>
        );
        await click("[role='combobox']");

        assert
          .dom(
            "[role='option'][data-value='act'] .d-select__option-selected-icon"
          )
          .doesNotExist(
            `${name}: an action never becomes a value, so it has no checkbox`
          );
        assert
          .dom(
            "[role='option'][data-value='1'] .d-select__option-selected-icon"
          )
          .exists(`${name}: an ordinary row keeps its checkbox`);
      }
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | zero-add bulk",
  function (hooks) {
    setupRenderingTest(hooks);

    const PRODUCE = [
      { id: 1, name: "Apple", group: "Fruit" },
      { id: 2, name: "Banana", group: "Fruit" },
      { id: 3, name: "Carrot", group: "Vegetables" },
    ];
    const addGroup = (key, options) =>
      selectOption(
        { id: `all:${key}`, name: `All ${key}` },
        { onSelect: (_record, control) => control.selectMany(options) }
      );

    test("a footer whose group is all held says so and changes nothing", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      const changes = [];
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.change((next) => {
            changes.push("middleware");
            return next();
          })
        )
      );
      const onChange = sinon.spy();

      await render(
        <template>
          <A11yLiveRegions />
          <DSelect
            @groupBy="group"
            @groupFooter={{addGroup}}
            @identifier="zero-add"
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{PRODUCE}}
            @value={{array 1 2}}
            @variant="button"
          />
        </template>
      );
      await dSelect().open();
      await click("[role='option'][data-value='all:Fruit']");

      const polite = find("#a11y-announcements-polite").textContent;
      assert.true(
        polite.includes(i18n("d_select.all_already_selected")),
        `the reader hears why nothing changed: ${polite}`
      );
      assert.true(onChange.notCalled, "the value is unchanged");
      assert.deepEqual(changes, [], "no change middleware runs");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | multi placeholder width",
  function (hooks) {
    setupRenderingTest(hooks);

    const FRUITS = [
      { id: 1, name: "Apple" },
      { id: 2, name: "Banana" },
    ];
    const LONG = "Select at least three more tags from the Required group…";

    function chipsRow() {
      return find(".d-select__trigger .d-select__chips");
    }

    function measured(input) {
      return parseFloat(
        input.style.getPropertyValue("--d-select-placeholder-width")
      );
    }

    test("a short add-more placeholder stays beside the chips", async function (assert) {
      const held = [1];
      await render(
        <template>
          <div style="width: 24em">
            <DSelect @multiple={{true}} @options={{FRUITS}} @value={{held}} />
          </div>
        </template>
      );

      const input = find(".d-select__trigger .d-select__input");
      assert
        .dom(input)
        .hasAttribute("placeholder", i18n("d_select.add_placeholder"));
      assert.strictEqual(
        input.offsetTop,
        find(".d-select__chip").offsetTop,
        "the input shares the chip's row"
      );
    });

    test("a placeholder that does not fit beside the chips takes its own row, whole", async function (assert) {
      const held = [1];
      await render(
        <template>
          <div class="width-host" style="width: 60em">
            <DSelect
              @multiple={{true}}
              @options={{FRUITS}}
              @texts={{hash addMorePlaceholder=LONG}}
              @value={{held}}
            />
          </div>
        </template>
      );

      const host = find(".width-host");
      const input = find(".d-select__trigger .d-select__input");
      const chip = find(".d-select__chip");
      const text = measured(input);
      assert.true(text > 0, "the placeholder's width is measured");
      assert.strictEqual(
        input.offsetTop,
        chip.offsetTop,
        "with room to spare the input stays beside the chip"
      );

      // Leave the row just wider than the text, so it fits alone but not after the chip.
      const frame = host.clientWidth - chipsRow().clientWidth;
      host.style.width = `${Math.ceil(text + frame + chip.offsetWidth / 2)}px`;

      assert.true(
        input.offsetTop > chip.offsetTop,
        "the input moves below the chip"
      );
      const style = getComputedStyle(input);
      const room =
        input.clientWidth -
        parseFloat(style.paddingInlineStart) -
        parseFloat(style.paddingInlineEnd);
      assert.true(
        room >= text,
        `the placeholder fits inside the input (${room}px for ${text}px)`
      );
    });

    test("a placeholder wider than the row is capped at the row", async function (assert) {
      const held = [1];
      const text = `${LONG} ${LONG} ${LONG}`;
      await render(
        <template>
          <div style="width: 16em">
            <DSelect
              @multiple={{true}}
              @options={{FRUITS}}
              @texts={{hash addMorePlaceholder=text}}
              @value={{held}}
            />
          </div>
        </template>
      );

      const input = find(".d-select__trigger .d-select__input");
      const row = chipsRow();
      assert.true(
        measured(input) > row.clientWidth,
        "the text is wider than the row"
      );
      assert.true(
        input.getBoundingClientRect().right <=
          row.getBoundingClientRect().right + 0.5,
        "the input ends inside the row"
      );
      assert.true(
        row.scrollWidth <= row.clientWidth,
        "the row does not overflow sideways"
      );
    });

    test("the measured width follows the placeholder and clears with it", async function (assert) {
      const held = [1];
      const text = tracked("Add…");
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @options={{FRUITS}}
            @texts={{hash addMorePlaceholder=text.value}}
            @value={{held}}
          />
        </template>
      );

      const input = find(".d-select__trigger .d-select__input");
      const short = measured(input);
      assert.true(short > 0, "a short placeholder is measured");

      text.value = LONG;
      await settled();
      assert.true(measured(input) > short, "a longer one measures wider");

      text.value = "";
      await settled();
      assert.false(
        input.hasAttribute("placeholder"),
        "no placeholder is drawn"
      );
      assert.strictEqual(
        input.style.getPropertyValue("--d-select-placeholder-width"),
        "",
        "and no width is kept for it"
      );
    });

    test("a single-select input does not take its placeholder's width", async function (assert) {
      await render(
        <template>
          <div style="width: 24em">
            <DSelect @options={{FRUITS}} @texts={{hash placeholder=LONG}} />
          </div>
        </template>
      );

      assert.strictEqual(
        find(".d-select__trigger .d-select__input").style.getPropertyValue(
          "--d-select-placeholder-width"
        ),
        "",
        "only an input among chips is measured"
      );
    });

    test("the mobile field leaves room for its search icon", async function (assert) {
      forceMobile();
      const held = [1];
      const text = `${LONG} ${LONG} ${LONG} ${LONG}`;
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @options={{FRUITS}}
            @searchIcon="magnifying-glass"
            @texts={{hash addMorePlaceholder=text}}
            @value={{held}}
          />
        </template>
      );
      await click(".d-select__trigger");

      const filter = find(
        ".fk-d-menu-modal .d-select__chips .d-select__filter"
      );
      const icon = find(
        ".fk-d-menu-modal .d-select__chips .d-select__search-icon"
      );
      assert.dom(filter).hasAttribute("placeholder", text);
      assert.true(
        measured(filter) > filter.parentElement.clientWidth,
        "the text is wider than the field's row"
      );
      const field = filter.getBoundingClientRect();
      const glyph = icon.getBoundingClientRect();
      const fieldMiddle = field.top + field.height / 2;
      const glyphMiddle = glyph.top + glyph.height / 2;
      assert.true(
        Math.abs(fieldMiddle - glyphMiddle) < field.height / 2,
        "the icon stays on the field's row"
      );
      assert.true(
        glyph.left >= field.right - 0.5,
        "the icon sits after the field, not on top of it"
      );
      const row = find(".fk-d-menu-modal .d-select__chips");
      assert.true(
        row.scrollWidth <= row.clientWidth,
        "the modal row does not overflow sideways"
      );
    });
  }
);

/** The accessible name a button gets from its `aria-labelledby` targets. */
function labelledName(element) {
  return element
    .getAttribute("aria-labelledby")
    .split(/\s+/)
    .map((id) => document.getElementById(id)?.textContent.trim())
    .join(", ");
}

function chipButton(value) {
  return find(`.d-select__chip[data-value='${value}'] .d-select__chip-remove`);
}

module(
  "Integration | ui-kit | select | DSelect | held values that can't be removed",
  function (hooks) {
    setupRenderingTest(hooks);

    /** A controlled multi select whose value and locked values the test can change. */
    async function renderLocked({
      value = [1, 2],
      locked = [1],
      clearable = false,
    } = {}) {
      const held = tracked(value);
      const locks = tracked(locked);
      const onChange = (next) => (held.value = next);
      await render(
        <template>
          <A11yLiveRegions />
          <DSelect
            @clearMode={{if clearable "button"}}
            @lockedValues={{locks.value}}
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{ITEMS}}
            @value={{held.value}}
          />
        </template>
      );
      return { held, locks };
    }

    test("a locked chip shows a lock, says it can't be removed and ignores clicks", async function (assert) {
      const { held } = await renderLocked();

      assert
        .dom(".d-select__chip[data-value='1']")
        .hasClass("--locked", "the locked chip carries the modifier");
      assert
        .dom(".d-select__chip[data-value='2']")
        .doesNotHaveClass("--locked", "the other chip does not");
      assert
        .dom(chipButton(1))
        .hasAttribute("aria-disabled", "true", "its button is disabled")
        .doesNotHaveAttribute("title", "no tooltip repeats the name");
      assert
        .dom(".d-select__chip[data-value='1'] .d-icon-lock")
        .exists("a lock replaces the remove icon");
      assert
        .dom(".d-select__chip[data-value='1'] .d-icon-xmark")
        .doesNotExist("there is no remove icon");
      assert.strictEqual(
        labelledName(chipButton(1)),
        "Apple, Can't be removed",
        "it is named by its label and the locked hint"
      );
      assert.strictEqual(
        labelledName(chipButton(2)),
        "Banana, Press Backspace or Delete to remove",
        "the other chip keeps the removal hint"
      );

      await click(chipButton(1));
      assert.deepEqual(held.value, [1, 2], "nothing was removed");
      assert.dom(".d-select__chip").exists({ count: 2 });
    });

    test("arrows reach a locked chip, and Backspace or Delete on it change nothing", async function (assert) {
      const { held } = await renderLocked();

      await focus(".d-select__input");
      await triggerKeyEvent(".d-select__input", "keydown", "ArrowLeft");
      assert.strictEqual(
        document.activeElement,
        chipButton(2),
        "the last chip takes focus"
      );
      await triggerKeyEvent(chipButton(2), "keydown", "ArrowLeft");
      assert.strictEqual(
        document.activeElement,
        chipButton(1),
        "the locked chip is reachable"
      );

      for (const key of ["Backspace", "Delete"]) {
        await triggerKeyEvent(chipButton(1), "keydown", key);
        assert.deepEqual(held.value, [1, 2], `${key} removes nothing`);
        assert.strictEqual(
          document.activeElement,
          chipButton(1),
          `focus stays on the locked chip after ${key}`
        );
      }
    });

    test("Backspace on an empty query focuses a locked last chip instead of removing it", async function (assert) {
      const { held } = await renderLocked({ value: [2, 1] });

      await focus(".d-select__input");
      await triggerKeyEvent(".d-select__input", "keydown", "Backspace");

      assert.deepEqual(held.value, [2, 1], "nothing was removed");
      assert.strictEqual(
        document.activeElement,
        chipButton(1),
        "focus moves to the locked chip so its name is read"
      );
    });

    test("Backspace on an empty query still removes an unlocked last chip", async function (assert) {
      const { held } = await renderLocked();

      await focus(".d-select__input");
      await triggerKeyEvent(".d-select__input", "keydown", "Backspace");

      assert.deepEqual(held.value, [1], "the unlocked last value is removed");
    });

    test("Clear all keeps the locked values, then hides with only those left", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      const { held } = await renderLocked({
        value: [1, 2, 3],
        clearable: true,
      });

      await click(".d-select__clear");

      assert.deepEqual(held.value, [1], "only the locked value remains");
      assert
        .dom(".d-select__clear")
        .doesNotExist("nothing removable is left to clear");
      assert
        .dom("#a11y-announcements-polite")
        .includesText("2 removed", "the partial clear counts what it removed");
      assert
        .dom("#a11y-announcements-polite")
        .doesNotIncludeText(
          "Selection cleared",
          "it does not claim the selection is empty"
        );
    });

    test("a partial clear that removes one value names it", async function (assert) {
      disableClearA11yAnnouncementsInTests();
      await renderLocked({ clearable: true });

      await click(".d-select__clear");

      assert
        .dom("#a11y-announcements-polite")
        .includesText("Removed Banana", "the single removal is named");
    });

    test("a held locked row is selected, disabled and described", async function (assert) {
      const { held } = await renderLocked();
      await click(".d-select__input");

      const row = optionWithText("Apple");
      assert
        .dom(row)
        .hasAttribute("aria-selected", "true", "the row stays selected")
        .hasAttribute("aria-disabled", "true", "it can't be toggled off")
        .hasClass("--locked", "it carries the modifier");
      const described = row
        .getAttribute("aria-describedby")
        .split(/\s+/)
        .map((id) => document.getElementById(id)?.textContent.trim());
      assert.true(
        described.includes("Can't be removed"),
        "the row is described by the locked hint"
      );
      assert
        .dom(optionWithText("Banana"))
        .doesNotHaveAttribute("aria-disabled", "an unlocked held row is not");

      await click(row);
      assert.deepEqual(held.value, [1, 2], "clicking the row removes nothing");
    });

    test("chips and rows follow a change to @lockedValues alone", async function (assert) {
      const { locks } = await renderLocked();

      locks.value = [2];
      await settled();

      assert
        .dom(".d-select__chip[data-value='1']")
        .doesNotHaveClass("--locked", "the unlocked chip loses the lock");
      assert
        .dom(chipButton(1))
        .doesNotHaveAttribute("aria-disabled", "and becomes removable");
      assert
        .dom(".d-select__chip[data-value='2']")
        .hasClass("--locked", "the newly locked chip gains it");

      await click(".d-select__input");
      assert
        .dom(optionWithText("Banana"))
        .hasAttribute("aria-disabled", "true", "its row is locked too");
      assert
        .dom(optionWithText("Apple"))
        .doesNotHaveAttribute("aria-disabled", "the other row is free");
    });

    test("on touch a locked chip is named by its label and hint, not as a remove action", async function (assert) {
      sinon
        .stub(this.owner.lookup("service:capabilities"), "touch")
        .get(() => true);
      await renderLocked();

      assert
        .dom(chipButton(1))
        .doesNotHaveAttribute("aria-label", "it does not say Remove");
      assert.strictEqual(
        labelledName(chipButton(1)),
        "Apple, Can't be removed",
        "its label and the locked hint name it"
      );
      assert
        .dom(chipButton(2))
        .hasAttribute(
          "aria-label",
          "Remove Banana",
          "the other chip still does"
        );
    });
  }
);

const BERRIES = [
  { id: 1, name: "Apple" },
  { id: 2, name: "Banana" },
  { id: 3, name: "Blueberry" },
  { id: 4, name: "Blackberry" },
  { id: 5, name: "Bilberry" },
  { id: 6, name: "Bitter orange" },
  { id: 7, name: "Cherry" },
];
const HELD_BERRIES = [2, 3, 6, 7];

// Long enough that, in a bounded viewport, the last row is not mounted.
const MANY_ITEMS = [
  ...Array.from({ length: 40 }, (_, index) => ({
    id: index,
    name: `Item ${index}`,
  })),
  { id: 999, name: "Zebra" },
];

// A query filters held rows out of the listbox, which screen readers report as the selection
// shrinking, so the select says how many matches there are and how many of those are selected.
module(
  "Integration | ui-kit | select | DSelect | filtered multi-select announcements",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );
    });

    /** The polite count reports since the last reset, in order. */
    function countReports(announce) {
      return announce
        .getCalls()
        .filter(
          (call) =>
            call.args[1] === "polite" && /\bresults?\b/.test(call.args[0])
        )
        .map((call) => call.args[0]);
    }

    async function renderBerries({
      value = HELD_BERRIES,
      hideSelected = false,
      multiple = true,
      options = BERRIES,
      texts,
      bounded = false,
    } = {}) {
      const held = tracked(value);
      const onChange = (next) => (held.value = next);
      await render(
        <template>
          {{#if bounded}}
            {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
            <style>
              .d-virtual-list {
                height: 200px;
                overflow-y: auto;
              }
            </style>
          {{/if}}
          <DSelect
            @hideSelected={{hideSelected}}
            @multiple={{multiple}}
            @onChange={{onChange}}
            @options={{options}}
            @texts={{texts}}
            @value={{held.value}}
          />
        </template>
      );
      await click("[role='combobox']");
      return held;
    }

    test("a query after opening says how many matches are selected, as @texts words it", async function (assert) {
      for (const { name, texts, query, expected } of [
        {
          name: "first query",
          query: "b",
          expected: ["5 results for “b”, 3 of them selected"],
        },
        {
          name: "nothing selected",
          query: "bla",
          expected: ["1 result for “bla”, none of them selected"],
        },
        {
          name: "@texts rewords the selected part",
          texts: { selectedOfResults: ({ count }) => `${count} picked` },
          query: "b",
          expected: ["5 results for “b”, 3 picked"],
        },
        {
          name: "@texts empties the selected part",
          texts: { selectedOfResults: "" },
          query: "b",
          expected: ["5 results"],
        },
      ]) {
        await renderBerries({ texts });
        this.announce.resetHistory();

        await fillIn("[role='combobox']", query);

        assert.deepEqual(countReports(this.announce), expected, name);
      }
    });

    test("narrowing that moves the cursor still says it", async function (assert) {
      await renderBerries();
      await fillIn("[role='combobox']", "b");
      assert.dom("[role='option'].--active").hasText("Blackberry");
      this.announce.resetHistory();

      await fillIn("[role='combobox']", "bi");

      assert
        .dom("[role='option'].--active")
        .hasText("Bilberry", "the cursor moved to the first unselected match");
      assert.deepEqual(countReports(this.announce), [
        "2 results for “bi”, 1 of them selected",
      ]);
    });

    test("narrowing that keeps the cursor says it instead of re-reading the row", async function (assert) {
      await renderBerries();
      await fillIn("[role='combobox']", "b");
      this.announce.resetHistory();

      const input = find("[role='combobox']");
      let cursorDropped = 0;
      const observer = new MutationObserver((records) => {
        cursorDropped += records.filter((r) => r.oldValue === null).length;
      });
      observer.observe(input, {
        attributes: true,
        attributeOldValue: true,
        attributeFilter: ["aria-activedescendant"],
      });

      await fillIn("[role='combobox']", "bl");
      observer.disconnect();

      assert
        .dom("[role='option'].--active")
        .hasText("Blackberry", "the cursor stayed on its row");
      assert.strictEqual(cursorDropped, 0, "the row is not read again");
      assert.deepEqual(countReports(this.announce), [
        "2 results for “bl”, 1 of them selected",
      ]);
    });

    test("matches that are all selected, with no row for the cursor, say so", async function (assert) {
      await renderBerries();
      this.announce.resetHistory();

      await fillIn("[role='combobox']", "blu");

      assert
        .dom("[role='option'].--active")
        .doesNotExist("the only match is selected, so nothing is seeded");
      assert.deepEqual(countReports(this.announce), [
        "1 result for “blu”, 1 of them selected",
      ]);
    });

    test("a new query with the same matches and selection says nothing", async function (assert) {
      await renderBerries();
      await fillIn("[role='combobox']", "bla");
      this.announce.resetHistory();

      await fillIn("[role='combobox']", "blac");

      assert.deepEqual(countReports(this.announce), []);
    });

    // Typing faster than the report delay leaves an earlier query's report waiting. A later query
    // that lands on what was last spoken is not news, but it still replaces the earlier one, whose
    // rows are gone.
    test("a report still waiting for an earlier query is dropped when a later one settles", async function (assert) {
      await renderBerries();
      await fillIn("[role='combobox']", "bl");
      this.announce.resetHistory();

      const input = find("[role='combobox']");
      for (const query of ["b", "bi"]) {
        input.value = query;
        input.dispatchEvent(new Event("input", { bubbles: true }));
        await rerender();
      }
      assert
        .dom("[role='option'].--active")
        .hasText("Bilberry", "the list already shows the last query");
      await settled();

      assert.deepEqual(
        countReports(this.announce),
        [],
        "nothing is said about “b”, and “bi” matches what was last spoken"
      );
    });

    test("clearing the query says how many of the whole list are selected", async function (assert) {
      await renderBerries();
      await fillIn("[role='combobox']", "b");
      this.announce.resetHistory();

      await fillIn("[role='combobox']", "");

      assert.deepEqual(countReports(this.announce), [
        "7 results, 4 of them selected",
      ]);
    });

    test("a pick says only what was added, and the next query counts it", async function (assert) {
      await renderBerries();
      await fillIn("[role='combobox']", "b");
      this.announce.resetHistory();

      await click(optionWithText("Blackberry"));

      assert.true(
        this.announce.calledWith(
          i18n("d_select.option_added", { item: "Blackberry" }),
          "polite"
        ),
        "the pick is announced"
      );
      assert.deepEqual(
        countReports(this.announce),
        [],
        "the pick reports no count"
      );

      this.announce.resetHistory();
      await fillIn("[role='combobox']", "b");

      assert.deepEqual(countReports(this.announce), [
        "5 results for “b”, 4 of them selected",
      ]);
    });

    test("a pick with no query reports no count", async function (assert) {
      await renderBerries();
      this.announce.resetHistory();

      await click(optionWithText("Blackberry"));

      assert.true(
        this.announce.calledWith(
          i18n("d_select.option_added", { item: "Blackberry" }),
          "polite"
        ),
        "the pick is announced"
      );
      assert.deepEqual(countReports(this.announce), []);
    });

    module("windowed", function (windowedHooks) {
      windowedHooks.beforeEach(function () {
        enableVirtualization();
      });

      windowedHooks.afterEach(function () {
        disableVirtualization();
      });

      test("held rows off the rendered window still count", async function (assert) {
        await renderBerries({
          bounded: true,
          options: MANY_ITEMS,
          value: [0, 39],
        });
        this.announce.resetHistory();

        await fillIn("[role='combobox']", "Item");

        assert
          .dom("[role='option'][aria-selected='true']")
          .exists({ count: 1 }, "the tail's selected row is not rendered");
        assert.deepEqual(countReports(this.announce), [
          "40 results for “Item”, 2 of them selected",
        ]);
      });
    });

    test("with @hideSelected the count keeps today's behaviour", async function (assert) {
      await renderBerries({ hideSelected: true });
      this.announce.resetHistory();

      await fillIn("[role='combobox']", "b");

      assert
        .dom("[role='option'].--active")
        .hasText("Blackberry", "the cursor moved to the first match");
      assert.deepEqual(
        countReports(this.announce),
        [],
        "the row speaks for the narrowed list, as for any select"
      );
    });

    test("a single select keeps today's behaviour", async function (assert) {
      await renderBerries({ multiple: false, value: 2 });
      this.announce.resetHistory();

      await fillIn("[role='combobox']", "b");

      assert.deepEqual(
        countReports(this.announce),
        [],
        "the row speaks for the narrowed list"
      );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | popover search field",
  function (hooks) {
    setupRenderingTest(hooks);

    test("the popover's search field is a flat strip lined up with the rows' content", async function (assert) {
      await render(
        <template><StripHost @multiple={{false}} @variant="button" /></template>
      );
      await click(".d-select__trigger");

      const input = find(".d-select__content .d-select__filter");
      const option = find(".d-select__content .d-select__option");
      const inputStyle = getComputedStyle(input);
      const optionStyle = getComputedStyle(option);
      // The test container is scaled, so rects and computed padding differ by that factor.
      const scale = option.getBoundingClientRect().width / option.offsetWidth;
      const inputText =
        input.getBoundingClientRect().left +
        parseFloat(inputStyle.paddingLeft) * scale;
      const optionText =
        option.getBoundingClientRect().left +
        parseFloat(optionStyle.paddingLeft) * scale;

      assert.strictEqual(
        inputStyle.borderTopWidth,
        "0px",
        "draws no box against the panel's border"
      );
      assert.notStrictEqual(
        getComputedStyle(find(".d-select__content .d-select__search"))
          .borderBottomWidth,
        "0px",
        "is ruled off from the list"
      );
      assert.true(
        Math.abs(inputText - optionText) < 1,
        `text starts at ${inputText} vs ${optionText}`
      );
    });
  }
);

const LONG_NAME = "a".repeat(101);
const LONG_OPTIONS = [
  { id: LONG_NAME, name: LONG_NAME },
  { id: "short", name: "Short" },
];

module(
  "Integration | ui-kit | select | DSelect | long names",
  function (hooks) {
    setupRenderingTest(hooks);

    test("long names: a chip is cut short inside the field", async function (assert) {
      await render(
        <template>
          <div style="width: 300px">
            <DSelect
              @multiple={{true}}
              @options={{LONG_OPTIONS}}
              @value={{array LONG_NAME}}
            />
          </div>
        </template>
      );

      const trigger = find(".d-select__trigger").getBoundingClientRect();
      const chip = find(".d-select__chip").getBoundingClientRect();
      const label = find(".d-select__chip-label");

      assert.true(
        chip.right <= trigger.right,
        `the chip ends at ${chip.right}, inside the field's ${trigger.right}`
      );
      assert.true(
        label.scrollWidth > label.clientWidth,
        "the label is cut short"
      );
      assert.strictEqual(
        getComputedStyle(label).textOverflow,
        "ellipsis",
        "and ends with an ellipsis"
      );
    });

    test("long names: an option wraps inside the panel", async function (assert) {
      await render(
        <template>
          <div style="width: 300px">
            <DSelect @multiple={{true}} @options={{LONG_OPTIONS}} />
          </div>
        </template>
      );
      await dSelect(".d-select").open();
      // The rows report their width on the next frame.
      await settledAfterFrame();

      const content = find(".d-select__content").getBoundingClientRect();
      const [long, short] = [
        ...document.querySelectorAll(".d-select__content [role='option']"),
      ].map((option) => option.getBoundingClientRect());

      assert.true(
        long.right <= content.right,
        `the option ends at ${long.right}, inside the panel's ${content.right}`
      );
      assert.true(
        long.height > short.height,
        "the long name wraps onto more lines"
      );
    });
  }
);
