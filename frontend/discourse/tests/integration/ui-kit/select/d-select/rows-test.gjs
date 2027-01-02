import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import {
  click,
  fillIn,
  find,
  findAll,
  render,
  settled,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  ITEMS,
  MultiLimitsHost,
  optionWithText,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/** A controlled select with a none row; `@multiple` makes it a multi-select. */
class NoneRowHost extends Component {
  @tracked value = this.args.value ?? (this.args.multiple ? [] : null);

  @action
  onChange(value, payload) {
    this.args.onChange?.(value, payload);
    this.value = value;
  }

  <template>
    <DSelect
      @multiple={{@multiple}}
      @noneOption={{true}}
      @onChange={{this.onChange}}
      @options={{ITEMS}}
      @texts={{hash
        noneLabel="None"
        placeholder=(if @multiple "Pick some" "Pick one")
      }}
      @value={{this.value}}
      @variant={{@variant}}
    />
  </template>
}
/**
 * The first remove button whose hit area, `distance` CSS pixels out from its center in each
 * direction, lies inside the field's visible box, so clipping by the field's scroll cannot
 * decide the result.
 */
function probeableButton(field, distance) {
  const box = field.getBoundingClientRect();
  const scale = box.height / field.offsetHeight || 1;
  const reach = distance * scale;
  return [...field.querySelectorAll(".d-select__chip-remove")].find(
    (button) => {
      const rect = button.getBoundingClientRect();
      const x = rect.left + rect.width / 2;
      const y = rect.top + rect.height / 2;
      return (
        x - reach > box.left &&
        x + reach < box.right &&
        y - reach > box.top &&
        y + reach < box.bottom
      );
    }
  );
}
/** Whether points `distance` CSS pixels above, below, left and right of the center hit `target`. */
function hitsAround(target, distance) {
  const rect = target.getBoundingClientRect();
  const scale = rect.height / target.offsetHeight || 1;
  const x = rect.left + rect.width / 2;
  const y = rect.top + rect.height / 2;
  const reach = distance * scale;
  return [
    [0, -reach],
    [0, reach],
    [-reach, 0],
    [reach, 0],
  ].every(([dx, dy]) => {
    const hit = document.elementFromPoint(x + dx, y + dy);
    return hit === target || target.contains(hit);
  });
}
/** Controlled values and live presentation options for the strip's session behavior. */
class CompactStripHost extends Component {
  @tracked value = this.args.value ?? [];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @describedBy="u1f-help"
      @disabled={{@disabled}}
      @load={{@load}}
      @maximum={{@maximum}}
      @maxVisibleChips={{@cap.value}}
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{@options}}
      @resolveValues={{@resolveValues}}
      @texts={{hash ariaLabel="Fruit"}}
      @value={{this.value}}
      @variant={{@variant}}
    />
    <span id="u1f-help">Pick fruit</span>
    <button class="u1f-outside" type="button">Outside</button>
  </template>
}
const GLYPH_OPTIONS = [
  { id: 1, name: "Bolt", symbol: "bolt", description: "Charged" },
  {
    id: 2,
    name: "Gardener",
    picture: "/images/gardener.png",
    description: "Tidy gardens",
  },
  { id: 3, name: "Lighthouse", symbol: "certificate" },
  { id: 4, name: "Beacon", boxed: "bolt" },
];
const Glyph = <template>
  <span class="d-select__glyph">
    {{~#if @record.picture~}}
      <img alt="" src={{@record.picture}} />
    {{~else if @record.boxed~}}
      {{! A box with a smaller icon centered in it, the way a group's flair is drawn. }}
      <span class="glyph-box">{{dIcon @record.boxed}}</span>
    {{~else~}}
      {{dIcon @record.symbol}}
    {{~/if~}}
  </span>
</template>;
const GlyphHost = <template>
  <DSelect
    @descriptionField="description"
    @options={{GLYPH_OPTIONS}}
    @value={{@value}}
  >
    <:option as |option|>
      <Glyph @record={{option.record}} />
      {{~option.label~}}
    </:option>
    <:selection as |option|>
      <Glyph @record={{option.record}} />
      {{~option.label~}}
    </:selection>
  </DSelect>
</template>;
function glyphRow(id) {
  return find(`.d-select__content [role='option'][data-value='${id}']`);
}
/** Spies on the a11y service's `announce` for the rest of the test. */
function spyAnnounce(context) {
  return sinon.spy(getOwner(context).lookup("service:a11y"), "announce");
}
/** A promise whose settlement the test controls. */
function deferredLoad() {
  let resolve;
  const promise = new Promise((done) => (resolve = done));
  return { promise, resolve };
}
/** A create record whose id and name are the typed text. */
const createTyped = (filter) => ({ id: filter, name: filter });
const EMPTY = [];
/** A create item whose id can never collide with a source row's id. */
const createKeyed = (filter) => ({
  id: `new:${filter}`,
  name: filter,
});
module("Integration | ui-kit | select | DSelect | none row", function (hooks) {
  setupRenderingTest(hooks);

  test("renders the none row first with its public DOM contract", async function (assert) {
    await render(<template><NoneRowHost /></template>);
    await click("[role='combobox']");

    assert
      .dom("li.d-select__option.--none[role='option']")
      .exists({ count: 1 }, "the none row uses the option DOM contract")
      .hasText("None", "the none row renders the literal label");
    assert.deepEqual(
      findAll("[role='option']").map((option) => option.textContent.trim()),
      ["None", "Apple", "Banana", "Cherry pie"],
      "the none row precedes every source option"
    );
  });

  test("pointer selection emits null, closes, and shows the none label as the value", async function (assert) {
    const onChange = sinon.spy();
    await render(
      <template><NoneRowHost @onChange={{onChange}} @value={{2}} /></template>
    );
    await click("[role='combobox']");

    await click("li.d-select__option.--none");

    assert.strictEqual(onChange.callCount, 1, "the pointer pick emits once");
    assert.strictEqual(
      onChange.firstCall.args[0],
      null,
      "the none row emits null"
    );
    assert.dom("[role='listbox']").doesNotExist("the pointer pick closes");
    assert
      .dom("[role='combobox']")
      .hasValue(
        "None",
        "the trigger shows the none label in place of the old selection"
      )
      .doesNotHaveAttribute("placeholder", "none is a value, not a prompt");
    assert
      .dom(".d-select__presentation")
      .doesNotExist("no selection presentation encodes the none label");
  });

  test("keyboard Enter on the none row emits null and closes", async function (assert) {
    const onChange = sinon.spy();
    await render(
      <template><NoneRowHost @onChange={{onChange}} @value={{1}} /></template>
    );
    await click("[role='combobox']");
    await triggerKeyEvent("[role='combobox']", "keydown", "ArrowUp");

    assert
      .dom("[role='option'].--active")
      .hasText("None", "keyboard navigation highlights the none row");

    await triggerKeyEvent("[role='combobox']", "keydown", "Enter");

    assert.strictEqual(onChange.callCount, 1, "Enter emits once");
    assert.strictEqual(
      onChange.firstCall.args[0],
      null,
      "Enter on the none row emits null"
    );
    assert.dom("[role='listbox']").doesNotExist("Enter closes the overlay");
  });

  test("none and real options have mutually exclusive aria-selected state", async function (assert) {
    await render(<template><NoneRowHost /></template>);
    await click("[role='combobox']");

    assert
      .dom("li.d-select__option.--none")
      .hasAttribute(
        "aria-selected",
        "true",
        "none is selected for a null value"
      );
    assert
      .dom("[role='option'][aria-selected='true']")
      .exists({ count: 1 }, "only none is selected for a null value");

    await click(optionWithText("Banana"));
    await click("[role='combobox']");

    assert
      .dom("li.d-select__option.--none")
      .hasAttribute(
        "aria-selected",
        "false",
        "none is not selected for a real value"
      );
    assert
      .dom("[role='option'][aria-selected='true']")
      .exists({ count: 1 }, "exactly one option remains selected")
      .hasText("Banana", "the real value's row is selected");
  });

  test("re-picking none closes without a redundant change", async function (assert) {
    const onChange = sinon.spy();
    await render(<template><NoneRowHost @onChange={{onChange}} /></template>);
    await click("[role='combobox']");

    await click("li.d-select__option.--none");

    assert.strictEqual(
      onChange.callCount,
      0,
      "re-picking none emits no redundant change"
    );
    assert
      .dom("[role='listbox']")
      .doesNotExist("re-picking none still closes the overlay");
  });

  test("includes none in the ARIA option positions", async function (assert) {
    await render(<template><NoneRowHost /></template>);
    await click("[role='combobox']");

    const options = findAll("[role='option']");
    assert.deepEqual(
      options.map((option) => option.getAttribute("aria-setsize")),
      ["4", "4", "4", "4"],
      "none and all source rows report the combined set size"
    );
    assert.deepEqual(
      options.map((option) => option.getAttribute("aria-posinset")),
      ["1", "2", "3", "4"],
      "none occupies position one and source rows follow it"
    );
  });

  test("Home lands on none as logical option zero", async function (assert) {
    // A non-editable (static) controller is required: on an editable typeahead input Home/End
    // stay with the text caret rather than navigating the list (d-roving-focus keeps them for an
    // editable controller). The none row is still the first logical option in either variant.
    await render(
      <template><NoneRowHost @value={{3}} @variant="static" /></template>
    );
    await click("[role='combobox']");

    await triggerKeyEvent("[role='combobox']", "keydown", "Home");

    const noneOption = find("li.d-select__option.--none");
    assert
      .dom(noneOption)
      .hasClass("--active", "Home highlights the none row")
      .hasAttribute(
        "data-logical-index",
        "0",
        "none is the first logical option"
      );
    assert
      .dom("[role='combobox']")
      .hasAttribute(
        "aria-activedescendant",
        noneOption.id,
        "the controller points at none after Home"
      );
  });

  test("a non-empty unmatched query excludes none and cannot clear the value", async function (assert) {
    const onChange = sinon.spy();
    await render(
      <template><NoneRowHost @onChange={{onChange}} @value={{2}} /></template>
    );
    await click("[role='combobox']");

    assert
      .dom("li.d-select__option.--none")
      .exists("none is available before a query is entered");

    await fillIn("[role='combobox']", "zzzz");

    assert
      .dom("li.d-select__option.--none")
      .doesNotExist("none is filtered out for a non-empty query");
    assert
      .dom("[role='option']")
      .doesNotExist("the unmatched query has no activatable option");
    assert
      .dom(".d-select__empty")
      .hasText(
        i18n("d_select.no_results_for", { query: "zzzz" }),
        "the ordinary no-results state remains visible"
      );

    await triggerKeyEvent("[role='combobox']", "keydown", "Enter");

    assert.strictEqual(
      onChange.callCount,
      0,
      "Enter with no match does not clear or otherwise change the value"
    );
    // A desktop typeahead shows the held label in its input once closed.
    await triggerKeyEvent("[role='combobox']", "keydown", "Escape");
    assert
      .dom("[role='combobox']")
      .hasValue("Banana", "the selected value survives an unmatched query");
  });

  test("noneLabel is inert for multi-select emissions", async function (assert) {
    const onChange = sinon.spy();
    await render(
      <template>
        <NoneRowHost />
        <NoneRowHost @multiple={{true}} @onChange={{onChange}} />
      </template>
    );

    const [singleController, multiController] = findAll("[role='combobox']");
    await click(singleController);
    assert
      .dom("li.d-select__option.--none")
      .exists("noneLabel is active for the single-select control");
    await triggerKeyEvent(singleController, "keydown", "Escape");

    await click(multiController);

    assert
      .dom("li.d-select__option.--none")
      .doesNotExist("multi-select renders no none row");
    assert
      .dom("[role='option']")
      .exists(
        { count: ITEMS.length },
        "multi-select renders only source options"
      );

    await click(optionWithText("Apple"));
    await click(optionWithText("Banana"));

    assert.strictEqual(onChange.callCount, 2, "both selections emit a change");
    assert.deepEqual(
      onChange.args.map(([value]) => value),
      [[1], [1, 2]],
      "multi-select emissions contain source ids and never inject null"
    );
  });
});
module(
  "Integration | ui-kit | select | DSelect | pointer and cursor",
  function (hooks) {
    setupRenderingTest(hooks);

    // A pointer pick must not highlight another row or move aria-activedescendant to one.
    test("a pointer selection moves the cursor without showing it", async function (assert) {
      await render(
        <template>
          <DSelect @multiple={{true}} @options={{ITEMS}} @value={{(array)}} />
        </template>
      );
      await click("[role='combobox']");

      const rows = findAll("[role='option']");
      assert.true(rows.length > 2, "the list has rows to move between");
      await click(rows[1]);

      // Nothing is highlighted: the reader is looking at the row they just clicked, and a mark
      // appearing anywhere reads as a second kind of selection.
      assert
        .dom("[role='option'].--active")
        .doesNotExist("a pointer press leaves no visible cursor");

      // But it did move. The first arrow continues from the clicked row rather than restarting
      // at the top, which is what makes the invisible move worth doing.
      await triggerKeyEvent("[role='combobox']", "keydown", "ArrowDown");
      assert
        .dom("[role='option'].--active")
        .hasText(
          findAll("[role='option']")[2].textContent.trim(),
          "the keyboard resumes from the row the pointer acted on"
        );
    });

    // Enter on a held multi row removes it, so the cursor starts on the first row Enter would add.
    // Two rows are held so a fixed step to the second row cannot pass.
    test("opening a multi scans past every held row", async function (assert) {
      const onChange = sinon.spy();
      await render(
        <template>
          <MultiLimitsHost @onChange={{onChange}} @value={{array 1 2}} />
        </template>
      );

      await click(".d-select__input");
      const controller = find("[role='combobox']");

      const rows = findAll("[role='option']");
      assert
        .dom(rows[0])
        .hasAttribute("aria-selected", "true", "row 1 is held");
      assert
        .dom(rows[1])
        .hasAttribute("aria-selected", "true", "row 2 is held");
      assert
        .dom("[role='option'].--active")
        .hasText("Cherry pie", "the cursor lands past both of them");
      assert
        .dom("[role='option'].--active")
        .hasAttribute(
          "aria-selected",
          "false",
          "the highlighted row is one Enter cannot remove"
        );
      assert.strictEqual(
        controller.getAttribute("aria-activedescendant"),
        find("[role='option'].--active").id,
        "the highlight is what assistive tech is pointed at"
      );

      await triggerKeyEvent(controller, "keydown", "Enter");

      assert.strictEqual(onChange.callCount, 1, "Enter emits exactly once");
      assert.deepEqual(
        onChange.lastCall?.args[0],
        [1, 2, 3],
        "Enter adds the highlighted row rather than dropping a held one"
      );
    });

    // The degenerate end of the same rule: nothing is safe to seed, so the cursor stays empty
    // rather than falling back to a held row.
    test("opening a multi with every row held leaves the cursor empty", async function (assert) {
      const onChange = sinon.spy();
      await render(
        <template>
          <MultiLimitsHost @onChange={{onChange}} @value={{array 1 2 3}} />
        </template>
      );

      await click(".d-select__input");
      const controller = find("[role='combobox']");

      assert
        .dom("[role='option'].--active")
        .doesNotExist("no row is safe to highlight");
      assert.false(
        Boolean(controller.getAttribute("aria-activedescendant")),
        "nothing is advertised as active"
      );

      await triggerKeyEvent(controller, "keydown", "Enter");
      assert.strictEqual(onChange.callCount, 0, "Enter drops nothing");
    });

    // A single-select keeps the cursor on a held top match, because Enter on it only confirms it.
    test("filtering a single-select keeps the cursor on a held top match", async function (assert) {
      await render(
        <template><DSelect @options={{ITEMS}} @value={{1}} /></template>
      );

      await click("[role='combobox']");
      await fillIn("[role='combobox']", "a");

      assert
        .dom(findAll("[role='option']")[0])
        .hasAttribute("aria-selected", "true", "the top match is the held row");
      assert
        .dom("[role='option'].--active")
        .hasText("Apple", "it keeps the cursor rather than being skipped");
    });

    // An action row runs a callback and is never a value, so it is never marked selected.
    test("an action row is never flagged selected, even when its id matches a held value", async function (assert) {
      const onChange = sinon.spy();
      const onManage = sinon.spy();
      const items = [
        selectOption(
          { id: 1, name: "Manage notifications" },
          { onSelect: onManage }
        ),
        { id: 2, name: "Banana" },
        { id: 3, name: "Cherry pie" },
      ];

      await render(
        <template>
          <MultiLimitsHost
            @onChange={{onChange}}
            @options={{items}}
            @value={{array 1}}
          />
        </template>
      );

      await click(".d-select__input");
      const controller = find("[role='combobox']");
      const actionRow = findAll("[role='option']")[0];

      assert
        .dom(actionRow)
        .doesNotHaveAttribute(
          "aria-selected",
          "the action row is not announced as a value, chosen or not"
        )
        .doesNotHaveClass("--selected", "and carries no selected styling");

      // The cursor consequence: it is safe to start on, because activating it removes nothing.
      assert
        .dom("[role='option'].--active")
        .hasText(
          "Manage notifications",
          "so the cursor starts on it rather than stepping over it"
        );

      await triggerKeyEvent(controller, "keydown", "Enter");

      // Both halves: the callback runs, and no value moved. Asserting only the ARIA attribute
      // would pass an implementation that made the row inert.
      assert.strictEqual(onManage.callCount, 1, "Enter runs the action");
      assert.strictEqual(onChange.callCount, 0, "and changes no value");
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | splitter rows",
  function (hooks) {
    setupRenderingTest(hooks);

    const SECTIONED = [
      { id: 1, name: "Apple", section: "fruit" },
      { id: 2, name: "Apricot", section: "fruit" },
      { id: 3, name: "Beet", section: "vegetable" },
    ];

    test("an unlabeled group boundary draws a splitter that is never an option and leaves with its group", async function (assert) {
      await render(
        <template>
          <DSelect
            @groupBy="section"
            @identifier="test-select"
            @options={{SECTIONED}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom(".d-select__divider")
        .exists({ count: 1 }, "one splitter separates the two sections");
      assert
        .dom("[role='option']")
        .exists({ count: 3 }, "a splitter is not an option");
      assert
        .dom(".d-select__divider")
        .hasAttribute(
          "aria-hidden",
          "true",
          "a rule carries no meaning for a reader"
        );
      assert.deepEqual(
        findAll("[role='option']").map((option) =>
          option.getAttribute("data-logical-index")
        ),
        ["0", "1", "2"],
        "navigation indices stay contiguous across the splitter"
      );

      await fillIn("[role='combobox']", "ap");

      assert
        .dom("[role='option']")
        .exists({ count: 2 }, "only the fruit section matches");
      assert
        .dom(".d-select__divider")
        .doesNotExist("nothing is left for a rule to separate");
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | create row",
  function (hooks) {
    setupRenderingTest(hooks);

    test("create follows sticky and special rows before grouped source rows", async function (assert) {
      const items = [
        { id: 1, name: "Apple", group: "Fruit" },
        { id: 2, name: "Apricot", group: "Fruit" },
        { id: 3, name: "Maple", group: "Trees" },
      ];
      const extraOptions = () => [
        { id: "action", name: "Browse all" },
        selectOption({ id: "sticky", name: "Pinned" }, { position: "sticky" }),
      ];
      const createOption = (filter) => ({
        id: `new:${filter}`,
        name: filter,
      });
      const groupHeader = (group) => group;

      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createOption}}
            @extraOptions={{extraOptions}}
            @groupBy="group"
            @groupHeader={{groupHeader}}
            @noneOption={{true}}
            @options={{items}}
            @texts={{hash noneLabel="None"}}
          />
        </template>
      );
      await fillIn("[role='combobox']", "ap");

      const options = findAll("[role='option']");
      assert.deepEqual(
        options.map((option) => option.dataset.name),
        ["Pinned", "Browse all", "ap", "Apple", "Apricot", "Maple"],
        "the create row leads both groups after the synthetic prefix"
      );
      assert
        .dom(options[2])
        .hasText(
          i18n("d_select.create_option", { label: "ap" }),
          "the engine names the create action"
        );
      assert
        .dom(options[2])
        .doesNotHaveAttribute("aria-describedby", "create belongs to no group");
      assert
        .dom(options[3])
        .hasAttribute(
          "aria-describedby",
          /-group-0$/,
          "the source keeps its group description"
        );
      options.forEach((option, index) => {
        assert
          .dom(option)
          .hasAttribute(
            "aria-posinset",
            String(index + 1),
            "headers consume no option position"
          );
        assert
          .dom(option)
          .hasAttribute("aria-setsize", "6", "the set includes every option");
      });
    });

    test("create and loaded rows keep prefix positions with an unloaded declared total", async function (assert) {
      const load = () => ({
        options: [
          { id: 1, name: "Apple" },
          { id: 2, name: "Apricot" },
        ],
        total: 20,
        hasMore: true,
      });
      const createOption = (filter) => ({
        id: `new:${filter}`,
        name: filter,
      });

      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createOption}}
            @load={{load}}
          />
        </template>
      );
      await fillIn("[role='combobox']", "ap");

      const options = findAll("[role='option']");
      assert
        .dom(options[0])
        .hasClass("--create", "create is reachable before more pages");
      options.forEach((option, index) => {
        assert
          .dom(option)
          .hasAttribute(
            "aria-posinset",
            String(index + 1),
            "loaded rows remain a prefix of the full set"
          );
        assert
          .dom(option)
          .hasAttribute(
            "aria-setsize",
            "21",
            "the declared total includes create"
          );
      });
    });

    test("duplicate checks compare the built item's configured key, not the typed value", async function (assert) {
      for (const { name, items, createOption, offered } of [
        {
          name: "a built string key matching a loaded numeric key",
          items: [{ code: 5, text: "Apple" }],
          createOption: (filter) => ({ code: "5", text: filter }),
          offered: false,
        },
        {
          name: "a loaded string key matching the query",
          items: [{ code: "ap", text: "Apple" }],
          createOption: (filter) => ({ code: `new:${filter}`, text: filter }),
          offered: true,
        },
      ]) {
        await render(
          <template>
            <DSelect
              @allowCreate={{true}}
              @createOption={{createOption}}
              @labelField="text"
              @options={{items}}
              @valueField="code"
            />
          </template>
        );
        await fillIn("[role='combobox']", "ap");

        if (offered) {
          assert
            .dom("[role='option'].--create")
            .exists(`${name}: a raw value is not a duplicate of the built key`);
        } else {
          assert
            .dom("[role='option'].--create")
            .doesNotExist(
              `${name}: the built key collides even when the filter does not`
            );
        }
      }
    });

    test("an item block overrides create wording while data-name stays the item label", async function (assert) {
      const createOption = (filter) => ({
        code: `new:${filter}`,
        text: filter.toUpperCase(),
      });
      const options = [{ code: "apple", text: "Apple" }];

      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createOption}}
            @labelField="text"
            @options={{options}}
            @valueField="code"
          >
            <:option as |option|>
              {{~concat "Use " option.record.text~}}
            </:option>
          </DSelect>
        </template>
      );
      await fillIn("[role='combobox']", "kiwi");

      assert
        .dom("[role='option'].--create")
        .hasText("Use KIWI", "the consumer controls content")
        .hasAttribute(
          "data-name",
          "KIWI",
          "the hook uses the configured item label"
        );
    });

    test("the item block is told which row is the create row", async function (assert) {
      const createOption = (filter) => ({ id: `new:${filter}`, name: filter });

      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createOption}}
            @options={{ITEMS}}
          >
            <:option as |option|>
              {{~if
                option.create
                (concat "Create " option.record.name)
                option.record.name
              ~}}
            </:option>
          </DSelect>
        </template>
      );
      await fillIn("[role='combobox']", "an");

      assert
        .dom("[role='option'].--create")
        .hasText("Create an", "the create row knows it is one");
      assert
        .dom("[role='option'][data-value='2']")
        .hasText("Banana", "a record row is not the create row");
    });

    test("the engine supplies create wording for an unmarked item with a configured label", async function (assert) {
      const createOption = (filter) => ({
        code: `new:${filter}`,
        text: filter.toUpperCase(),
      });
      const items = [];

      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createOption}}
            @labelField="text"
            @options={{items}}
            @valueField="code"
          />
        </template>
      );
      await fillIn("[role='combobox']", "kiwi");

      assert
        .dom("[role='option']")
        .hasText(
          i18n("d_select.create_option", { label: "KIWI" }),
          "the wording uses the built item's label"
        )
        .hasAttribute("data-name", "KIWI", "the hook remains the value label");
    });

    test("a debounced server search retains the displayed query for creation, duplicate checks and extras", async function (assert) {
      const load = (filter) =>
        Promise.resolve(
          ITEMS.filter((item) => item.name.toLowerCase().includes(filter))
        );
      const allowCreate = sinon.spy((filter) => filter === "ap");
      const extraOptions = sinon.spy(() => []);
      const createOption = sinon.spy((filter) => ({
        id: `new:${filter}`,
        name: filter,
      }));

      await render(
        <template>
          <DSelect
            @allowCreate={{allowCreate}}
            @createOption={{createOption}}
            @debounce={{150}}
            @extraOptions={{extraOptions}}
            @load={{load}}
          />
        </template>
      );
      await fillIn("[role='combobox']", "ap");
      assert
        .dom("[role='option'].--create")
        .hasAttribute("data-name", "ap", "the initial query offers creation");

      allowCreate.resetHistory();
      createOption.resetHistory();
      extraOptions.resetHistory();
      const typing = fillIn("[role='combobox']", "apple");
      try {
        await waitUntil(() => allowCreate.called);
        assert
          .dom("[role='option'].--create")
          .hasAttribute(
            "data-name",
            "ap",
            "the retained create row still offers ap"
          );
        assert.true(
          allowCreate.args.every(([filter]) => filter === "ap"),
          "allowCreate sees only the displayed filter"
        );
        assert.true(createOption.called, "the retained proposal is rebuilt");
        assert.true(
          createOption.args.every(([filter]) => filter === "ap"),
          "the factory sees only the displayed filter"
        );
        assert.deepEqual(
          [
            ...new Set(
              extraOptions.args.map(
                ([snapshot]) => `${snapshot.filter}|${snapshot.appliedFilter}`
              )
            ),
          ],
          ["apple|ap"],
          "extras see the typed text and the search the shown rows answer"
        );
      } finally {
        await typing;
      }
      assert
        .dom("[role='option'].--create")
        .doesNotExist("the settled exact label no longer offers creation");
      assert.strictEqual(
        extraOptions.lastCall.args[0].appliedFilter,
        "apple",
        "once the new rows show, extras see their search"
      );
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | disabled rows and descriptions",
  function (hooks) {
    setupRenderingTest(hooks);
    hooks.beforeEach(() => enableVirtualization());
    hooks.afterEach(() => disableVirtualization());

    test("an item description follows the mixed text direction setting", async function (assert) {
      for (const { mixed, description } of [
        { mixed: true, description: "שלום world" },
        { mixed: false, description: "Fruit" },
      ]) {
        const items = [selectOption({ id: 1, name: "Apple" }, { description })];

        this.siteSettings.support_mixed_text_direction = mixed;
        await render(
          <template><DSelect @options={{items}} @variant="static" /></template>
        );
        await click(".d-select__trigger");

        if (mixed) {
          assert
            .dom(".d-select__option-description")
            .hasAttribute(
              "dir",
              "auto",
              "mixed: each description picks its own direction"
            );
        } else {
          assert
            .dom(".d-select__option-description")
            .doesNotHaveAttribute("dir", "default: the page direction applies");
        }
      }
    });

    test("group, item description and cap share the option description without changing its name", async function (assert) {
      const items = [
        { id: 1, name: "Apple", group: "Fruit" },
        selectOption(
          { id: 2, name: "Banana", group: "Fruit" },
          { description: "Requires permission" }
        ),
        selectOption(
          { id: 3, name: "Cherry", group: "Fruit" },
          { disabled: true, description: "Unavailable today" }
        ),
      ];
      const groupHeader = (group) => group;
      const onChange = sinon.spy();
      await render(
        <template>
          <DSelect
            @groupBy="group"
            @groupHeader={{groupHeader}}
            @maximum={{1}}
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{items}}
            @value={{array 1}}
            @variant="static"
          >
            <:option as |option|><strong
              >{{option.record.name}}</strong></:option>
          </DSelect>
        </template>
      );
      await click(".d-select__trigger");
      const banana = optionWithText("Banana");
      const description = banana.querySelector(".d-select__option-description");
      assert
        .dom(description)
        .isVisible("secondary text is visible with custom row markup")
        .hasText("Requires permission", "the item description is rendered");
      const ids = (banana.getAttribute("aria-describedby") ?? "").split(/\s+/);
      assert.deepEqual(
        ids.map((id) => document.getElementById(id)?.textContent.trim()),
        [
          "Fruit",
          "Requires permission",
          find(".d-select__limit").textContent.trim(),
        ],
        "all three descriptions resolve in order"
      );
      assert
        .dom(document.getElementById(banana.getAttribute("aria-labelledby")))
        .hasText("Banana", "the accessible name excludes secondary text");
      await triggerKeyEvent("[role='combobox']", "keydown", "End");
      assert
        .dom("[role='option'].--active")
        .includesText("Cherry", "End reaches a reason-disabled row at the cap");
      await triggerKeyEvent("[role='combobox']", "keydown", "Enter");
      await click(optionWithText("Cherry"));
      assert.true(
        onChange.notCalled,
        "both activation paths reject a reason-disabled row"
      );
    });

    test("virtual jumps retain consecutive positions through disabled rows and group headers", async function (assert) {
      const items = Array.from({ length: 160 }, (_, index) => ({
        id: index,
        name: `Row ${index}`,
        group: Math.floor(index / 40),
      }));
      const groupHeader = (group) => `Group ${group}`;
      const onChange = sinon.spy();
      await render(
        <template>
          {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
          <style>
            .d-virtual-list {
              height: 200px;
              overflow-y: auto;
            }
          </style>
          <DSelect
            @groupBy="group"
            @groupHeader={{groupHeader}}
            @maximum={{1}}
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{items}}
            @value={{array 0}}
            @variant="static"
          />
        </template>
      );
      await click(".d-select__trigger");
      for (const [key, expected] of [
        ["End", "159"],
        ["Home", "0"],
        ["ArrowDown", "1"],
      ]) {
        await triggerKeyEvent("[role='combobox']", "keydown", key);
        await waitUntil(
          () => find("[role='option'].--active")?.dataset.value === expected,
          {
            timeoutMessage: `${key}: expected ${expected}, got ${find("[role='option'].--active")?.dataset.value}; mounted ${findAll(
              "[role='option']"
            )
              .map((row) => row.dataset.value)
              .join(",")}`,
          }
        );
        assert
          .dom("[role='option'].--active")
          .hasAttribute(
            "data-logical-index",
            expected,
            "logical positions include cap-disabled options and exclude headers"
          )
          .hasAttribute(
            "aria-setsize",
            "160",
            "the whole option set is counted"
          );
      }
      const beforePage = findAll("[role='option']").length;
      assert.true(beforePage < items.length, "only a window is mounted");
      await triggerKeyEvent("[role='combobox']", "keydown", "PageDown");
      await waitUntil(
        () =>
          find("[role='option'].--active")?.dataset.value ===
          String(1 + beforePage),
        {
          timeoutMessage: `PageDown: expected ${1 + beforePage}, got ${find("[role='option'].--active")?.dataset.value}`,
        }
      );
      assert
        .dom("[role='option'].--active")
        .hasAttribute(
          "aria-disabled",
          "true",
          "paging counts cap-disabled mounted options"
        );
      await triggerKeyEvent("[role='combobox']", "keydown", "Enter");
      assert.true(
        onChange.notCalled,
        "a virtual jump never enables activation"
      );
    });
  }
);
module(
  "Integration | ui-kit | select | DSelect | compact chips and strip details",
  function (hooks) {
    setupRenderingTest(hooks);

    const load = () => ITEMS;
    const resolveValues = (values) =>
      ITEMS.filter((item) => values.includes(item.id));

    test("every variant describes every held label and exposes display-only text", async function (assert) {
      for (const variant of ["typeahead", "button", "static"]) {
        const cap = tracked(1);
        await render(
          <template>
            <CompactStripHost
              @cap={{cap}}
              @options={{ITEMS}}
              @value={{array 1 2 3}}
              @variant={{variant}}
            />
          </template>
        );
        const controller = find(".d-select__input") ?? find(".d-select");
        const descriptions = controller
          .getAttribute("aria-describedby")
          .split(/\s+/)
          .map((id) => document.getElementById(id).textContent)
          .join(" ");
        for (const text of ["Apple", "Banana", "Cherry pie", "Pick fruit"]) {
          assert.true(
            descriptions.includes(text),
            `${variant}: description includes ${text}`
          );
        }
        assert
          .dom(".d-select__chip-label")
          .doesNotHaveAttribute(
            "aria-hidden",
            `${variant}: visible label stays exposed`
          );
        await click(".d-select__chips-more");
        assert
          .dom("[role='listbox']")
          .exists(`${variant}: badge click bubbles to the trigger`);
        assert
          .dom(".d-select__trigger .d-select__chip-remove")
          .doesNotExist(
            `${variant}: display-only trigger has no remove buttons`
          );
      }
    });

    test("disabled compact labels remain outside the named root", async function (assert) {
      const cap = tracked(0);
      await render(
        <template>
          <CompactStripHost
            @cap={{cap}}
            @disabled={{true}}
            @options={{ITEMS}}
            @value={{array 1 2}}
            @variant="button"
          />
        </template>
      );
      const root = find(".d-select");
      const labels = root
        .getAttribute("aria-describedby")
        .split(/\s+/)
        .map((id) => document.getElementById(id))
        .find((element) => element.textContent.includes("Apple"));
      assert.false(
        root.contains(labels),
        "disabled labels can be read outside the unfocusable root"
      );
      assert.dom(labels).hasClass("sr-only", "held labels are visually hidden");
    });

    test("desktop strip latches eligibility until close and unmounts at zero", async function (assert) {
      const cap = tracked(1);
      await render(
        <template>
          <CompactStripHost
            @cap={{cap}}
            @options={{ITEMS}}
            @value={{array 1 2}}
          />
        </template>
      );
      await click(".d-select__input");
      const strip = find(".d-select__strip");
      assert.dom(strip).exists("overflow enables the strip");
      cap.value = undefined;
      await settled();
      assert.strictEqual(
        find(".d-select__strip"),
        strip,
        "the session keeps its strip after eligibility changes"
      );
      await triggerKeyEvent(".d-select__input", "keydown", "Escape");
      await click(".d-select__input");
      assert
        .dom(".d-select__strip")
        .doesNotExist("a new interactive-chip session clears the latch");
      cap.value = 0;
      await settled();
      cap.value = undefined;
      await settled();
      assert
        .dom(".d-select__strip")
        .exists("a strip that appeared while open stays too");
      cap.value = 0;
      await settled();
      const buttons = findAll(".d-select__strip button");
      buttons[1].focus();
      await triggerKeyEvent(buttons[1], "keydown", "Delete");
      await triggerKeyEvent(".d-select__strip button", "keydown", "Delete");
      assert
        .dom(".d-select__strip")
        .doesNotExist("zero held items unmount after focus leaves");
      assert.strictEqual(
        document.activeElement,
        find(".d-select__input"),
        "the final removal returns focus to the input"
      );
      assert
        .dom(".d-select__input")
        .hasAttribute(
          "aria-label",
          "Fruit, 0 selected",
          "the empty count stays in the name"
        );
      await click(optionWithText("Banana"));
      assert
        .dom(".d-select__strip button")
        .exists({ count: 1 }, "picking again restores the latched strip");
    });

    test("ArrowUp, ArrowDown and Shift+Tab return from the compact strip to the input", async function (assert) {
      for (const key of ["ArrowUp", "ArrowDown", "Tab"]) {
        const cap = tracked(0);
        await render(
          <template>
            <CompactStripHost
              @cap={{cap}}
              @options={{ITEMS}}
              @value={{array 1 2}}
            />
          </template>
        );
        await click(".d-select__input");
        await triggerKeyEvent(".d-select__input", "keydown", "Tab");
        assert
          .dom(document.activeElement)
          .hasClass(
            "d-select__strip-remove",
            `${key}: inline Tab order reaches the strip`
          );
        await triggerKeyEvent(document.activeElement, "keydown", key, {
          shiftKey: key === "Tab",
        });
        assert.strictEqual(
          document.activeElement,
          find(".d-select__input"),
          `${key}: the query regains focus`
        );
        assert
          .dom("[role='listbox']")
          .exists(`${key}: returning to the query keeps the panel open`);
      }
    });

    test("strip focus suppresses the row indicator and outside focus closes", async function (assert) {
      const cap = tracked(0);
      await render(
        <template>
          <CompactStripHost
            @cap={{cap}}
            @options={{ITEMS}}
            @value={{array 1}}
          />
        </template>
      );
      await click(".d-select__input");
      const active = find(".d-select__option.--active");
      assert.dom(active).exists("an unheld option is active");
      await triggerKeyEvent(".d-select__input", "keydown", "ArrowLeft");
      assert.strictEqual(
        getComputedStyle(active, "::after").outlineStyle,
        "none",
        "only the strip shows a focus indicator"
      );
      find(".u1f-outside").focus();
      await settled();
      assert
        .dom(".d-select__panel")
        .doesNotExist("focus leaving the strip dismisses the panel");
      assert.strictEqual(
        document.activeElement,
        find(".u1f-outside"),
        "outside focus is preserved"
      );
    });

    test("static server strips and local exceptions are symmetric across desktop and mobile", async function (assert) {
      await render(
        <template>
          <CompactStripHost
            @load={{load}}
            @resolveValues={{resolveValues}}
            @value={{array 1 2}}
            @variant="static"
          />
        </template>
      );
      await click(".d-select__trigger");
      assert
        .dom(".d-select__panel > .d-select__strip:first-child")
        .exists("a server static strip leads its panel");
      await dSelect().remove(2);
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-value",
          "1",
          "the helper removes through the strip"
        );
      forceMobile();
      await render(
        <template>
          <CompactStripHost
            @options={{ITEMS}}
            @value={{array 1 2}}
            @variant="static"
          />
        </template>
      );
      await dSelect().remove(1);
      assert
        .dom(".d-select__strip button")
        .exists({ count: 1 }, "mobile local sources keep a strip");
    });

    test("desktop limit, field and results share a height budget", async function (assert) {
      const items = Array.from({ length: 60 }, (_, id) => ({
        id,
        name: `Held fruit with a long label ${id}`,
      }));
      const value = items.slice(0, 40).map((item) => item.id);
      const server = () => items;
      const resolve = () => items.slice(0, 40);
      await render(
        <template>
          <CompactStripHost
            @load={{server}}
            @maximum={{40}}
            @resolveValues={{resolve}}
            @value={{value}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");
      const panel = find(".d-select__panel");
      assert.true(
        Boolean(panel.children[0].querySelector(".d-select__filter")),
        "filter comes first"
      );
      assert
        .dom(panel.children[1])
        .hasClass("d-select__limit", "then the limit");
      assert
        .dom(panel.children[0])
        .hasClass("d-select__chips", "the field holds the chips");
      const strip = find(".d-select__panel .d-select__chips");
      assert.true(
        strip.scrollHeight > strip.clientHeight,
        "long strips scroll internally"
      );
      assert.strictEqual(
        getComputedStyle(strip).overflowY,
        "auto",
        "strip owns its scroll"
      );
      const button = probeableButton(strip, 11);
      assert.true(Boolean(button), "a chip sits clear of the field's edges");
      assert.true(
        hitsAround(button, 11),
        "the remove target reaches 24px across without growing the chip"
      );
      const chip = button.closest(".d-select__chip");
      assert.strictEqual(
        chip.offsetHeight,
        chip.querySelector(".d-select__chip-label").offsetHeight,
        "the chip is only as tall as its label, like a trigger chip"
      );
      assert.true(
        panel.offsetHeight <= parseFloat(getComputedStyle(panel).maxHeight) + 1,
        "the whole panel stays within its budget"
      );
      const list = find(".d-select__panel .d-virtual-list");
      assert.true(list.clientHeight > 0, "results retain a viewport");
      assert.true(
        list.getBoundingClientRect().bottom <=
          panel.getBoundingClientRect().bottom + 1,
        "the results fit in the remaining space"
      );
    });
  }
);
module("Integration | ui-kit | select | DSelect | icons", function (hooks) {
  setupRenderingTest(hooks);

  const noop = () => {};
  const iconOf = (element) =>
    [...element.querySelectorAll(":scope > .d-icon, :scope > * > .d-icon")]
      .map((icon) => [...icon.classList].find((c) => c.startsWith("d-icon-")))
      .filter(Boolean);

  test("a row draws its resolved option's icon before its label", async function (assert) {
    const options = [
      selectOption({ id: 1, name: "Apple" }, { icon: "far-heart" }),
      { id: 2, name: "Banana" },
    ];

    await render(
      <template>
        <DSelect @onChange={{noop}} @options={{options}} @value={{null}} />
      </template>
    );
    await dSelect().open();

    const row = find("[role='option'][data-value='1']");
    assert.strictEqual(
      row.querySelector(".d-icon-far-heart")?.parentElement,
      row,
      "the icon is the row's own"
    );
    assert.dom(row).hasText("Apple");
    assert.true(
      row.innerHTML.indexOf("d-icon-far-heart") <
        row.innerHTML.indexOf("Apple"),
      "the icon precedes the label"
    );
    assert
      .dom(".d-icon", find("[role='option'][data-value='2']"))
      .doesNotExist("a row whose resolved option has no icon draws none");
  });

  test("an option block's content follows the resolved option's icon", async function (assert) {
    const options = [
      selectOption({ id: 1, name: "Apple" }, { icon: "far-heart" }),
    ];

    await render(
      <template>
        <DSelect @onChange={{noop}} @options={{options}} @value={{null}}>
          <:option as |option|>
            <span class="custom-row">{{option.record.name}}</span>
          </:option>
        </DSelect>
      </template>
    );
    await dSelect().open();

    const row = find("[role='option'][data-value='1']");
    assert.deepEqual(iconOf(row), ["d-icon-far-heart"], "drawn once");
    assert
      .dom(".custom-row", row)
      .hasText("Apple", "the block still draws the label");
    assert.true(
      row.innerHTML.indexOf("d-icon-far-heart") <
        row.innerHTML.indexOf("custom-row"),
      "the icon precedes the block's content"
    );
  });

  test("@iconField derives the icon and an explicit empty icon draws none", async function (assert) {
    const options = [
      { id: 1, name: "Apple", glyph: "far-heart" },
      selectOption({ id: 2, name: "Banana", glyph: "star" }, { icon: "" }),
      { id: 3, name: "Cherry" },
    ];

    await render(
      <template>
        <DSelect
          @iconField="glyph"
          @onChange={{noop}}
          @options={{options}}
          @value={{null}}
        />
      </template>
    );
    await dSelect().open();

    assert.deepEqual(
      iconOf(find("[role='option'][data-value='1']")),
      ["d-icon-far-heart"],
      "the field names the icon"
    );
    assert
      .dom(".d-icon", find("[role='option'][data-value='2']"))
      .doesNotExist("an empty explicit icon clears the derived one");
    assert
      .dom(".d-icon", find("[role='option'][data-value='3']"))
      .doesNotExist("a record without the field draws none");
  });

  test("a described row keeps its icon out of the label it is named by", async function (assert) {
    const options = [
      selectOption(
        { id: 1, name: "Apple" },
        { icon: "far-heart", description: "Crisp" }
      ),
    ];

    await render(
      <template>
        <DSelect @onChange={{noop}} @options={{options}} @value={{null}} />
      </template>
    );
    await dSelect().open();

    const row = find("[role='option'][data-value='1']");
    assert.strictEqual(
      row.querySelector(".d-icon-far-heart")?.parentElement,
      row,
      "the icon sits in the row, beside its content"
    );
    const label = document.getElementById(row.getAttribute("aria-labelledby"));
    assert.dom(label).hasText("Apple");
    assert.dom(".d-icon", label).doesNotExist("the label holds no icon");
  });

  test("a described row's icon and marker sit level with its name, not the row's middle", async function (assert) {
    const options = [
      selectOption(
        { id: 1, name: "Apple" },
        {
          icon: "far-heart",
          description:
            "Crisp and sweet, picked in autumn, kept through the winter in a cool cellar, and baked into pies when the first frost comes",
        }
      ),
      selectOption({ id: 2, name: "Banana" }, { icon: "far-heart" }),
    ];

    await render(
      <template>
        <div style="width: 220px">
          <DSelect
            @multiple={{true}}
            @onChange={{noop}}
            @options={{options}}
            @value={{array 1 2}}
          />
        </div>
      </template>
    );
    await dSelect().open();

    const middle = (rect) => (rect.top + rect.bottom) / 2;
    const nameLine = (row) => {
      const label = row.getAttribute("aria-labelledby")
        ? document.getElementById(row.getAttribute("aria-labelledby"))
        : row;
      const text = [...label.childNodes].find(
        (node) => node.nodeType === Node.TEXT_NODE && node.textContent.trim()
      );
      const range = document.createRange();
      range.selectNodeContents(text);
      return range.getBoundingClientRect();
    };

    for (const id of [1, 2]) {
      const row = find(`[role='option'][data-value='${id}']`);
      const name = nameLine(row);
      // The test container is scaled, so compare against a fraction of the line's own height.
      const tolerance = name.height / 10;

      for (const part of [
        ".d-select__option-icon",
        ".d-select__option-marker",
      ]) {
        const box = row.querySelector(part).getBoundingClientRect();
        assert.true(
          Math.abs(middle(box) - middle(name)) <= tolerance,
          `option ${id}: ${part}'s middle is at ${middle(box)}, the name's at ${middle(name)}`
        );
      }
    }
  });

  test("chips draw each held resolved option's icon and never its description", async function (assert) {
    const options = [
      selectOption(
        { id: 1, name: "Apple" },
        { icon: "far-heart", description: "Crisp" }
      ),
      { id: 2, name: "Banana" },
    ];

    await render(
      <template>
        <DSelect
          @multiple={{true}}
          @onChange={{noop}}
          @options={{options}}
          @value={{array 1 2}}
        />
      </template>
    );

    const [apple, banana] = findAll(".d-select__chip");
    assert.dom(".d-icon-far-heart", apple).exists("the chip draws the icon");
    assert
      .dom(".d-select__chip-label", apple)
      .hasText("Apple", "and never the description");
    assert
      .dom(".d-icon", banana.querySelector(".d-select__chip-label"))
      .doesNotExist("a chip whose resolved option has no icon draws none");
  });

  test("a chip's selection block follows the held icon", async function (assert) {
    const options = [
      selectOption({ id: 1, name: "Apple" }, { icon: "far-heart" }),
    ];

    await render(
      <template>
        <DSelect
          @multiple={{true}}
          @onChange={{noop}}
          @options={{options}}
          @value={{array 1}}
        >
          <:selection as |option|>
            <span class="custom-chip">{{option.record.name}}</span>
          </:selection>
        </DSelect>
      </template>
    );

    const label = find(".d-select__chip-label");
    assert.deepEqual(iconOf(label), ["d-icon-far-heart"], "drawn once");
    assert.dom(".custom-chip", label).hasText("Apple");
  });

  test("an unresolved chip draws no icon", async function (assert) {
    const options = [];

    await render(
      <template>
        <DSelect
          @iconField="glyph"
          @multiple={{true}}
          @onChange={{noop}}
          @options={{options}}
          @value={{array 99}}
        />
      </template>
    );

    assert.dom(".d-select__chip-label").exists("the held value has a chip");
    assert
      .dom(".d-select__chip-label .d-icon")
      .doesNotExist("an unresolved option derives no icon");
  });

  test("a group action row draws its icon unless its group block draws the row", async function (assert) {
    const options = [{ id: 1, name: "Apple", section: "fruit" }];
    const groupFooter = (key) =>
      selectOption(
        { id: `more-${key}`, name: "More fruit" },
        { icon: "plus", onSelect() {} }
      );

    await render(
      <template>
        <div class="plain">
          <DSelect
            @groupBy="section"
            @groupFooter={{groupFooter}}
            @onChange={{noop}}
            @options={{options}}
            @value={{null}}
            @variant="static"
          />
        </div>
        <div class="drawn">
          <DSelect
            @groupBy="section"
            @groupFooter={{groupFooter}}
            @onChange={{noop}}
            @options={{options}}
            @value={{null}}
            @variant="static"
          >
            <:groupFooter>
              <span class="custom-footer">More</span>
            </:groupFooter>
          </DSelect>
        </div>
      </template>
    );

    await dSelect(".plain .d-select").open();
    assert
      .dom(".plain .d-select__option.--action-footer .d-icon-plus")
      .exists({ count: 1 }, "the engine draws the footer's icon");
    await dSelect(".plain .d-select").close();

    await dSelect(".drawn .d-select").open();
    assert.dom(".drawn .custom-footer").exists("the block draws the row");
    assert
      .dom(".drawn .d-select__option.--action-footer .d-icon")
      .doesNotExist("the block owns what the row shows");
  });

  test("the selection strip draws each held resolved option's icon", async function (assert) {
    const cap = tracked(1);
    const options = [
      selectOption({ id: 1, name: "Apple" }, { icon: "far-heart" }),
      selectOption({ id: 2, name: "Banana" }, { icon: "star" }),
    ];

    await render(
      <template>
        <CompactStripHost
          @cap={{cap}}
          @options={{options}}
          @value={{array 1 2}}
        />
      </template>
    );
    await click(".d-select__input");

    const strip = find(".d-select__strip");
    assert.dom(strip).exists("overflow shows the strip");
    assert.dom(".d-icon-far-heart", strip).exists();
    assert.dom(".d-icon-star", strip).exists();
  });
});
module(
  "Integration | ui-kit | select | DSelect | block contract",
  function (hooks) {
    setupRenderingTest(hooks);

    const noop = () => {};

    test("an option block receives the row's resolved option and the config, and nothing else", async function (assert) {
      const options = [
        selectOption(
          { id: 1, name: "Apple" },
          { icon: "far-heart", label: "Shown apple" }
        ),
      ];

      await render(
        <template>
          <DSelect
            @icon="gear"
            @onChange={{noop}}
            @options={{options}}
            @value={{null}}
            @variant="static"
          >
            <:option as |option config extra|>
              <span class="x-label">{{option.label}}</span>
              <span class="x-key">{{option.key}}</span>
              <span class="x-icon">{{option.icon}}</span>
              <span class="x-name">{{option.record.name}}</span>
              <span class="x-config">{{config.icon}}</span>
              <span class="x-extra">{{if extra "extra" "none"}}</span>
            </:option>
          </DSelect>
        </template>
      );
      await dSelect().open();

      assert
        .dom(".x-label")
        .hasText("Shown apple", "the resolved option's label");
      assert.dom(".x-key").hasText("1");
      assert.dom(".x-icon").hasText("far-heart");
      assert.dom(".x-name").hasText("Apple", "the record stays as passed");
      assert.dom(".x-config").hasText("gear", "the resolved config");
      assert.dom(".x-extra").hasText("none", "no third parameter");
    });

    test("a selection block receives the held resolved option and the config", async function (assert) {
      const options = [
        selectOption({ id: 1, name: "Apple" }, { label: "Shown apple" }),
      ];

      await render(
        <template>
          <DSelect
            @onChange={{noop}}
            @options={{options}}
            @value={{1}}
            @variant="static"
          >
            <:selection as |option config|>
              <span class="x-label">{{option.label}}</span>
              <span class="x-name">{{option.record.name}}</span>
              <span class="x-config">{{if config "config" "none"}}</span>
            </:selection>
          </DSelect>
        </template>
      );

      assert.dom(".x-label").hasText("Shown apple");
      assert.dom(".x-name").hasText("Apple");
      assert.dom(".x-config").hasText("config");
    });

    test("a chip's selection block receives its held resolved option", async function (assert) {
      const options = [
        selectOption({ id: 1, name: "Apple" }, { label: "Shown apple" }),
      ];

      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @onChange={{noop}}
            @options={{options}}
            @value={{array 1}}
          >
            <:selection as |option|>
              <span class="x-label">{{option.label}}</span>
            </:selection>
          </DSelect>
        </template>
      );

      assert.dom(".d-select__chip .x-label").hasText("Shown apple");
    });

    test("an unresolved block receives the unresolved held option", async function (assert) {
      const options = [];

      await render(
        <template>
          <DSelect
            @onChange={{noop}}
            @options={{options}}
            @value={{99}}
            @variant="static"
          >
            <:unresolved as |option config|>
              <span class="x-unresolved">{{if
                  option.unresolved
                  "yes"
                  "no"
                }}</span>
              <span class="x-value">{{option.value}}</span>
              <span class="x-config">{{if config "config" "none"}}</span>
            </:unresolved>
          </DSelect>
        </template>
      );

      assert.dom(".x-unresolved").hasText("yes");
      assert.dom(".x-value").hasText("99");
      assert.dom(".x-config").hasText("config");
    });

    test("group blocks receive the boundary's resolved option, the config and the group's key", async function (assert) {
      const options = [{ id: 1, name: "Apple", section: "fruit" }];
      const groupHeader = (key) => `Header ${key}`;
      const groupFooter = (key) =>
        selectOption(
          { id: `more-${key}`, name: "More fruit" },
          { onSelect() {} }
        );

      await render(
        <template>
          <DSelect
            @groupBy="section"
            @groupFooter={{groupFooter}}
            @groupHeader={{groupHeader}}
            @onChange={{noop}}
            @options={{options}}
            @value={{null}}
            @variant="static"
          >
            <:groupHeader as |option config group|>
              <span class="x-header">{{option.label}}</span>
              <span class="x-header-key">{{group.key}}</span>
              <span class="x-header-config">{{if config "config" "none"}}</span>
              <span class="x-header-action">{{if
                  group.action
                  "group-action"
                  "none"
                }}</span>
            </:groupHeader>
            <:groupFooter as |option config group|>
              <span class="x-footer">{{option.label}}</span>
              <span class="x-footer-key">{{group.key}}</span>
              <span class="x-footer-action">{{if
                  option.action
                  "option-action"
                  "none"
                }}</span>
            </:groupFooter>
          </DSelect>
        </template>
      );
      await dSelect().open();

      assert.dom(".x-header").hasText("Header fruit");
      assert.dom(".x-header-key").hasText("fruit");
      assert.dom(".x-header-config").hasText("config");
      assert
        .dom(".x-header-action")
        .hasText("none", "the group carries no action flag");
      assert.dom(".x-footer").hasText("More fruit");
      assert.dom(".x-footer-key").hasText("fruit");
      assert
        .dom(".x-footer-action")
        .hasText("option-action", "the resolved option says it is an action");
    });

    test("a list's option block receives the row's resolved option", async function (assert) {
      const options = [
        selectOption({ id: 1, name: "Apple" }, { label: "Shown apple" }),
      ];

      await render(
        <template>
          <DSelectList @onChange={{noop}} @options={{options}} @value={{null}}>
            <:option as |option config extra|>
              <span class="x-label">{{option.label}}</span>
              <span class="x-extra">{{if extra "extra" "none"}}</span>
            </:option>
          </DSelectList>
        </template>
      );

      assert.dom(".x-label").hasText("Shown apple");
      assert.dom(".x-extra").hasText("none");
    });
  }
);
module("Integration | ui-kit | select | DSelect | glyph", function (hooks) {
  setupRenderingTest(hooks);

  hooks.afterEach(function () {
    document.body.style.removeProperty("--d-select-glyph-size");
    this.glyphStyle?.remove();
  });

  test("glyph: icons and images share one size variable", async function (assert) {
    // Computed sizes, since the test container is scaled.
    const size = (element) => {
      const { width, height } = getComputedStyle(element);
      return [width, height];
    };

    // The open list floats outside the select, so the variable is set where both inherit it.
    document.body.style.setProperty("--d-select-glyph-size", "30px");
    await render(<template><GlyphHost @value={{2}} /></template>);

    assert.deepEqual(
      size(find(".d-select__trigger .d-select__glyph img")),
      ["30px", "30px"],
      "the held image follows the variable"
    );

    await dSelect(".d-select").open();

    assert.deepEqual(
      size(glyphRow(1).querySelector(".d-select__glyph .d-icon")),
      ["30px", "30px"],
      "a listed icon follows the variable"
    );
    assert.deepEqual(
      size(glyphRow(2).querySelector(".d-select__glyph img")),
      ["30px", "30px"],
      "a listed image follows the variable"
    );
  });

  test("glyph: the held glyph sits level with the name in the field", async function (assert) {
    const style = document.createElement("style");
    style.textContent = `
      .glyph-box { display: flex; align-items: center; justify-content: center; width: 1em; height: 1em; }
      .glyph-box .d-icon { width: 60%; height: 60%; }
    `;
    // First in the head, so like a component's own stylesheet it loses a tie with the select's.
    document.head.prepend(style);
    this.glyphStyle = style;

    for (const value of [2, 4]) {
      await render(<template><GlyphHost @value={{value}} /></template>);

      const glyph = find(".d-select__trigger .d-select__glyph");
      const text = [...glyph.parentElement.childNodes].find(
        (node) => node.nodeType === Node.TEXT_NODE && node.textContent.trim()
      );
      const range = document.createRange();
      range.selectNodeContents(text);
      const name = range.getBoundingClientRect();
      const box = glyph.getBoundingClientRect();
      const middle = (rect) => (rect.top + rect.bottom) / 2;
      // The test container is scaled, so compare against a fraction of the glyph's own height.
      const tolerance = box.height / 10;

      assert.true(
        Math.abs(middle(box) - middle(name)) <= tolerance,
        `option ${value}: the glyph's middle is at ${middle(box)}, the name's at ${middle(name)}`
      );
    }

    const outer = find(".d-select__trigger .glyph-box").getBoundingClientRect();
    const icon = find(
      ".d-select__trigger .glyph-box .d-icon"
    ).getBoundingClientRect();
    const centre = (rect) => [
      Math.round((rect.left + rect.right) / 2),
      Math.round((rect.top + rect.bottom) / 2),
    ];
    assert.deepEqual(
      centre(icon),
      centre(outer),
      "a picture that lays out its own inner icon keeps it centred"
    );
  });

  test("glyph: a description starts under the name, not under the glyph", async function (assert) {
    await render(<template><GlyphHost /></template>);
    await dSelect(".d-select").open();

    const nameStart = (id) => {
      const label =
        glyphRow(id).querySelector(".d-select__glyph").parentElement;
      const text = [...label.childNodes].find(
        (node) => node.nodeType === Node.TEXT_NODE && node.textContent.trim()
      );
      const range = document.createRange();
      range.selectNodeContents(text);
      return range.getBoundingClientRect().left;
    };

    for (const id of [1, 2]) {
      const descriptionStart = glyphRow(id)
        .querySelector(".d-select__option-description")
        .getBoundingClientRect().left;

      assert.true(
        Math.abs(nameStart(id) - descriptionStart) < 1,
        `option ${id}: the description starts at ${descriptionStart}, under the name at ${nameStart(id)}`
      );
    }
    assert.true(
      Math.abs(nameStart(1) - nameStart(3)) < 1,
      "a described name lines up with an undescribed one"
    );
  });
});
module(
  "Integration | ui-kit | select | DSelect | create row placement",
  function (hooks) {
    setupRenderingTest(hooks);

    test("Enter after a partial match creates the typed text", async function (assert) {
      const onChange = sinon.spy();
      const items = [{ id: 1, name: "Apple" }];

      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createKeyed}}
            @onChange={{onChange}}
            @options={{items}}
          />
        </template>
      );
      await fillIn("[role='combobox']", "ap");
      await triggerKeyEvent("[role='combobox']", "keydown", "Enter");

      assert.strictEqual(
        onChange.lastCall?.args[0],
        "new:ap",
        "Enter picks the create row, not the partial match"
      );
    });

    test("the create row has a plus icon in place of a checkbox, says Add once, then the typed text", async function (assert) {
      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createKeyed}}
            @multiple={{true}}
            @options={{ITEMS}}
          />
        </template>
      );
      await click("[role='combobox']");
      assert
        .dom("[role='option'] .d-select__option-marker")
        .exists("the options draw their checkboxes");

      await fillIn("[role='combobox']", "dragonfruit");
      assert
        .dom("[role='option'].--create .d-select__option-marker")
        .doesNotExist("the create row draws no checkbox beside its plus");

      const text = find("[role='option'].--create").textContent.trim();
      assert.true(/^Add\b/.test(text), `starts with Add: ${text}`);
      assert.true(text.includes("dragonfruit"), "names the typed text");
      assert.strictEqual(text.match(/Add/g).length, 1, "says Add once");
      assert
        .dom("[role='option'].--create .d-icon-plus.d-select__option-icon")
        .exists({ count: 1 });
    });

    test("a list that takes new values says so above its options until something is typed", async function (assert) {
      const announce = spyAnnounce(this);
      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createKeyed}}
            @options={{ITEMS}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom(".d-select__type-hint")
        .hasText(i18n("d_select.search_or_add"));
      assert
        .dom(".d-select__type-hint ~ * [role='listbox']")
        .exists("it comes before the options, and is not one");

      await fillIn("[role='combobox']", "ap");
      assert.dom(".d-select__type-hint").doesNotExist();

      await fillIn("[role='combobox']", "");
      assert.dom(".d-select__type-hint").exists("it returns with the list");
      assert.strictEqual(
        announce
          .getCalls()
          .filter(({ args }) => args[0] === i18n("d_select.search_or_add"))
          .length,
        1,
        "it is spoken once per opening"
      );
    });

    test("an empty list that takes new values asks for one instead of finding nothing", async function (assert) {
      const announce = spyAnnounce(this);
      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createKeyed}}
            @options={{EMPTY}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert.dom(".d-select__empty").hasText(i18n("d_select.type_to_add"));
      assert.dom(".d-select__type-hint").doesNotExist("it is said once");
      assert.true(
        announce.calledWith(i18n("d_select.type_to_add")),
        "and spoken"
      );
    });

    test("nothing asks for typing at the limit or without a search field", async function (assert) {
      const held = [1];
      await render(
        <template>
          <DSelect
            class="full"
            @allowCreate={{true}}
            @createOption={{createKeyed}}
            @maximum={{1}}
            @multiple={{true}}
            @options={{ITEMS}}
            @value={{held}}
          />
          <DSelect
            class="static"
            @allowCreate={{true}}
            @createOption={{createKeyed}}
            @options={{ITEMS}}
            @variant="static"
          />
          <DSelect class="plain" @options={{ITEMS}} />
        </template>
      );

      for (const name of ["full", "static", "plain"]) {
        await dSelect(`.${name}`).open();
        assert.dom("[role='option']").exists(name);
        assert.dom(".d-select__type-hint").doesNotExist(name);
        await dSelect(`.${name}`).close();
      }
    });

    test("a held value no source lists is listed as the selected option", async function (assert) {
      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createTyped}}
            @options={{ITEMS}}
            @value="Night rides"
          />
        </template>
      );
      await click("[role='combobox']");

      const options = findAll("[role='option']");
      assert.strictEqual(options.length, ITEMS.length + 1);
      assert
        .dom(options[0])
        .hasText("Night rides")
        .hasAttribute("aria-selected", "true")
        .hasAttribute("aria-setsize", String(ITEMS.length + 1))
        .doesNotHaveClass("--create", "it is no longer an offer");

      await fillIn("[role='combobox']", ITEMS[0].name);
      assert
        .dom("[role='option'][data-value='Night rides']")
        .doesNotExist("a search lists what it finds");
    });

    test("a held value its server source doesn't answer with is listed as the selected option", async function (assert) {
      const load = (filter) =>
        Promise.resolve(filter ? ITEMS.slice(0, 1) : ITEMS);
      const resolveValue = (id) => Promise.resolve({ id, name: "Night rides" });
      const onChange = sinon.spy();
      await render(
        <template>
          <DSelect
            @load={{load}}
            @onChange={{onChange}}
            @resolveValue={{resolveValue}}
            @value={{99}}
          />
        </template>
      );
      await click("[role='combobox']");

      const options = findAll("[role='option']");
      assert.strictEqual(options.length, ITEMS.length + 1);
      assert
        .dom(options[0])
        .hasText("Night rides")
        .hasAttribute("aria-selected", "true")
        .hasClass("--active", "the list opens on it");

      await fillIn("[role='combobox']", "a");
      assert.dom("[role='option'][data-value='99']").doesNotExist();
    });

    test("a held value that is an extra option or that nothing knows isn't added to the list", async function (assert) {
      const load = () => Promise.resolve(ITEMS);
      const resolveValue = () => Promise.resolve(undefined);
      const extraOptions = () => [{ id: "all", name: "Everything" }];
      const value = tracked("all");
      await render(
        <template>
          <DSelect
            @extraOptions={{extraOptions}}
            @load={{load}}
            @resolveValue={{resolveValue}}
            @value={{value.value}}
          />
        </template>
      );
      await click("[role='combobox']");
      assert.dom("[role='option']").exists({ count: ITEMS.length + 1 });
      assert.dom("[role='option'][aria-selected='true']").exists({ count: 1 });
      await dSelect().close();

      value.value = "gone";
      await click("[role='combobox']");
      assert
        .dom("[role='option']")
        .exists({ count: ITEMS.length + 1 }, "there is nothing to list it as");
      assert.dom("[role='option'][aria-selected='true']").doesNotExist();
    });

    test("a held value a later page has is listed first, without loading that page", async function (assert) {
      const requests = [];
      const load = (_filter, { offset = 0 }) => {
        requests.push(offset);
        return Promise.resolve({
          options: Array.from({ length: 50 }, (_, index) => ({
            id: offset + index + 1,
            name: `Ride ${offset + index + 1}`,
          })),
          total: 5000,
        });
      };
      const resolveValue = (id) => Promise.resolve({ id, name: `Ride ${id}` });
      await render(
        <template>
          <DSelect
            @load={{load}}
            @resolveValue={{resolveValue}}
            @value={{4321}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom(findAll("[role='option']")[0])
        .hasText("Ride 4321")
        .hasAttribute("aria-selected", "true");
      assert.deepEqual(requests, [0], "only the first page is asked for");
    });

    test("a held value a source lists keeps its place", async function (assert) {
      const items = [
        { id: "Day rides", name: "Day rides" },
        { id: "Night rides", name: "Night rides" },
      ];
      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createTyped}}
            @options={{items}}
            @value="Night rides"
          />
        </template>
      );
      await click("[role='combobox']");

      assert.deepEqual(
        findAll("[role='option']").map((option) => option.dataset.value),
        ["Day rides", "Night rides"]
      );
    });

    test("a number id does not block creating the same text, but a create item whose key collides with a row is not offered", async function (assert) {
      const items = [{ id: 5, name: "Room 5" }];

      for (const [name, createOption, offered] of [
        ["a tag named 5 is not tag id 5", createKeyed, true],
        ["two rows can never share one key", createTyped, false],
      ]) {
        await render(
          <template>
            <DSelect
              @allowCreate={{true}}
              @createOption={{createOption}}
              @options={{items}}
            />
          </template>
        );
        await fillIn("[role='combobox']", "5");

        assert
          .dom("[role='option'].--create")
          .exists({ count: offered ? 1 : 0 }, name);
        await dSelect().close();
      }
    });

    test("while a query is pending the create row matches the rows shown", async function (assert) {
      const pending = deferredLoad();
      const asked = [];
      const allowCreate = sinon.spy(() => true);
      const load = (filter) => {
        asked.push(filter);
        return filter === "apx"
          ? pending.promise
          : Promise.resolve([{ id: 1, name: "Apple" }]);
      };

      await render(
        <template>
          <DSelect
            @allowCreate={{allowCreate}}
            @createOption={{createKeyed}}
            @load={{load}}
          />
        </template>
      );
      await click("[role='combobox']");
      await fillIn("[role='combobox']", "ap");
      assert.dom("[role='option'].--create").includesText("ap");

      const typing = fillIn("[role='combobox']", "apx");
      try {
        await waitUntil(() => asked.includes("apx"));
        assert
          .dom("[role='option'].--create")
          .exists("the create row stays while loading");
        assert.false(
          find("[role='option'].--create").textContent.includes("apx"),
          "it still offers the shown query's text"
        );
        assert.false(
          allowCreate.args.some(([filter]) => filter === "apx"),
          "allowCreate is not asked about the pending text"
        );
      } finally {
        pending.resolve([]);
        await typing;
        await settled();
      }

      assert
        .dom("[role='option'].--create")
        .includesText("apx", "once settled it offers the new text");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | cursor in a touch sheet",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      forceMobile();
      document.documentElement.classList.add("discourse-touch");
    });

    hooks.afterEach(function () {
      document.documentElement.classList.remove("discourse-touch");
    });

    /** Whether the row draws the cursor's fill and ring. */
    function showsCursor(row) {
      const style = getComputedStyle(row, "::after");
      return style.opacity === "1" && style.outlineStyle !== "none";
    }

    test("a multi typeahead's active row shows the cursor, so Enter's pick is seen", async function (assert) {
      await render(
        <template>
          <DSelect @multiple={{true}} @options={{ITEMS}} @variant="typeahead" />
        </template>
      );
      await click(".d-select__trigger");
      await fillIn(".fk-d-menu-modal .d-select__input", "a");

      const active = find(".fk-d-menu-modal .d-select__option.--active");
      assert.dom(active).exists("typing activates a row");
      assert.true(showsCursor(active), "the active row shows the cursor");
    });

    test("an arrow key in a static sheet shows the cursor on the row it reaches", async function (assert) {
      await render(
        <template><DSelect @options={{ITEMS}} @variant="static" /></template>
      );
      await click(".d-select__trigger");
      await triggerKeyEvent(document.activeElement, "keydown", "ArrowDown");

      const active = find(".fk-d-menu-modal .d-select__option.--active");
      assert.dom(active).exists("the arrow key moves the cursor");
      assert.true(showsCursor(active), "the row it reaches shows the cursor");
      assert.strictEqual(
        getComputedStyle(active).outlineStyle,
        "none",
        "the browser's own focus ring doesn't double the cursor"
      );
    });

    test("a static sheet opened without a visible focus, as by a tap, shows the cursor only after a key", async function (assert) {
      await render(
        <template><DSelect @options={{ITEMS}} @variant="static" /></template>
      );
      await click(".d-select__trigger");
      // Test clicks leave focus visible, so focus the row as a tap would.
      const entry = document.activeElement;
      entry.blur();
      entry.focus({ focusVisible: false });

      assert.dom(entry).hasClass("--active", "the sheet opens on the row");
      assert.false(showsCursor(entry), "the row shows no cursor");

      await triggerKeyEvent(entry, "keydown", "ArrowDown");
      const active = find(".fk-d-menu-modal .d-select__option.--active");
      assert.notStrictEqual(active, entry, "the arrow key moves the cursor");
      assert.true(showsCursor(active), "the row it reaches shows the cursor");
    });
  }
);
