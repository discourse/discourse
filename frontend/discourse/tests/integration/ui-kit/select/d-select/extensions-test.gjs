import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { trackedObject } from "@ember/reactive/collections";
import {
  click,
  fillIn,
  find,
  findAll,
  render,
  settled,
  setupOnerror,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  EngineProbe,
  Host,
  ITEMS,
  MultiLimitsHost,
  optionWithText,
  probedEngine,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import { extendSelects } from "discourse/tests/helpers/ui-kit/select/select-extension-helpers";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import { isSelectOption } from "discourse/ui-kit/select/-internals/engine/select-option";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

function contextState() {
  return trackedObject({
    instance: { label: "First" },
    label: "Tracked",
    show: true,
  });
}

module(
  "Integration | ui-kit | select | DSelect | extension contexts",
  function (hooks) {
    setupRenderingTest(hooks);

    test("content receives the names, the context data and the control", async function (assert) {
      let seen;
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.content((items, context) => {
            seen = context;
            return items;
          })
        )
      );
      const kind = { scope: "recipe" };
      const instance = { topicId: 7 };

      await render(
        <template>
          <DSelect
            @identifier="context-select"
            @instanceContext={{instance}}
            @kind="context-kind"
            @kindContext={{kind}}
            @options={{ITEMS}}
            @value={{2}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert.strictEqual(seen.kind, "context-kind", "the kind is its name");
      assert.strictEqual(
        seen.identifier,
        "context-select",
        "the identifier is the call site's name"
      );
      assert.strictEqual(
        seen.kindContext,
        kind,
        "the recipe context is passed as is"
      );
      assert.strictEqual(
        seen.instanceContext,
        instance,
        "the call-site context is passed as is"
      );
      assert.strictEqual(seen.control.value, 2, "the control reads the value");
      assert.strictEqual(
        seen.control.filter,
        "",
        "the control reads the filter"
      );
    });

    test("names default to undefined and context data to frozen empty objects", async function (assert) {
      let seen;
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.content((items, context) => {
            seen = context;
            return items;
          })
        )
      );

      await render(<template><DSelect @options={{ITEMS}} /></template>);
      await click("[role='combobox']");

      assert.true("kind" in seen, "the kind key is present");
      assert.strictEqual(seen.kind, undefined, "without a kind");
      assert.true("identifier" in seen, "the identifier key is present");
      assert.strictEqual(seen.identifier, undefined, "without an identifier");
      assert.deepEqual(
        seen.kindContext,
        {},
        "kindContext is empty without a recipe context"
      );
      assert.true(Object.isFrozen(seen.kindContext), "and frozen");
      assert.deepEqual(
        seen.instanceContext,
        {},
        "instanceContext is empty without a call-site context"
      );
      assert.true(Object.isFrozen(seen.instanceContext), "and frozen");
    });

    test("a new @instanceContext re-runs content extensions", async function (assert) {
      const state = contextState();
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.content((items, context) => [
            ...items,
            {
              id: "from-instance",
              name: `Row ${context.instanceContext.label}`,
            },
          ])
        )
      );

      await render(
        <template>
          <DSelect @instanceContext={{state.instance}} @options={{ITEMS}} />
        </template>
      );
      await click("[role='combobox']");
      assert.dom("[role='listbox']").includesText("Row First");

      state.instance = { label: "Second" };
      await settled();

      assert
        .dom("[role='listbox']")
        .includesText("Row Second", "the row follows the call-site context");
    });

    test("a content extension that reads tracked state re-runs when it changes", async function (assert) {
      const state = contextState();
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.content((items) => [
            ...items,
            { id: "tracked", name: `Row ${state.label}` },
          ])
        )
      );

      await render(<template><DSelect @options={{ITEMS}} /></template>);
      await click("[role='combobox']");
      assert.dom("[role='listbox']").includesText("Row Tracked");

      state.label = "Changed";
      await settled();

      assert
        .dom("[role='listbox']")
        .includesText("Row Changed", "the list follows the state it read");
    });

    test("change receives the names and the context data", async function (assert) {
      let seen;
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.change((next, context) => {
            seen = context;
            next();
          })
        )
      );
      const kind = { scope: "recipe" };
      const instance = { topicId: 7 };
      const onChange = () => {};

      await render(
        <template>
          <DSelect
            @identifier="change-select"
            @instanceContext={{instance}}
            @kind="change-kind"
            @kindContext={{kind}}
            @onChange={{onChange}}
            @options={{ITEMS}}
          />
        </template>
      );
      await click("[role='combobox']");
      await click(optionWithText("Banana"));

      assert.strictEqual(seen.kind, "change-kind", "the kind is passed");
      assert.strictEqual(
        seen.identifier,
        "change-select",
        "the identifier is passed"
      );
      assert.strictEqual(
        seen.kindContext,
        kind,
        "the recipe context is passed"
      );
      assert.strictEqual(
        seen.instanceContext,
        instance,
        "the call-site context is passed"
      );
      assert.strictEqual(seen.value, 2, "the next value is passed");
      assert.strictEqual(
        typeof seen.control?.reload,
        "function",
        "the change context carries the control"
      );
    });

    test("the control is one frozen object for the life of the select", async function (assert) {
      const controls = [];
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.content((items, context) => {
            controls.push(context.control);
            return items;
          })
        )
      );

      await render(
        <template><DSelect @options={{ITEMS}} @variant="button" /></template>
      );
      await click(".d-select__trigger");
      await fillIn(".d-select__filter", "an");

      assert.true(controls.length > 1, "the list was built more than once");
      assert.strictEqual(
        controls[0],
        controls.at(-1),
        "every build sees the same control, so it can key per-select state"
      );
      assert.true(Object.isFrozen(controls[0]), "the control is frozen");
    });

    test("an action row receives the control, not the engine", async function (assert) {
      const onChange = sinon.spy();
      let received;
      const items = [
        ...ITEMS,
        selectOption(
          { id: "pick", name: "Pick banana" },
          {
            onSelect: (_record, control) => {
              received = control;
              control.select(ITEMS[1]);
            },
          }
        ),
        selectOption(
          { id: "dismiss", name: "Dismiss" },
          { onSelect: (_record, control) => control.close() }
        ),
      ];

      await render(
        <template>
          <DSelect @onChange={{onChange}} @options={{items}} />
        </template>
      );
      await click("[role='combobox']");
      await click(optionWithText("Pick banana"));

      assert.true(onChange.calledOnce, "the row selected through the control");
      assert.strictEqual(
        onChange.firstCall.args[0],
        2,
        "with the item it chose"
      );
      assert.strictEqual(
        typeof received.revealMore,
        "undefined",
        "engine internals are not exposed to rows"
      );

      await click("[role='combobox']");
      await click(optionWithText("Dismiss"));

      assert
        .dom("[role='listbox']")
        .doesNotExist("the control closed the menu");
    });

    test("the control does nothing once the select is destroyed", async function (assert) {
      const state = contextState();
      const onChange = sinon.spy();
      let stored;
      const items = [
        ...ITEMS,
        selectOption(
          { id: "keep", name: "Keep control" },
          { onSelect: (_record, control) => (stored = control) }
        ),
      ];

      await render(
        <template>
          {{#if state.show}}
            <DSelect @onChange={{onChange}} @options={{items}} />
          {{/if}}
        </template>
      );
      await click("[role='combobox']");
      await click(optionWithText("Keep control"));

      state.show = false;
      await settled();
      stored.select(ITEMS[0]);
      stored.close();

      assert.true(onChange.notCalled, "a late select reaches no parent");
    });
  }
);

/** A promise with its resolve and reject exposed, so a test controls when work settles. */
function deferred() {
  let resolve, reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

/** An action row that (optionally) closes the select and starts an update running `work`. */
function updateRow(name, work, { close = true } = {}) {
  return selectOption(
    { id: `row-${name}`, name },
    {
      onSelect: (_record, control) => {
        if (close) {
          control.close();
        }
        control.update(work).catch(() => {});
      },
    }
  );
}

/**
 * The option with `text`, or a synchronous throw. An unawaited `click(undefined)` rejects outside
 * the test and aborts the whole run, so a click that is not awaited at once goes through here.
 */
function requireOption(text) {
  const option = optionWithText(text);
  if (!option) {
    throw new Error(`No option reads "${text}"`);
  }
  return option;
}

/**
 * Waits for the pending state, runs `whilePending`, then releases the work and the click. The
 * release runs even when an assertion throws, so a failure stays in its own test instead of
 * holding settledness until the suite times out.
 */
async function duringUpdate(gate, clicking, whilePending) {
  try {
    await waitFor(".d-select__pending-icon", { timeout: 2000 });
    await whilePending?.();
  } finally {
    gate.resolve();
    await clicking;
  }
}

class AsyncUpdateHost extends Component {
  @tracked value = this.args.value ?? (this.args.multiple ? [] : null);

  @action
  onChange(value) {
    this.value = value;
    this.args.onChanged?.(value);
  }

  <template>
    <EngineProbe
      @icon={{@icon}}
      @iconOnly={{@iconOnly}}
      @multiple={{@multiple}}
      @onChange={{this.onChange}}
      @options={{@options}}
      @showCaret={{@showCaret}}
      @texts={{hash ariaLabel=@label placeholder="Pick one"}}
      @value={{this.value}}
      @variant={{@variant}}
    />
  </template>
}

/** Renders an AsyncUpdateHost over `options` holding Apple, and opens it. */
async function openApple(options) {
  await render(
    <template><AsyncUpdateHost @options={{options}} @value={{1}} /></template>
  );
  await click("[role='combobox']");
}

class AsyncUpdateSelectionHost extends Component {
  @tracked value = this.args.value ?? null;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @onChange={{this.onChange}}
      @options={{@options}}
      @texts={{hash placeholder="Pick one"}}
      @value={{this.value}}
    >
      <:selection as |option|>
        {{~option.record.name~}}
      </:selection>
    </DSelect>
  </template>
}

module(
  "Integration | ui-kit | select | DSelect | async update",
  function (hooks) {
    setupRenderingTest(hooks);

    let announce;
    hooks.beforeEach(function () {
      // Records what the select asks to announce, without the live regions' real-time holds.
      announce = sinon.stub(this.owner.lookup("service:a11y"), "announce");
    });

    /** Items plus a row whose update waits on `gate`, then selects `pick`. */
    function suggestItems(gate, pick, { close = true } = {}) {
      return [
        ...ITEMS,
        updateRow(
          "Suggest",
          async (scope) => {
            await gate.promise;
            scope.select(pick);
          },
          { close }
        ),
      ];
    }

    test("a pending update shows the skeleton and a spinner in place of the caret, then the result", async function (assert) {
      const gate = deferred();
      const items = suggestItems(gate, ITEMS[1]);

      await openApple(items);
      await duringUpdate(gate, click(requireOption("Suggest")), () => {
        assert.true(
          find(".d-select__trigger").lastElementChild.classList.contains(
            "d-select__pending-icon"
          ),
          "the spinner takes the caret's place as the trigger's last child"
        );
        assert.dom(".d-select__caret").doesNotExist("the caret is replaced");
        assert
          .dom(".d-select__trigger .d-skeleton")
          .exists("the value slot shows the loading skeleton");
        assert
          .dom(".d-select__presentation")
          .hasClass("--loading", "the loading value is marked for styling");
        assert
          .dom(".d-select__trigger")
          .hasAttribute("aria-busy", "true", "the trigger region is busy");
        assert
          .dom("input[role='combobox']")
          .hasAttribute("aria-busy", "true", "the focused combobox is busy");
        assert
          .dom("input[role='combobox']")
          .hasValue("", "the input shows no stale label while pending");
      });

      assert
        .dom("input[role='combobox']")
        .hasValue("Banana", "the new value shows once the update ends");
      assert
        .dom(".d-select__presentation.--loading")
        .doesNotExist("the loading mark goes with the skeleton");
      assert.dom(".d-select__caret").exists("the caret is back");
      assert.dom(".d-select__pending-icon").doesNotExist("the spinner is gone");
      assert
        .dom(".d-select__trigger")
        .doesNotHaveAttribute("aria-busy", "the trigger is no longer busy");
      assert
        .dom("input[role='combobox']")
        .doesNotHaveAttribute("aria-busy", "the combobox is no longer busy");
    });

    test("an async update shows the skeleton in a :selection typeahead that keeps focus", async function (assert) {
      const gate = deferred();
      const items = suggestItems(gate, ITEMS[1]);

      await render(
        <template>
          <AsyncUpdateSelectionHost @options={{items}} @value={{1}} />
        </template>
      );
      await click("[role='combobox']");
      await duringUpdate(gate, click(requireOption("Suggest")), () => {
        assert
          .dom("input[role='combobox']")
          .isFocused(
            "focus stays in the input after the row closes the select"
          );
        assert
          .dom(".d-select__presentation .d-skeleton")
          .exists("the skeleton renders even though the input has focus");
      });

      const input = find("input[role='combobox']");
      assert.strictEqual(
        input.value,
        "Banana",
        "the new label lands in the input"
      );
      assert.strictEqual(
        input.selectionStart,
        0,
        "the label is selected from its start"
      );
      assert.strictEqual(
        input.selectionEnd,
        input.value.length,
        "to its end, ready to overtype"
      );
    });

    test("an async update keeps a button trigger's accessible name on the held value", async function (assert) {
      const gate = deferred();
      const items = suggestItems(gate, ITEMS[1]);

      await render(
        <template>
          <AsyncUpdateHost @options={{items}} @value={{1}} @variant="button" />
        </template>
      );
      await click(".d-select__trigger");
      await duringUpdate(gate, click(requireOption("Suggest")), () => {
        assert
          .dom(".d-select__trigger")
          .hasAttribute("aria-busy", "true", "the trigger is busy");
        assert.true(
          find(".d-select__trigger")
            .getAttribute("aria-label")
            .includes("Apple"),
          "the accessible name still carries the held value"
        );
        assert
          .dom(".d-select__trigger .d-skeleton")
          .exists("the value slot shows the skeleton");
      });

      assert
        .dom(".d-select__trigger")
        .includesText("Banana", "the new value shows once the update ends");
    });

    test("an async update spins an icon-only trigger even without a caret", async function (assert) {
      const gate = deferred();
      const items = suggestItems(gate, ITEMS[1]);

      await render(
        <template>
          <AsyncUpdateHost
            @icon="gear"
            @iconOnly={{true}}
            @label="Fruit"
            @options={{items}}
            @showCaret={{false}}
            @value={{1}}
            @variant="button"
          />
        </template>
      );
      assert.dom(".d-select__caret").doesNotExist("no caret to begin with");

      await click(".d-select__trigger");
      await duringUpdate(gate, click(requireOption("Suggest")), () => {
        assert
          .dom(".d-select__pending-icon")
          .exists("the spinner shows although the caret is hidden");
      });

      assert.dom(".d-select__pending-icon").doesNotExist("the spinner is gone");
      assert.dom(".d-select__caret").doesNotExist("the caret stays hidden");
    });

    test("an async update turns a multi-select's chips into skeletons", async function (assert) {
      const gate = deferred();
      const value = [1, 2];
      const items = suggestItems(gate, ITEMS[2]);

      await render(
        <template>
          <AsyncUpdateHost
            @multiple={{true}}
            @options={{items}}
            @value={{value}}
          />
        </template>
      );
      await click("[role='combobox']");
      await duringUpdate(gate, click(requireOption("Suggest")), () => {
        assert
          .dom(".d-select__chip.--loading .d-skeleton")
          .exists("the chips show the loading skeleton, marked for styling");
        assert
          .dom(".d-select__chip-list")
          .doesNotIncludeText(
            "Apple",
            "the held chips are replaced while pending"
          );
        assert
          .dom("input[role='combobox']")
          .hasAttribute("aria-busy", "true", "the combobox is busy");
      });

      assert
        .dom(".d-select__chip-list")
        .includesText(
          "Cherry pie",
          "the added chip shows once the update ends"
        );
      assert
        .dom(".d-select__chip.--loading")
        .doesNotExist("no chip keeps the loading mark");
      assert
        .dom(".d-select__chip-list")
        .includesText("Apple", "the held chips come back");
    });

    test("an async update on an empty select shows the loading state, and a multi-select's search says it is updating", async function (assert) {
      for (const [name, multiple, variant, input, placeholder] of [
        ["single", false, undefined, "input[role='combobox']", ""],
        [
          "multi",
          true,
          undefined,
          "input[role='combobox']",
          "Updating selection…",
        ],
        ["panel", true, "button", ".d-select__filter", "Updating selection…"],
      ]) {
        const gate = deferred();
        const items = [
          ...ITEMS,
          updateRow("Suggest", () => gate.promise, { close: !variant }),
        ];

        await render(
          <template>
            <AsyncUpdateHost
              @multiple={{multiple}}
              @options={{items}}
              @variant={{variant}}
            />
          </template>
        );
        await click(variant ? ".d-select__trigger" : "[role='combobox']");
        await duringUpdate(gate, click(requireOption("Suggest")), () => {
          if (!variant) {
            assert
              .dom(".d-select__trigger .d-skeleton")
              .exists(`${name}: the trigger shows the skeleton`);
          }
          assert.strictEqual(
            find(input).placeholder,
            placeholder,
            `${name}: the search placeholder`
          );
        });
        assert.notStrictEqual(
          find(input)?.placeholder,
          "Updating selection…",
          `${name}: the placeholder is restored`
        );
      }
    });

    test("an async update that clears, changes nothing, or fails restores the trigger", async function (assert) {
      const outcomes = [
        {
          name: "a clear",
          work: async (scope) => scope.clear(),
          value: "",
          placeholder: "Pick one",
        },
        {
          name: "no change",
          work: async () => {},
          value: "Apple",
          placeholder: "",
        },
        {
          name: "a failure",
          work: async () => {
            throw new Error("boom");
          },
          value: "Apple",
          placeholder: "",
        },
      ];

      for (const { name, work, value, placeholder } of outcomes) {
        const gate = deferred();
        const items = [
          ...ITEMS,
          updateRow("Suggest", async (scope) => {
            await gate.promise;
            await work(scope);
          }),
        ];

        await render(
          <template>
            <AsyncUpdateHost @options={{items}} @value={{1}} />
          </template>
        );
        await click("[role='combobox']");
        await duringUpdate(gate, click(requireOption("Suggest")));

        const input = find("input[role='combobox']");
        assert.strictEqual(
          input.value,
          value,
          `${name} leaves the right label`
        );
        assert.strictEqual(
          input.placeholder,
          placeholder,
          `${name} leaves the right placeholder`
        );
        assert
          .dom(".d-select__pending-icon")
          .doesNotExist(`${name} ends the pending state`);
      }
    });

    test("an async update yields to the user reopening the select or picking by hand", async function (assert) {
      const gate = deferred();
      const items = suggestItems(gate, ITEMS[1]);

      await openApple(items);
      const pending = [];
      await duringUpdate(gate, click(requireOption("Suggest")), async () => {
        await waitUntil(() => !find("[role='listbox']"));
        pending.push(click("[role='combobox']"));
        await waitFor("[role='listbox']");
        assert
          .dom(".d-select__pending-icon")
          .doesNotExist("reopening ends the pending state at once");
        pending.push(click(requireOption("Cherry pie")));
      });
      await Promise.all(pending);

      assert
        .dom("input[role='combobox']")
        .hasValue("Cherry pie", "the hand pick wins over the late result");
    });

    test("an async update ends at once when the user removes a chip with Backspace", async function (assert) {
      const gate = deferred();
      const value = [1, 2];
      const items = suggestItems(gate, ITEMS[2]);

      await render(
        <template>
          <AsyncUpdateHost
            @multiple={{true}}
            @options={{items}}
            @value={{value}}
          />
        </template>
      );
      await click("[role='combobox']");
      let pressing;
      await duringUpdate(gate, click(requireOption("Suggest")), async () => {
        await waitUntil(() => !find("[role='listbox']"));
        pressing = triggerKeyEvent(
          "input[role='combobox']",
          "keydown",
          "Backspace"
        );
        await waitUntil(() => !find(".d-select__pending-icon"));
        assert
          .dom(".d-select__chip .d-skeleton")
          .doesNotExist("the chips are back at once");
        assert
          .dom(".d-select__chip-list")
          .includesText("Apple", "the kept chip shows");
        assert
          .dom(".d-select__chip-list")
          .doesNotIncludeText("Banana", "only the removal applied");
      });
      await pressing;

      assert
        .dom(".d-select__chip-list")
        .doesNotIncludeText("Cherry pie", "the late add never lands");
    });

    test("an async update survives the close that resets a typed query", async function (assert) {
      const gate = deferred();
      const items = suggestItems(gate, ITEMS[1]);

      await render(
        <template><AsyncUpdateHost @options={{items}} @value={{1}} /></template>
      );
      await fillIn("input[role='combobox']", "Sugg");
      await duringUpdate(gate, click(requireOption("Suggest")), async () => {
        await waitUntil(() => !find("[role='listbox']"));
      });

      assert
        .dom("input[role='combobox']")
        .hasValue("Banana", "the update applied after the query was reset");
    });

    test("search ownership: a search edit cancels a waiting update", async function (assert) {
      for (const [name, variant, opener, edit, open = false] of [
        ["typing", undefined, "[role='combobox']", "type"],
        [
          "typing into the open list",
          undefined,
          "[role='combobox']",
          "type",
          true,
        ],
        ["composing", undefined, "[role='combobox']", "compose"],
        ["a search letter", "button", ".d-select__trigger", "key"],
        ["a static letter", "static", ".d-select__trigger", "key"],
      ]) {
        const gate = deferred();
        const items = suggestItems(gate, ITEMS[1], { close: !open });
        const changed = sinon.spy();
        await render(
          <template>
            <AsyncUpdateHost
              @onChanged={{changed}}
              @options={{items}}
              @value={{1}}
              @variant={{variant}}
            />
          </template>
        );
        await click(opener);
        const clicking = click(requireOption("Suggest"));
        let editing;
        await duringUpdate(gate, clicking, async () => {
          await waitUntil(() => open === !!find("[role='listbox']"));
          if (edit === "key") {
            editing = triggerKeyEvent(".d-select__trigger", "keydown", "B");
          } else {
            const input = find("input[role='combobox']");
            input.value = "b";
            input.dispatchEvent(
              new InputEvent("input", {
                bubbles: true,
                isComposing: edit === "compose",
              })
            );
          }
          await waitUntil(() => !find(".d-select__pending-icon"), {
            timeout: 2000,
            timeoutMessage: `${name}: the update kept waiting`,
          });
        });
        await editing;
        await settled();

        assert.deepEqual(changed.args, [], `${name}: the update wrote nothing`);
        if (edit === "compose") {
          assert
            .dom("input[role='combobox']")
            .hasValue("b", `${name}: the text being composed is kept`);
        }
      }
    });

    test("an async update announces its start and its outcome", async function (assert) {
      const gate = deferred();
      const items = suggestItems(gate, ITEMS[1]);

      await openApple(items);
      await duringUpdate(gate, click(requireOption("Suggest")), async () => {
        await waitUntil(() => announce.calledWithMatch("Updating selection"), {
          timeout: 2000,
        });
        assert.true(
          announce.calledWithMatch("Updating selection…"),
          "the start is announced while the update is pending"
        );
      });

      assert.true(
        announce.calledWithMatch("Selected Banana"),
        "the outcome names the selected item"
      );
    });

    test("an async update announces a synchronous set and a re-pick, but no start", async function (assert) {
      const items = [
        ...ITEMS,
        updateRow("Set", (scope) => scope.select(ITEMS[1])),
        updateRow("Repick", (scope) => scope.select(ITEMS[1])),
      ];

      await openApple(items);
      await click(optionWithText("Set"));

      assert.true(
        announce.calledWithMatch("Selected Banana"),
        "a programmatic set is announced"
      );
      assert.false(
        announce.calledWithMatch("Updating selection"),
        "a synchronous update never announces a start"
      );

      await click("[role='combobox']");
      announce.resetHistory();
      await click(optionWithText("Repick"));

      assert.true(
        announce.calledWith(
          i18n("d_select.option_selected", { item: "Banana" })
        ),
        "a programmatic re-pick of the held value is announced"
      );
    });

    test("an async update leaves hand picks unannounced", async function (assert) {
      await openApple(ITEMS);
      await click(optionWithText("Banana"));

      assert
        .dom("input[role='combobox']")
        .hasValue("Banana", "the hand pick applied");
      assert.false(
        announce.calledWithMatch("Selected"),
        "a hand pick is not announced"
      );
    });

    test("an async update announces a multi clear as one cleared selection", async function (assert) {
      const value = [1, 2];
      const items = [
        ...ITEMS,
        updateRow("Clear all", (scope) => scope.clear()),
      ];

      await render(
        <template>
          <AsyncUpdateHost
            @multiple={{true}}
            @options={{items}}
            @value={{value}}
          />
        </template>
      );
      await click("[role='combobox']");
      await click(optionWithText("Clear all"));

      assert.true(
        announce.calledWithMatch("Selection cleared"),
        "the clear is announced once, not as a removal"
      );
      assert.false(
        announce.calledWithMatch("Removed"),
        "no single removal is announced"
      );
    });

    test("an async update that changes nothing announces no outcome", async function (assert) {
      const items = [...ITEMS, updateRow("Check", async () => {})];

      await openApple(items);
      await click(optionWithText("Check"));

      assert.false(
        announce.calledWithMatch("Selected"),
        "nothing was selected"
      );
      assert.false(announce.calledWithMatch("cleared"), "nothing was cleared");
      assert.false(
        announce.calledWithMatch("Updating selection"),
        "an update that ends before the delay announces no start"
      );
    });

    test("an async update re-runs a content extension that reads pending", async function (assert) {
      const gate = deferred();
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.content((items, context) => [
            ...items,
            updateRow(
              context.control.pending ? "Loading suggestion" : "Suggest",
              async () => {
                await gate.promise;
              },
              { close: false }
            ),
          ])
        )
      );

      await openApple(ITEMS);
      await duringUpdate(gate, click(requireOption("Suggest")), async () => {
        await waitUntil(() => optionWithText("Loading suggestion"), {
          timeout: 2000,
        });
        assert.notStrictEqual(
          optionWithText("Loading suggestion"),
          undefined,
          "the row follows the pending state"
        );
      });

      assert.notStrictEqual(
        optionWithText("Suggest"),
        undefined,
        "the row returns once the update ends"
      );
    });

    test("an async update survives the select being unrendered mid-flight", async function (assert) {
      const gate = deferred();
      const visible = tracked(true);
      const items = suggestItems(gate, ITEMS[1]);

      await render(
        <template>
          {{#if visible.value}}
            <AsyncUpdateHost @options={{items}} @value={{1}} />
          {{/if}}
        </template>
      );
      await click("[role='combobox']");
      await duringUpdate(gate, click(requireOption("Suggest")), async () => {
        visible.value = false;
        await waitUntil(() => !find(".d-select__trigger"));
      });

      assert.dom(".d-select__trigger").doesNotExist("the select is gone");
    });
  }
);

/** Adds the `x-row` class to every row of every select. */
function addRowClass() {
  extendSelects((selects) =>
    selects.forAll((spec) =>
      spec.optionAttributes((attributes) => attributes.classes.push("x-row"))
    )
  );
}

module(
  "Integration | ui-kit | select | DSelect | item classes",
  function (hooks) {
    setupRenderingTest(hooks);

    test("item classes are added to option rows without replacing core classes", async function (assert) {
      extendSelects((selects) =>
        selects.forIdentifier("test-select", (spec) =>
          spec.optionAttributes((attributes, context) => {
            attributes.classes.push("x-extra", `x-item-${context.record.id}`);
          })
        )
      );

      await render(<template><Host @value={{2}} /></template>);
      await click("[role='combobox']");

      assert
        .dom("[role='option'].x-extra")
        .exists({ count: 3 }, "every option row gets the class");
      assert
        .dom(optionWithText("Banana"))
        .hasClass("x-item-2", "a class can depend on the row's item")
        .hasClass("d-select__option", "the core class stays")
        .hasClass("--selected", "the core state modifier stays");
    });

    test("row extensions receive the item, the names and the context data, without the control", async function (assert) {
      const seen = [];
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.optionAttributes((attributes, context) => {
            seen.push(context);
          })
        )
      );
      const items = [
        { id: 1, name: "Apple" },
        { id: 2, name: "Banana" },
      ];
      const kind = { scope: "recipe" };
      const instance = { topicId: 7 };

      await render(
        <template>
          <DSelect
            @identifier="item-class-select"
            @instanceContext={{instance}}
            @kind="item-class-kind"
            @kindContext={{kind}}
            @options={{items}}
          />
        </template>
      );
      await click("[role='combobox']");

      const apple = seen.find((context) => context.record?.id === 1);
      assert.true(!!apple, "the extension runs for the Apple row");
      assert.strictEqual(
        apple.record,
        items[0],
        "record is the raw source record"
      );
      assert.strictEqual(
        apple.identifier,
        "item-class-select",
        "identifier is @identifier"
      );
      assert.strictEqual(apple.kind, "item-class-kind", "kind is @kind");
      assert.strictEqual(
        apple.kindContext,
        kind,
        "kindContext is the recipe context"
      );
      assert.strictEqual(
        apple.instanceContext,
        instance,
        "instanceContext is the call-site context"
      );
      assert.false(
        "control" in apple,
        "the control's verbs are not offered at render time"
      );
      assert.false(apple.selected, "an unheld row is not selected");
      assert.false(apple.disabled, "an ordinary row is not disabled");
    });

    test("item classes follow the selection as it changes", async function (assert) {
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.optionAttributes((attributes, context) => {
            if (context.selected) {
              attributes.classes.push("is-held");
            }
          })
        )
      );
      const empty = [];

      await render(<template><MultiLimitsHost @value={{empty}} /></template>);
      await click("[role='combobox']");

      assert.dom("[role='option'].is-held").doesNotExist("nothing is held yet");

      await click(optionWithText("Banana"));
      assert
        .dom(optionWithText("Banana"))
        .hasClass("is-held", "picking a row passes selected: true");
      assert
        .dom("[role='option'].is-held")
        .exists({ count: 1 }, "only the picked row");

      await click(optionWithText("Banana"));
      assert
        .dom(optionWithText("Banana"))
        .doesNotHaveClass("is-held", "removing it passes selected: false");
    });

    test("item classes see rows disabled by the selection cap", async function (assert) {
      const disabledById = {};
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.optionAttributes((attributes, context) => {
            disabledById[context.record.id] = context.disabled;
            if (context.disabled) {
              attributes.classes.push("is-capped");
            }
          })
        )
      );
      const held = [1];

      await render(
        <template><MultiLimitsHost @maximum={{1}} @value={{held}} /></template>
      );
      await click("[role='combobox']");

      assert.deepEqual(
        disabledById,
        { 1: false, 2: true, 3: true },
        "unheld rows report disabled at the cap"
      );
      assert
        .dom("[role='option'].is-capped")
        .exists({ count: 2 }, "and can be styled from it");
    });

    test("item classes skip group headers and dividers", async function (assert) {
      addRowClass();
      const sectioned = [
        { id: 1, name: "Apple", section: "fruit" },
        { id: 2, name: "Apricot", section: "fruit" },
        { id: 3, name: "Beet", section: "vegetable" },
        { id: 4, name: "Kale", section: "leafy" },
      ];
      const groupHeader = (key) => (key === "fruit" ? "Fruit" : null);

      await render(
        <template>
          <DSelect
            @groupBy="section"
            @groupHeader={{groupHeader}}
            @identifier="test-select"
            @options={{sectioned}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom(".d-select__group-header")
        .exists("a labeled group renders a header");
      assert
        .dom(".d-select__divider")
        .exists("an unlabeled boundary renders a divider");
      assert
        .dom(".d-select__group-header.x-row")
        .doesNotExist("headers are not items");
      assert
        .dom(".d-select__divider.x-row")
        .doesNotExist("dividers are not items");
      assert
        .dom("[role='option'].x-row")
        .exists({ count: 4 }, "every option still gets the class");
    });

    test("item classes apply to the none row and the create row", async function (assert) {
      addRowClass();
      const createOption = (filter) => ({
        id: filter,
        name: filter,
      });

      await render(
        <template>
          <DSelect
            @allowCreate={{true}}
            @createOption={{createOption}}
            @identifier="test-select"
            @noneOption={{true}}
            @options={{ITEMS}}
            @texts={{hash noneLabel="None"}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom("[role='option'].--none")
        .hasClass("x-row", "the none row is an item");

      await fillIn("[role='combobox']", "dragonfruit");
      assert
        .dom("[role='option'].--create")
        .hasClass("x-row", "the create row is an item");
    });

    test("item classes start from a fresh row for every row and render", async function (assert) {
      const inputs = [];
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.optionAttributes((attributes, context) => {
            inputs.push({
              attributes,
              classes: attributes.classes,
              length: attributes.classes.length,
            });
            attributes.classes.push(`x-item-${context.record.id}`);
          })
        )
      );

      await render(<template><DSelect @options={{ITEMS}} /></template>);
      await click("[role='combobox']");
      await fillIn("[role='combobox']", "a");
      await fillIn("[role='combobox']", "");

      assert.true(
        inputs.length > ITEMS.length,
        "rows are transformed again after filtering"
      );
      assert.true(
        inputs.every(({ length }) => length === 0),
        "each input starts empty"
      );
      assert.strictEqual(
        new Set(inputs.map(({ attributes }) => attributes)).size,
        inputs.length,
        "every call gets its own attributes"
      );
      assert.strictEqual(
        new Set(inputs.map(({ classes }) => classes)).size,
        inputs.length,
        "and its own classes array"
      );
      for (const item of ITEMS) {
        assert
          .dom(`[role='option'].x-item-${item.id}`)
          .exists(
            { count: 1 },
            "a mutated input adds a class only to its own row"
          );
      }
    });

    test("item classes apply to action rows but not to chips or the trigger", async function (assert) {
      const items = [
        ...ITEMS,
        selectOption({ id: "action", name: "Action" }, { onSelect() {} }),
      ];
      const held = [1];
      addRowClass();

      await render(
        <template>
          <DSelect @multiple={{true}} @options={{items}} @value={{held}} />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom("[role='option'].x-row")
        .exists(
          { count: 4 },
          "the action row and ordinary options get the class"
        );
      assert.dom(".d-select__chip").exists("a held item renders a chip");
      assert
        .dom(".x-row")
        .exists({ count: 4 }, "chips and the trigger get no option classes");
    });

    test("item classes ignore empty and falsy entries", async function (assert) {
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.optionAttributes((attributes, context) => {
            if (context.record.id === 3) {
              attributes.classes.push(null, "", false);
            }
          })
        )
      );

      await render(<template><Host /></template>);
      await click("[role='combobox']");

      assert.deepEqual(
        [...optionWithText("Cherry").classList],
        [...optionWithText("Banana").classList],
        "falsy entries add no classes"
      );
      assert.deepEqual(
        [...optionWithText("Banana").classList],
        ["d-select__option"],
        "an empty result leaves only the core class"
      );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | transformer safeguard",
  function (hooks) {
    setupRenderingTest(hooks);

    function numbered(count, offset = 0) {
      return Array.from({ length: count }, (_, i) => ({
        id: offset + i + 1,
        name: `Item ${offset + i + 1}`,
        section: (offset + i) % 2 ? "odd" : "even",
      }));
    }

    function spyAnnounce(context) {
      return sinon.spy(getOwner(context).lookup("service:a11y"), "announce");
    }

    function countAnnounced(announce, key, count) {
      return announce.withArgs(i18n(`d_select.${key}`, { count }), "polite")
        .callCount;
    }

    function setSizes() {
      return [
        ...document.querySelectorAll("ul[role='listbox'] > [role='option']"),
      ].map((option) => option.getAttribute("aria-setsize"));
    }

    test("a client list is sized by the rows a transformer keeps or adds", async function (assert) {
      const announce = spyAnnounce(this);
      let transform;
      extendSelects((selects) =>
        selects.forAll((spec) => spec.content((items) => transform(items)))
      );

      for (const { name, change, items, sizes, count, silent } of [
        {
          name: "kept rows",
          change: (rows) => rows.slice(0, 2),
          items: numbered(5),
          sizes: ["2", "2"],
          count: 2,
          silent: [5],
        },
        {
          name: "added rows",
          change: (rows) => [
            ...rows,
            { id: "extra-1", name: "Extra 1" },
            { id: "extra-2", name: "Extra 2" },
          ],
          items: numbered(3),
          sizes: ["5", "5", "5", "5", "5"],
          count: 5,
          silent: [],
        },
      ]) {
        transform = change;
        announce.resetHistory();

        await render(
          <template><DSelect @options={{items}} @variant="button" /></template>
        );
        await click(".d-select__trigger");

        assert.deepEqual(setSizes(), sizes, `${name}: every row says ${count}`);
        assert.strictEqual(
          countAnnounced(announce, "results_count", count),
          1,
          `${name}: the announced count matches the set size`
        );
        for (const sourceCount of silent) {
          assert.strictEqual(
            countAnnounced(announce, "results_count", sourceCount),
            0,
            `${name}: the source's own count is never announced`
          );
        }
      }
    });

    test("a grouped client list is counted from its options, not its headers", async function (assert) {
      const announce = spyAnnounce(this);
      extendSelects((selects) =>
        selects.forAll((spec) => spec.content((items) => items.slice(0, 2)))
      );
      const items = numbered(5);
      const groupHeader = (key) => (key === "even" ? "Even" : "Odd");

      await render(
        <template>
          <DSelect
            @groupBy="section"
            @groupHeader={{groupHeader}}
            @options={{items}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");

      assert
        .dom("ul[role='listbox'] > .d-select__group-header")
        .exists("a header leads the list");
      assert.deepEqual(setSizes(), ["2", "2"], "both kept rows say 2");
      assert.strictEqual(
        countAnnounced(announce, "results_count", 2),
        1,
        "the count skips the header to find the set size"
      );
    });

    test("a none row counts in the announcement as it does in the set size", async function (assert) {
      const announce = spyAnnounce(this);
      const items = numbered(3);

      await render(
        <template>
          <DSelect
            @noneOption={{true}}
            @options={{items}}
            @texts={{hash noneLabel="None"}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");

      assert.deepEqual(setSizes(), ["4", "4", "4", "4"], "four options");
      assert.strictEqual(
        countAnnounced(announce, "results_count", 4),
        1,
        "four results are announced"
      );
    });

    test("a client list that changes while open still announces its new count", async function (assert) {
      const announce = spyAnnounce(this);
      const items = tracked(numbered(3));

      await render(
        <template>
          <DSelect @options={{items.value}} @variant="button" />
        </template>
      );
      await click(".d-select__trigger");
      assert.strictEqual(
        countAnnounced(announce, "results_count", 3),
        1,
        "opening announces the count"
      );

      items.value = numbered(5);
      await settled();

      assert.deepEqual(
        setSizes(),
        ["5", "5", "5", "5", "5"],
        "the rows carry the new size"
      );
      assert.strictEqual(
        countAnnounced(announce, "results_count", 5),
        1,
        "nothing else reports the change, so the count is announced"
      );
    });

    test("a paged set is the declared total plus the transformer's net change, and paging does not re-announce an estimate that moved", async function (assert) {
      const announce = spyAnnounce(this);
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.content((options) =>
            options.filter(({ record }) => record.id % 4 !== 0)
          )
        )
      );
      const load = (_filter, { offset = 0 }) => ({
        options: numbered(20, offset),
        total: 100,
      });

      await render(
        <template>
          <EngineProbe @debounce={{false}} @load={{load}} @variant="button" />
        </template>
      );
      await click(".d-select__trigger");
      assert.strictEqual(setSizes().length, 15, "fifteen of twenty rows show");
      assert.true(
        setSizes().every((size) => size === "95"),
        "the set is 100 less the 5 hidden so far"
      );
      assert.strictEqual(
        countAnnounced(announce, "results_count", 95),
        1,
        "opening announces the estimate"
      );

      probedEngine().revealMore();
      await settled();

      assert.true(
        setSizes().every((size) => size === "90"),
        "the rows carry the new estimate"
      );
      assert.strictEqual(
        countAnnounced(announce, "results_count", 90),
        0,
        "more rows for the same query do not announce a new count"
      );
    });

    test("a set holding only the create row announces its one option", async function (assert) {
      const announce = spyAnnounce(this);
      const items = [];
      const createOption = (filter) => ({ id: `new:${filter}`, name: filter });
      await render(
        <template>
          <EngineProbe
            @allowCreate={{true}}
            @createOption={{createOption}}
            @options={{items}}
            @variant="button"
          />
        </template>
      );
      probedEngine().setFilter("Pear");
      await click(".d-select__trigger");

      assert.deepEqual(setSizes(), ["1"], "the create row sizes its set");
      assert.strictEqual(
        countAnnounced(announce, "results_count", 1),
        1,
        "the announced count includes the create row"
      );
    });

    test("slow reveals that grow the list keep paging after the skeletons go", async function (assert) {
      const items = numbered(100);
      let release;
      const load = (_filter, { offset = 0 }) =>
        offset === 0
          ? { options: items.slice(0, 10), hasMore: true }
          : new Promise((resolve) => {
              release = () =>
                resolve({
                  options: items.slice(offset, offset + 10),
                  hasMore: true,
                });
            });
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.content((options) =>
            options.filter(({ record }) => record.id % 2 === 1)
          )
        )
      );
      await render(
        <template>
          <EngineProbe @debounce={{false}} @load={{load}} @variant="button" />
        </template>
      );
      await click(".d-select__trigger");
      const engine = probedEngine();

      const hasFrontier = () =>
        release && find("ul[role='listbox'] .d-select__skeleton");
      for (let i = 0; i < 3; i++) {
        release = undefined;
        assert.true(
          engine.revealMore(),
          "a growing list accepts another reveal"
        );
        try {
          await waitUntil(hasFrontier);
          assert.strictEqual(
            setSizes().length,
            (i + 1) * 5,
            "only settled options show during the request"
          );
        } finally {
          release?.();
        }
        await settled();
        assert.strictEqual(
          setSizes().length,
          (i + 2) * 5,
          "new visible options replace the skeletons"
        );
      }
      assert.true(
        engine.canRevealMore,
        "slow visible growth never trips the brake"
      );
    });
  }
);

const ORIGINAL_ROWS = [
  { id: 1, name: "Apple" },
  { id: 2, name: "Apricot" },
  { id: 3, name: "Beet" },
];
const SUGGESTED_ROWS = [
  { id: 10, name: "Suggested ten" },
  { id: 11, name: "Suggested eleven" },
];

/**
 * A suggester written as a source swap: an action row flips a mode kept in the setup closure (one
 * per select) and starts a new query, and the `load` extension answers that query from the
 * suggestion source.
 */
function registerSuggester({ suggest } = {}) {
  const calls = { original: [], suggest: [] };

  const original = (filter, { offset = 0 } = {}) => {
    calls.original.push({ filter, offset });
    const term = filter.toLowerCase();
    return {
      options: ORIGINAL_ROWS.filter((row) =>
        row.name.toLowerCase().includes(term)
      ),
      hasMore: false,
    };
  };
  const suggestLoad = (filter, { offset = 0 } = {}) => {
    calls.suggest.push({ filter, offset });
    return suggest ? suggest() : { options: SUGGESTED_ROWS, hasMore: false };
  };

  extendSelects((selects) =>
    selects.forIdentifier("suggester", (spec) => {
      let suggesting = false;

      spec.content((options) => {
        const toggle = suggesting
          ? selectOption(
              { id: "back", name: "Back to results" },
              {
                onSelect: (_record, control) => {
                  suggesting = false;
                  control.reload();
                },
              }
            )
          : selectOption(
              { id: "suggest", name: "Suggest tags" },
              {
                onSelect: (_record, control) => {
                  suggesting = true;
                  control.reload();
                },
              }
            );
        return [toggle, ...options];
      });

      spec.load((load, context) => {
        if (!suggesting) {
          return load;
        }
        if (context.filter) {
          suggesting = false;
          return load;
        }
        return suggestLoad;
      });
    })
  );

  return { original, calls };
}

class SuggesterHost extends Component {
  @tracked value = [];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @debounce={{false}}
      @identifier="suggester"
      @load={{@load}}
      @multiple={{true}}
      @onChange={{this.onChange}}
      @value={{this.value}}
    >
      <:selection as |option|>
        {{~option.record.name~}}
      </:selection>
    </DSelect>
  </template>
}

function numberedRows(count) {
  return Array.from({ length: count }, (_, i) => ({
    id: i + 1,
    name: `Row ${i + 1}`,
  }));
}

module(
  "Integration | ui-kit | select | DSelect | load extensions",
  function (hooks) {
    setupRenderingTest(hooks);

    const QUERY = ".d-select__trigger [role='combobox']";

    function optionNames() {
      return [
        ...document.querySelectorAll("ul[role='listbox'] > [role='option']"),
      ].map((option) => option.textContent.trim());
    }

    test("a suggest row swaps the source for the next query", async function (assert) {
      const { original, calls } = registerSuggester();

      await render(<template><SuggesterHost @load={{original}} /></template>);
      await click(QUERY);
      assert.deepEqual(
        optionNames(),
        ["Suggest tags", "Apple", "Apricot", "Beet"],
        "the original source answers first"
      );

      await click(optionWithText("Suggest tags"));

      assert.deepEqual(
        optionNames(),
        ["Back to results", "Suggested ten", "Suggested eleven"],
        "the suggestions replace the original rows"
      );
      assert.deepEqual(
        calls.suggest,
        [{ filter: "", offset: 0 }],
        "the suggestion source was asked once, for its first page"
      );
    });

    test("going back restores the original source from its first page", async function (assert) {
      const { original, calls } = registerSuggester();

      await render(<template><SuggesterHost @load={{original}} /></template>);
      await click(QUERY);
      await click(optionWithText("Suggest tags"));

      await click(optionWithText("Suggested ten"));
      await click(optionWithText("Back to results"));

      assert.deepEqual(
        optionNames(),
        ["Suggest tags", "Apple", "Apricot", "Beet"],
        "the original rows come back on their own, not after the suggestions"
      );
      assert.deepEqual(
        calls.original.at(-1),
        { filter: "", offset: 0 },
        "the original source was asked for its first page again"
      );
      assert
        .dom(".d-select__chip")
        .includesText("Suggested ten", "the picked suggestion keeps its name");
    });

    test("typing leaves suggest mode", async function (assert) {
      const { original, calls } = registerSuggester();

      await render(<template><SuggesterHost @load={{original}} /></template>);
      await click(QUERY);
      await click(optionWithText("Suggest tags"));

      await fillIn(QUERY, "ap");
      assert.deepEqual(
        optionNames(),
        ["Suggest tags", "Apple", "Apricot"],
        "the typed query is answered by the original source"
      );
      assert.deepEqual(
        calls.original.at(-1),
        { filter: "ap", offset: 0 },
        "with the typed filter"
      );

      await fillIn(QUERY, "");
      assert.deepEqual(
        optionNames(),
        ["Suggest tags", "Apple", "Apricot", "Beet"],
        "clearing the filter shows the normal list"
      );
    });

    test("a reload that lands before any loading state is announced as a new query", async function (assert) {
      const announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );
      let size = 60;
      const load = (_filter, { offset = 0 }) => ({
        options: Array.from({ length: size }, (_, i) => ({
          id: offset + i + 1,
          name: `Row ${offset + i + 1}`,
        })),
        total: size,
        hasMore: false,
      });

      await render(
        <template>
          <EngineProbe @debounce={{false}} @load={{load}} @variant="button" />
        </template>
      );
      await click(".d-select__trigger");
      const list = find("ul[role='listbox']");
      size = 40;
      probedEngine().control.reload();
      await settled();

      assert.strictEqual(
        find("ul[role='listbox']"),
        list,
        "the rows never gave way to the loading skeleton"
      );
      assert.strictEqual(
        announce.withArgs(
          i18n("d_select.results_count", { count: 40 }),
          "polite"
        ).callCount,
        1,
        "the reloaded count is announced"
      );
    });

    test("a slow swap shows the loading skeleton, not the reveal skeleton", async function (assert) {
      let release;
      const { original } = registerSuggester({
        suggest: () =>
          new Promise((resolve) => {
            release = () =>
              resolve({ options: SUGGESTED_ROWS, hasMore: false });
          }),
      });

      await render(<template><SuggesterHost @load={{original}} /></template>);
      await click(QUERY);
      const picked = click(requireOption("Suggest tags"));
      await waitUntil(() => release);
      await waitFor(".d-select__listbox.--loading .d-select__skeleton");

      assert
        .dom(
          "ul[role='listbox']:not(.d-select__listbox.--loading) .d-select__skeleton"
        )
        .doesNotExist("a swap is not more rows for the same query");

      release();
      await picked;
      await settled();
      assert.deepEqual(
        optionNames(),
        ["Back to results", "Suggested ten", "Suggested eleven"],
        "the suggestions land"
      );
    });

    test("a fast reload clears the cursor even when the rows stay identical", async function (assert) {
      const load = () => numberedRows(3);
      await render(
        <template>
          <EngineProbe @debounce={{false}} @load={{load}} @variant="button" />
        </template>
      );
      await click(".d-select__trigger");
      const query = ".d-select__filter";
      await triggerKeyEvent(query, "keydown", "ArrowDown");
      assert
        .dom(query)
        .hasAttribute(
          "aria-activedescendant",
          /.+/,
          "the cursor is on a row before reload"
        );
      const list = find("ul[role='listbox']");
      probedEngine().control.reload();
      await settled();
      assert.strictEqual(
        find("ul[role='listbox']"),
        list,
        "the list stayed mounted through the fast reload"
      );
      assert
        .dom(query)
        .doesNotHaveAttribute(
          "aria-activedescendant",
          "a new query clears the cursor"
        );
    });

    test("a load extension may update tracked state, and an empty reload reports again", async function (assert) {
      const calls = tracked(0);
      const announce = sinon.spy(
        getOwner(this).lookup("service:a11y"),
        "announce"
      );
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.load((load) => {
            calls.value++;
            return load;
          })
        )
      );
      const load = () => [];
      await render(
        <template>
          <span class="loader-calls">{{calls.value}}</span><EngineProbe
            @debounce={{false}}
            @load={{load}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");
      assert
        .dom(".loader-calls")
        .hasText("1", "the transformer writes outside render");
      assert.strictEqual(
        announce.withArgs(i18n("d_select.no_results"), "polite").callCount,
        1,
        "the first empty result is announced"
      );
      probedEngine().control.reload();
      await settled();
      assert
        .dom(".loader-calls")
        .hasText("2", "reload resolves the transformer again");
      assert.strictEqual(
        announce.withArgs(i18n("d_select.no_results"), "polite").callCount,
        2,
        "the new empty query is announced again"
      );
    });

    module("windowed", function (windowedHooks) {
      windowedHooks.beforeEach(function () {
        enableVirtualization();
      });

      windowedHooks.afterEach(function () {
        disableVirtualization();
      });

      test("a fast reload resets the real window's scroll without replacing its viewport", async function (assert) {
        const load = () => numberedRows(60);
        await render(
          <template>
            {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
            <style>
              .d-virtual-list {
                height: 200px;
                overflow-y: auto;
              }
            </style>
            <EngineProbe @debounce={{false}} @load={{load}} @variant="button" />
          </template>
        );
        await click(".d-select__trigger");
        const viewport = find(".d-virtual-list");
        assert.true(
          document.querySelectorAll("ul[role='listbox'] > [role='option']")
            .length < 60,
          "only the real window is mounted"
        );
        viewport.scrollTop = viewport.scrollHeight;
        await settled();
        assert.true(viewport.scrollTop > 0, "the viewport was scrolled");
        probedEngine().control.reload();
        await settled();
        assert.strictEqual(
          find(".d-virtual-list"),
          viewport,
          "the fast reload kept the viewport mounted"
        );
        assert.strictEqual(
          viewport.scrollTop,
          0,
          "the real window returns to the top"
        );
        assert
          .dom(`${"ul[role='listbox'] > [role='option']"}[data-index='0']`)
          .exists("the first row is mounted again");
      });
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | extensions",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a load extension that wraps the source keeps the paging cursor", async function (assert) {
      extendSelects((selects) =>
        selects.forKind("paged-recipe", (spec) =>
          spec.load((load) => (query, opts) => load(query, opts))
        )
      );
      const cursors = [];
      const pages = [];
      const load = (_query, opts = {}) => {
        cursors.push(opts.cursor);
        pages.push(opts.page);
        return {
          options: [{ id: cursors.length, name: `Item ${cursors.length}` }],
          hasMore: true,
          cursor: `after-${cursors.length}`,
        };
      };

      await render(
        <template>
          <EngineProbe
            @debounce={{false}}
            @kind="paged-recipe"
            @load={{load}}
          />
        </template>
      );
      await click("[role='combobox']");
      probedEngine().revealMore();
      await settled();

      assert.deepEqual(
        cursors.slice(0, 2),
        [undefined, "after-1"],
        "the wrapped source receives the cursor its previous page returned"
      );
      assert.deepEqual(
        pages.slice(0, 2),
        [1, 2],
        "the wrapped source receives the page number"
      );
    });

    test("row classes compose general to specific", async function (assert) {
      extendSelects((selects) => {
        selects.forIdentifier("composer-tags", (spec) =>
          spec.optionAttributes((attributes) =>
            attributes.classes.push("x-identifier")
          )
        );
        selects.forKind("tag-chooser", (spec) =>
          spec.optionAttributes((attributes) =>
            attributes.classes.push("x-kind")
          )
        );
        selects.forAll((spec) =>
          spec.optionAttributes((attributes) =>
            attributes.classes.push("x-all")
          )
        );
      });

      await render(
        <template>
          <DSelect
            @identifier="composer-tags"
            @kind="tag-chooser"
            @options={{ITEMS}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert.deepEqual(
        [...optionWithText("Apple").classList].filter((name) =>
          name.startsWith("x-")
        ),
        ["x-all", "x-kind", "x-identifier"]
      );
    });

    test("setup state is per rendered select and drives re-renders", async function (assert) {
      extendSelects((selects) =>
        selects.forKind("toggler", (spec) => {
          const state = trackedObject({ on: false });
          spec.content((options) => [
            selectOption(
              {
                id: "toggle",
                name: state.on ? "Toggle is on" : "Toggle is off",
              },
              {
                onSelect() {
                  state.on = !state.on;
                },
              }
            ),
            ...options,
          ]);
        })
      );

      await render(
        <template>
          <DSelect @identifier="first" @kind="toggler" @options={{ITEMS}} />
          <DSelect @identifier="second" @kind="toggler" @options={{ITEMS}} />
        </template>
      );

      const [first, second] = document.querySelectorAll("[role='combobox']");
      await click(first);
      await click(optionWithText("Toggle is off"));
      assert.notStrictEqual(
        optionWithText("Toggle is on"),
        undefined,
        "the row follows its select's tracked state"
      );

      await click(second);
      assert.notStrictEqual(
        optionWithText("Toggle is off"),
        undefined,
        "the other select kept its own state"
      );
    });

    test("@identifier still names the menu", async function (assert) {
      await render(
        <template>
          <DSelect
            @identifier="named-menu"
            @kind="named-kind"
            @options={{ITEMS}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom(".named-menu-trigger")
        .hasAttribute("data-identifier", "named-menu", "the trigger is named");
      assert
        .dom(".named-menu-content")
        .hasAttribute("data-identifier", "named-menu", "the content is named");
      assert
        .dom("[data-identifier='named-kind']")
        .doesNotExist("the kind does not name the menu");
    });
  }
);

/** Registers one `spec.config` callback for every select. */
function overrideConfig(callback) {
  extendSelects((selects) => selects.forAll((spec) => spec.config(callback)));
}

const MANY = Array.from({ length: 30 }, (_, i) => ({
  id: i + 1,
  name: `Row ${i + 1}`,
}));

/** Renders a static select holding Apple. */
function renderStatic() {
  return render(
    <template>
      <DSelect @options={{ITEMS}} @value={{1}} @variant="static" />
    </template>
  );
}

/** A `recipe` select whose option rows show the resolved `prefix` before the name. */
const PrefixSelect = <template>
  <DSelect
    @identifier={{@identifier}}
    @kind="recipe"
    @kindConfig={{hash prefix=@prefix}}
    @options={{ITEMS}}
  >
    <:option as |option config|>
      {{~concat config.prefix " " option.record.name~}}
    </:option>
  </DSelect>
</template>;

module(
  "Integration | ui-kit | select | DSelect | extensions | options and rows",
  function (hooks) {
    setupRenderingTest(hooks);

    test("caretIcon sets the caret and how it turns", async function (assert) {
      overrideConfig(() => ({
        caretIcon: { open: "chevron-up", closed: "chevron-right" },
      }));

      await renderStatic();
      assert.dom(".d-select__caret").hasClass("d-icon-chevron-right");

      await click("[role='combobox']");
      assert.dom(".d-select__caret").hasClass("d-icon-chevron-right");
      assert.strictEqual(
        getComputedStyle(find(".d-select__caret")).rotate,
        "-90deg",
        "it turns to point up"
      );
    });

    test("caretIcon overrides the call site's @caretIcon", async function (assert) {
      overrideConfig(() => ({ caretIcon: "caret-down" }));

      await render(
        <template>
          <DSelect
            @caretIcon="angles-down"
            @options={{ITEMS}}
            @value={{1}}
            @variant="static"
          />
        </template>
      );

      assert.dom(".d-select__caret").hasClass("d-icon-caret-down");
    });

    test("markerIcon marks the held option of every select", async function (assert) {
      overrideConfig(() => ({ markerIcon: "star" }));

      await render(
        <template><DSelect @options={{ITEMS}} @value={{1}} /></template>
      );
      await click("[role='combobox']");

      assert
        .dom("[role='option'][aria-selected='true'] .d-select__option-marker")
        .hasClass("d-icon-star");
    });

    test("markerIcon can be a pair", async function (assert) {
      overrideConfig(() => ({
        markerIcon: { selected: "far-circle-dot", unselected: "far-circle" },
      }));

      await render(
        <template><DSelect @options={{ITEMS}} @value={{1}} /></template>
      );
      await click("[role='combobox']");

      assert
        .dom(
          "[role='option'][aria-selected='false'] .d-select__option-marker.--pair .d-icon-far-circle"
        )
        .exists();
    });

    test("showCaret hides the caret", async function (assert) {
      overrideConfig(() => ({ showCaret: false }));

      await renderStatic();

      assert.dom(".d-select__caret").doesNotExist();
    });

    test("icon renders a leading icon", async function (assert) {
      overrideConfig(() => ({ icon: "gear" }));

      await renderStatic();

      assert.dom(".d-select__leading-icon").hasClass("d-icon-gear");
    });

    test(`clearMode "button" offers the clear control`, async function (assert) {
      overrideConfig(() => ({ clearMode: "button" }));

      await renderStatic();

      assert.dom(".d-select__clear").exists();
    });

    for (const [name, partial] of [
      ["clearMode", { clearMode: "button" }],
      ["noneOption", { noneOption: true }],
    ]) {
      test(`${name} from an extension on a @clearMode="never" select asserts`, async function (assert) {
        const messages = [];
        setupOnerror((error) => messages.push(error.message));
        overrideConfig(() => partial);

        await render(
          <template>
            <DSelect @clearMode="never" @options={{ITEMS}} @value={{1}} />
          </template>
        );

        assert.true(
          messages.some(
            (message) =>
              message.includes(`@clearMode="never"`) &&
              message.includes("current.clearMode")
          ),
          `the assertion says how an extension can skip such selects: ${messages}`
        );
      });
    }

    test("an extension that skips selects that can't be emptied leaves them alone", async function (assert) {
      const messages = [];
      setupOnerror((error) => messages.push(error.message));
      overrideConfig((current) =>
        current.clearMode === "never" ? {} : { clearMode: "button" }
      );

      await render(
        <template>
          <div class="kept">
            <DSelect @clearMode="never" @options={{ITEMS}} @value={{1}} />
          </div>
          <div class="optional">
            <DSelect @options={{ITEMS}} @value={{1}} />
          </div>
        </template>
      );

      assert.deepEqual(messages, [], "nothing asserts");
      assert.dom(".kept .d-select__clear").doesNotExist();
      assert.dom(".optional .d-select__clear").exists();
    });

    test("ariaRequired from an extension says the field is required", async function (assert) {
      overrideConfig(() => ({ ariaRequired: true }));

      await renderStatic();

      assert.dom(".d-select").hasAria("required", "true");
    });

    test("placeholder reaches the static and typeahead triggers", async function (assert) {
      overrideConfig(() => ({ texts: { placeholder: "From extension" } }));

      await render(
        <template>
          <div class="static-host">
            <DSelect
              @options={{ITEMS}}
              @texts={{hash placeholder="From call site"}}
              @variant="static"
            />
          </div>
          <div class="typeahead-host">
            <DSelect
              @options={{ITEMS}}
              @texts={{hash placeholder="From call site"}}
            />
          </div>
        </template>
      );

      assert
        .dom(".static-host .d-select__placeholder")
        .hasText("From extension", "the static trigger shows it");
      assert
        .dom(".typeahead-host [role='combobox']")
        .hasAttribute(
          "placeholder",
          "From extension",
          "the typeahead input shows it"
        );
    });

    test("placeholder reaches the multi-select input", async function (assert) {
      overrideConfig(() => ({ texts: { placeholder: "From extension" } }));
      const none = [];

      await render(
        <template>
          <DSelect @multiple={{true}} @options={{ITEMS}} @value={{none}} />
        </template>
      );

      assert
        .dom(".d-select__input")
        .hasAttribute("placeholder", "From extension");
    });

    test("searchPlaceholder reaches the panel filter", async function (assert) {
      overrideConfig(() => ({ texts: { searchPlaceholder: "Find a fruit" } }));

      await render(
        <template><DSelect @options={{ITEMS}} @variant="button" /></template>
      );
      await click(".d-select__trigger");

      assert
        .dom(".d-select__filter")
        .hasAttribute("placeholder", "Find a fruit");
    });

    test("searchIcon reaches the panel search field", async function (assert) {
      overrideConfig(() => ({ searchIcon: "magnifying-glass" }));

      await render(
        <template><DSelect @options={{ITEMS}} @variant="button" /></template>
      );
      await click(".d-select__trigger");

      assert.dom(".d-select__panel .d-icon-magnifying-glass").exists();
    });

    test("loadingStatus and loadingLabel reach the loading state", async function (assert) {
      overrideConfig(() => ({
        loadingStatus: true,
        texts: { loadingLabel: "From extension" },
      }));
      let resolveLoad;
      const load = () => new Promise((resolve) => (resolveLoad = resolve));

      await render(<template><DSelect @load={{load}} /></template>);
      const typing = fillIn("[role='combobox']", "x");
      try {
        await waitFor(".d-select__skeleton");
        assert.dom(".d-select__loading-status").hasText("From extension");
      } finally {
        resolveLoad([]);
        await typing;
      }
    });

    test("ariaLabel names the combobox and the listbox", async function (assert) {
      overrideConfig(() => ({ texts: { ariaLabel: "Fruit picker" } }));

      await render(
        <template>
          <DSelect @options={{ITEMS}} @texts={{hash ariaLabel="Call site"}} />
        </template>
      );
      await click("[role='combobox']");

      assert
        .dom("[role='combobox']")
        .hasAttribute("aria-label", "Fruit picker", "the combobox is named");
      assert
        .dom("[role='listbox']")
        .hasAttribute("aria-label", "Fruit picker", "the listbox is named");
    });

    test("an extension's noneLabel names the call site's none row, or the none row its noneOption adds", async function (assert) {
      let override;
      overrideConfig(() => override);

      for (const { name, config, noneOption, texts } of [
        {
          name: "noneLabel renames the call site's none row",
          config: { texts: { noneLabel: "Nothing" } },
          noneOption: true,
          texts: { noneLabel: "None" },
        },
        {
          name: "noneOption adds a none row where the call site has none",
          config: { noneOption: true, texts: { noneLabel: "Nothing" } },
        },
      ]) {
        override = config;

        await render(
          <template>
            <DSelect
              @noneOption={{noneOption}}
              @options={{ITEMS}}
              @texts={{texts}}
            />
          </template>
        );
        await click("[role='combobox']");

        assert.dom("[role='option'].--none").hasText("Nothing", name);
      }
    });

    test("disabled locks the control", async function (assert) {
      overrideConfig(() => ({ disabled: true }));

      await render(
        <template>
          <div class="static-host">
            <DSelect
              @clearMode="button"
              @options={{ITEMS}}
              @value={{1}}
              @variant="static"
            />
          </div>
          <div class="typeahead-host">
            <DSelect @options={{ITEMS}} @value={{1}} />
          </div>
        </template>
      );

      assert
        .dom(".static-host [role='combobox']")
        .hasAria("disabled", "true", "the static control is aria-disabled");
      assert
        .dom(".static-host .d-select__clear")
        .doesNotExist("a disabled control offers no clear");
      assert
        .dom(".typeahead-host [role='combobox']")
        .isDisabled("the typeahead input is natively disabled");

      await click(".static-host [role='combobox']");
      assert.dom("[role='listbox']").doesNotExist("it does not open");

      await render(
        <template>
          <DSelectList @multiple={{false}} @options={{ITEMS}} @value={{1}} />
        </template>
      );
      assert
        .dom(".d-select__filter")
        .isDisabled("a single list's search is natively disabled");
    });

    test("disabled can only add a lock, never lift the call site's", async function (assert) {
      overrideConfig(() => ({ disabled: false }));

      await render(
        <template>
          <DSelect
            @disabled={{true}}
            @options={{ITEMS}}
            @value={{1}}
            @variant="static"
          />
        </template>
      );

      assert.dom("[role='combobox']").hasAria("disabled", "true");
    });

    test("a disabled override that reads the value and control renders without a cycle", async function (assert) {
      overrideConfig((current, context) => ({
        disabled: context.value === 1 && !context.control.pending,
      }));

      await renderStatic();

      assert.dom("[role='combobox']").hasAria("disabled", "true");
    });

    test("iconOnly suppresses the label when a label resolves", async function (assert) {
      overrideConfig(() => ({ iconOnly: true, icon: "gear" }));

      await render(
        <template>
          <DSelect
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Settings"}}
            @value={{2}}
            @variant="static"
          />
        </template>
      );

      assert.dom(".d-select__trigger.--icon-only").exists();
      assert.dom(".d-select__value").doesNotExist("the value text is hidden");
    });

    test("iconOnly is ignored with a warning when no label resolves", async function (assert) {
      const warn = sinon.stub(console, "warn");
      overrideConfig(() => ({ iconOnly: true, icon: "gear" }));

      try {
        await render(
          <template>
            <DSelect @options={{ITEMS}} @value={{2}} @variant="static" />
          </template>
        );

        assert
          .dom(".d-select__trigger.--icon-only")
          .doesNotExist("the trigger keeps its text layout");
        assert.dom(".d-select__value").hasText("Banana", "the value shows");
        assert.true(
          warn.calledWithMatch("iconOnly"),
          "a warning names the ignored option"
        );
      } finally {
        warn.restore();
      }
    });

    test("tiers resolve last-wins from the call site's values", async function (assert) {
      const seen = [];
      extendSelects((selects) => {
        selects.forIdentifier("fruit", (spec) =>
          spec.config((current) => {
            seen.push(["identifier", current.texts.ariaLabel]);
            return { texts: { ariaLabel: "From identifier" } };
          })
        );
        selects.forKind("picker", (spec) =>
          spec.config((current) => {
            seen.push(["kind", current.texts.ariaLabel]);
            return { texts: { ariaLabel: "From kind" } };
          })
        );
        selects.forAll((spec) =>
          spec.config((current) => {
            seen.push(["all", current.texts.ariaLabel]);
            return { texts: { ariaLabel: "From all", placeholder: "Kept" } };
          })
        );
      });

      await render(
        <template>
          <DSelect
            @identifier="fruit"
            @kind="picker"
            @options={{ITEMS}}
            @texts={{hash ariaLabel="Call site"}}
          />
        </template>
      );

      assert.deepEqual(
        seen.slice(0, 3),
        [
          ["all", "Call site"],
          ["kind", "From all"],
          ["identifier", "From kind"],
        ],
        "each tier sees the value so far"
      );
      assert
        .dom("[role='combobox']")
        .hasAttribute("aria-label", "From identifier", "the most specific wins")
        .hasAttribute("placeholder", "Kept", "keys a later tier omits stay");
    });

    test("options follow tracked setup state", async function (assert) {
      extendSelects((selects) =>
        selects.forAll((spec) => {
          const state = trackedObject({ suggesting: false });
          spec.config(() => (state.suggesting ? { caretIcon: "spinner" } : {}));
          spec.content((options) => [
            selectOption(
              { id: "toggle", name: "Toggle" },
              {
                onSelect() {
                  state.suggesting = !state.suggesting;
                },
              }
            ),
            ...options,
          ]);
        })
      );

      await render(
        <template>
          <DSelect
            @caretIcon="caret-down"
            @options={{ITEMS}}
            @value={{1}}
            @variant="static"
          />
        </template>
      );
      await click("[role='combobox']");
      assert.dom(".d-select__caret").hasClass("d-icon-caret-down");

      await click(optionWithText("Toggle"));
      assert
        .dom(".d-select__caret")
        .hasClass("d-icon-spinner", "the caret follows the state");
    });

    test("config callbacks run per change, not per row", async function (assert) {
      const label = tracked("First");
      let calls = 0;
      overrideConfig(() => {
        calls++;
        return { texts: { ariaLabel: label.value } };
      });

      await render(<template><DSelect @options={{MANY}} /></template>);
      await click("[role='combobox']");
      assert.true(calls >= 1, "the options were resolved");
      assert.true(
        calls <= 2,
        `rendering thirty rows resolved the config ${calls} times`
      );

      const before = calls;
      label.value = "Second";
      await settled();
      assert
        .dom("[role='combobox']")
        .hasAttribute("aria-label", "Second", "the change applied");
      assert.true(calls > before, "the change re-resolved the config");
      assert.true(
        calls - before <= 2,
        `one change resolved the config ${calls - before} times`
      );
    });

    test("config callbacks receive the names, data, value and control, but no config", async function (assert) {
      let seen;
      const kindContext = { scope: "recipe" };
      const instanceContext = { topicId: 7 };
      extendSelects((selects) =>
        selects.forKind("picker", (spec) =>
          spec.config((current, context) => {
            seen = context;
            return {};
          })
        )
      );

      await render(
        <template>
          <DSelect
            @identifier="fruit"
            @instanceContext={{instanceContext}}
            @kind="picker"
            @kindContext={{kindContext}}
            @options={{ITEMS}}
            @value={{2}}
          />
        </template>
      );

      assert.strictEqual(seen.kind, "picker");
      assert.strictEqual(seen.identifier, "fruit");
      assert.strictEqual(seen.kindContext, kindContext);
      assert.strictEqual(seen.instanceContext, instanceContext);
      assert.strictEqual(seen.value, 2, "the normalized value");
      assert.strictEqual(seen.control.value, 2, "a control to read from");
      assert.false("config" in seen, "no resolved config, which would cycle");
    });

    test("a config step that reads the value runs again when the value changes", async function (assert) {
      const value = tracked(1);
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.config((current, context) => ({
            icon: context.value === 2 ? "star" : undefined,
          }))
        )
      );

      await render(
        <template>
          <DSelect
            @options={{ITEMS}}
            @value={{value.value}}
            @variant="static"
          />
        </template>
      );
      assert.dom(".d-select__leading-icon").doesNotExist();

      value.value = 2;
      await settled();

      assert.dom(".d-select__leading-icon").hasClass("d-icon-star");
    });

    test("a non-object result is skipped and an unknown key warns", async function (assert) {
      const warn = sinon.stub(console, "warn");
      extendSelects((selects) => {
        selects.forAll((spec) => spec.config(() => undefined));
        selects.forAll((spec) => spec.config(() => "label"));
        selects.forAll((spec) =>
          spec.config(() => ({ texts: { ariaLabel: "Kept" }, lable: "Typo" }))
        );
      });

      try {
        await render(<template><DSelect @options={{ITEMS}} /></template>);

        assert
          .dom("[role='combobox']")
          .hasAttribute("aria-label", "Kept", "valid results still apply");
        assert.true(
          warn.calledWithMatch("lable"),
          "the unknown key is named in a warning"
        );
      } finally {
        warn.restore();
      }
    });

    test("a row title renders only when an extension sets one", async function (assert) {
      const items = [
        { id: 1, name: "Apple", title: "A raw title field" },
        { id: 2, name: "Banana" },
      ];
      extendSelects((selects) =>
        selects.forKind("titled", (spec) =>
          spec.optionAttributes((attributes, context) => {
            if (context.record.id === 2) {
              attributes.title = "Ripe";
            }
          })
        )
      );

      await render(
        <template>
          <div class="plain"><DSelect @options={{items}} /></div>
          <div class="titled"><DSelect
              @kind="titled"
              @options={{items}}
            /></div>
        </template>
      );
      const [plain, titled] = document.querySelectorAll("[role='combobox']");

      await click(plain);
      assert
        .dom(optionWithText("Apple"))
        .doesNotHaveAttribute("title", "an item's own title is not a tooltip");

      await click(titled);
      const options = [...document.querySelectorAll("[role='option']")];
      const banana = options.filter(
        (option) => option.textContent.trim() === "Banana"
      );
      assert.true(
        banana.some((option) => option.getAttribute("title") === "Ripe"),
        "the customized row carries the title"
      );
      assert.true(
        options
          .filter((option) => option.textContent.trim() === "Apple")
          .every((option) => !option.hasAttribute("title")),
        "rows it left alone carry none"
      );
    });

    test("a row extension runs once per rendered row", async function (assert) {
      const runs = new Map();
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.optionAttributes((attributes, context) => {
            runs.set(context.record.id, (runs.get(context.record.id) ?? 0) + 1);
            attributes.title = `Row ${context.record.id}`;
            attributes.classes.push("x-row");
          })
        )
      );

      await render(<template><DSelect @options={{ITEMS}} /></template>);
      await click("[role='combobox']");

      assert.dom("[role='option'][title].x-row").exists({ count: 3 });
      assert.deepEqual(
        [...runs.values()],
        [1, 1, 1],
        "classes and title come from one run per row"
      );
    });
  }
);

/**
 * Appends "+kind" to the recipe's prefix, so a delivered "base+kind" proves the config was
 * resolved.
 */
function customizeRecipe() {
  extendSelects((selects) =>
    selects.forKind("recipe", (spec) =>
      spec.config((current) => ({ prefix: `${current.prefix}+kind` }))
    )
  );
}

module(
  "Integration | ui-kit | select | DSelect | extensions | recipe config",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a recipe key resolves from the call site through every tier", async function (assert) {
      const seen = [];
      extendSelects((selects) => {
        selects.forIdentifier("crumb", (spec) =>
          spec.config((current) => {
            seen.push(current.prefix);
            return { prefix: `${current.prefix}+identifier` };
          })
        );
        selects.forKind("recipe", (spec) =>
          spec.config((current) => {
            seen.push(current.prefix);
            return { prefix: `${current.prefix}+kind` };
          })
        );
        selects.forAll((spec) =>
          spec.config((current) => {
            seen.push(current.prefix);
            return { prefix: `${current.prefix}+all` };
          })
        );
      });

      await render(
        <template><PrefixSelect @identifier="crumb" @prefix="base" /></template>
      );
      await click("[role='combobox']");

      assert.deepEqual(
        seen.slice(0, 3),
        ["base", "base+all", "base+all+kind"],
        "each tier sees the call site's value, then the tiers before it"
      );
      assert
        .dom(optionWithText("base+all+kind+identifier Apple"))
        .exists("the recipe renders the most specific value");
    });

    test("the resolved config reaches the items function", async function (assert) {
      customizeRecipe();
      const itemsFor = (options) => [{ id: 1, name: `${options?.prefix} one` }];

      await render(
        <template>
          <DSelect
            @kind="recipe"
            @kindConfig={{hash prefix="base"}}
            @options={{itemsFor}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert.dom("[role='option']").hasText("base+kind one");
    });

    test("a zero-argument items function still works", async function (assert) {
      const itemsFor = () => ITEMS;

      await render(<template><DSelect @options={{itemsFor}} /></template>);
      await click("[role='combobox']");

      assert.dom("[role='option']").exists({ count: 3 });
    });

    test("the resolved config reaches @load, @resolveValue and @resolveValues", async function (assert) {
      customizeRecipe();
      const seen = {};
      const load = (filter, opts) => {
        seen.load = opts.config?.prefix;
        return [{ id: 1, name: "One" }];
      };
      const resolveValue = (value, opts) => {
        seen.resolveValue = opts.config?.prefix;
        return { id: value, name: `Item ${value}` };
      };
      const resolveValues = (values, opts) => {
        seen.resolveValues = opts.config?.prefix;
        return values.map((id) => ({ id, name: `Item ${id}` }));
      };
      const held = [8];

      await render(
        <template>
          <div class="single">
            <DSelect
              @debounce={{false}}
              @kind="recipe"
              @kindConfig={{hash prefix="base"}}
              @load={{load}}
              @resolveValue={{resolveValue}}
              @value={{7}}
              @variant="static"
            />
          </div>
          <div class="multi">
            <DSelect
              @kind="recipe"
              @kindConfig={{hash prefix="base"}}
              @load={{load}}
              @multiple={{true}}
              @resolveValues={{resolveValues}}
              @value={{held}}
            />
          </div>
        </template>
      );

      await click(".single [role='combobox']");

      assert.deepEqual(seen, {
        load: "base+kind",
        resolveValue: "base+kind",
        resolveValues: "base+kind",
      });
    });

    test("the resolved config reaches onChange as part of its third argument", async function (assert) {
      customizeRecipe();
      const onChange = sinon.spy();

      await render(
        <template>
          <DSelect
            @kind="recipe"
            @kindConfig={{hash prefix="base"}}
            @onChange={{onChange}}
            @options={{ITEMS}}
          />
        </template>
      );
      await click("[role='combobox']");
      await click(optionWithText("Banana"));

      assert.true(onChange.calledOnce);
      const [value, item, change] = onChange.firstCall.args;
      assert.strictEqual(value, 2, "the value keeps its position");
      assert.strictEqual(item.name, "Banana", "so does the item");
      assert.strictEqual(change.config?.prefix, "base+kind");
    });

    test("the resolved config reaches every recipe callback as the last argument", async function (assert) {
      customizeRecipe();
      const seen = {};
      const record = (name, options) => (seen[name] = options?.prefix);
      const items = [
        { id: 1, name: "Apple", section: "fruit" },
        { id: 2, name: "Beet", section: "root" },
      ];
      let snapshot;
      const allowCreate = (filter, list, options) => {
        record("allowCreate", options);
        return true;
      };
      const createOption = (filter, options) => {
        record("createOption", options);
        return { id: filter, name: filter };
      };
      const createUnresolvedRecord = (value, options) => {
        record("createUnresolvedRecord", options);
        return { id: value, name: `Missing ${value}` };
      };
      const extraOptions = (state, options) => {
        snapshot = state;
        record("extraOptions", options);
        return [];
      };
      const filterBy = (item, term, options) => {
        record("filterBy", options);
        return item.name.toLowerCase().includes(term.toLowerCase());
      };
      const groupBy = (item, options) => {
        record("groupBy", options);
        return item.section;
      };
      const groupHeader = (key, rows, options) => {
        record("groupHeader", options);
        return key;
      };
      const groupFooter = (key, rows, options) => {
        record("groupFooter", options);
        return key;
      };

      await render(
        <template>
          <DSelect
            @allowCreate={{allowCreate}}
            @createOption={{createOption}}
            @createUnresolvedRecord={{createUnresolvedRecord}}
            @extraOptions={{extraOptions}}
            @filterBy={{filterBy}}
            @groupBy={{groupBy}}
            @groupFooter={{groupFooter}}
            @groupHeader={{groupHeader}}
            @kind="recipe"
            @kindConfig={{hash prefix="base"}}
            @options={{items}}
            @value={{99}}
          />
        </template>
      );
      await click("[role='combobox']");
      await fillIn("[role='combobox']", "a");

      assert.deepEqual(seen, {
        allowCreate: "base+kind",
        createOption: "base+kind",
        createUnresolvedRecord: "base+kind",
        filterBy: "base+kind",
        groupBy: "base+kind",
        groupFooter: "base+kind",
        groupHeader: "base+kind",
        extraOptions: "base+kind",
      });
      assert.deepEqual(
        Object.keys(snapshot).sort(),
        ["appliedFilter", "filter", "hasValue", "value"],
        "the snapshot argument is unchanged"
      );
    });

    test("the resolved config reaches the blocks as the last parameter", async function (assert) {
      customizeRecipe();
      const items = [{ id: 1, name: "Apple", section: "fruit" }];
      const groupHeader = (key) => key;
      const groupFooter = (key) => `${key} end`;

      await render(
        <template>
          <div class="held">
            <DSelect
              @groupBy="section"
              @groupFooter={{groupFooter}}
              @groupHeader={{groupHeader}}
              @kind="recipe"
              @kindConfig={{hash prefix="base"}}
              @options={{items}}
              @value={{1}}
              @variant="static"
            >
              <:option as |option config|>
                <span class="x-item">{{config.prefix}}</span>
              </:option>
              <:selection as |option config|>
                <span class="x-selection">{{config.prefix}}</span>
              </:selection>
              <:groupHeader as |option config|>
                <span class="x-header">{{config.prefix}}</span>
              </:groupHeader>
              <:groupFooter as |option config|>
                <span class="x-group-footer">{{config.prefix}}</span>
              </:groupFooter>
              <:footer as |state config|>
                <span class="x-footer">{{config.prefix}}</span>
              </:footer>
            </DSelect>
          </div>
          <div class="missing">
            <DSelect
              @kind="recipe"
              @kindConfig={{hash prefix="base"}}
              @options={{items}}
              @value={{99}}
              @variant="static"
            >
              <:unresolved as |option config|>
                <span class="x-unresolved">{{config.prefix}}</span>
              </:unresolved>
            </DSelect>
          </div>
        </template>
      );

      assert.dom(".x-selection").hasText("base+kind");
      assert.dom(".x-unresolved").hasText("base+kind");

      await click(".held [role='combobox']");
      assert.dom(".x-item").hasText("base+kind");
      assert.dom(".x-header").hasText("base+kind");
      assert.dom(".x-group-footer").hasText("base+kind");
      assert.dom(".x-footer").hasText("base+kind");
    });

    test("delivered options carry the resolved core keys too", async function (assert) {
      const itemsFor = (options) => [
        { id: 1, name: options?.texts?.ariaLabel },
      ];
      extendSelects((selects) =>
        selects.forKind("recipe", (spec) =>
          spec.config(() => ({ texts: { ariaLabel: "From extension" } }))
        )
      );

      await render(
        <template>
          <DSelect
            @kind="recipe"
            @kindConfig={{hash prefix="base"}}
            @options={{itemsFor}}
            @texts={{hash ariaLabel="Call site"}}
          />
        </template>
      );
      await click("[role='combobox']");

      assert.dom("[role='option']").hasText("From extension");
    });

    test("recipe values stay live", async function (assert) {
      customizeRecipe();
      const prefix = tracked("first");

      await render(
        <template><PrefixSelect @prefix={{prefix.value}} /></template>
      );
      await click("[role='combobox']");
      assert.dom(optionWithText("first+kind Apple")).exists();

      prefix.value = "second";
      await settled();
      assert.dom(optionWithText("second+kind Apple")).exists();
    });

    test("null in the hash counts as absent, but the key stays declared", async function (assert) {
      const warn = sinon.stub(console, "warn");
      let seen;
      extendSelects((selects) =>
        selects.forKind("recipe", (spec) =>
          spec.config((current) => {
            seen = current;
            return { prefix: "set" };
          })
        )
      );

      try {
        await render(<template><PrefixSelect @prefix={{null}} /></template>);
        await click("[role='combobox']");

        assert.true("prefix" in seen, "the key is declared");
        assert.strictEqual(seen.prefix, undefined, "with no base value");
        assert.dom(optionWithText("set Apple")).exists("the override applies");
        assert.false(warn.calledWithMatch("prefix"), "and it does not warn");
      } finally {
        warn.restore();
      }
    });

    test("only keys that are neither core nor declared warn", async function (assert) {
      const warn = sinon.stub(console, "warn");
      extendSelects((selects) =>
        selects.forKind("recipe", (spec) =>
          spec.config(() => ({
            prefix: "ok",
            texts: { ariaLabel: "ok" },
            sufix: "typo",
          }))
        )
      );

      try {
        await render(
          <template>
            <DSelect
              @kind="recipe"
              @kindConfig={{hash prefix="base"}}
              @options={{ITEMS}}
            />
          </template>
        );

        assert.true(warn.calledWithMatch("sufix"), "the typo warns");
        assert.false(warn.calledWithMatch('"prefix"'), "a recipe key does not");
        assert.false(warn.calledWithMatch('"texts"'), "a core key does not");
        assert.false(warn.calledWithMatch("ariaLabel"), "nor a core text");
      } finally {
        warn.restore();
      }
    });

    test("@kindConfig without @kind asserts", async function (assert) {
      let message;
      setupOnerror((error) => (message ??= error.message));

      await render(
        <template>
          <DSelect @kindConfig={{hash prefix="base"}} @options={{ITEMS}} />
        </template>
      );

      assert.true(
        !!message?.includes("@kindConfig"),
        `the assertion names @kindConfig: ${message}`
      );
      assert.true(
        /requires @kind$/.test(message ?? ""),
        `and the missing @kind: ${message}`
      );
    });

    test("a recipe key named like a core key asserts", async function (assert) {
      let message;
      setupOnerror((error) => (message ??= error.message));

      await render(
        <template>
          <DSelect
            @kind="recipe"
            @kindConfig={{hash iconOnly="Mine"}}
            @options={{ITEMS}}
          />
        </template>
      );

      assert.true(
        message?.includes("iconOnly"),
        `the assertion names the colliding key: ${message}`
      );
    });

    test("every point's context carries the resolved config", async function (assert) {
      customizeRecipe();
      const seen = {};
      extendSelects((selects) =>
        selects.forKind("recipe", (spec) => {
          spec.content((items, context) => {
            seen.content = context.config;
            return items;
          });
          spec.optionAttributes((attributes, context) => {
            seen.row = context.config;
          });
          spec.load((load, context) => {
            seen.load = context.config;
            return load;
          });
          spec.change((next, context) => {
            seen.change = context.config;
            next();
          });
        })
      );
      const load = () => ITEMS;

      await render(
        <template>
          <DSelect
            @debounce={{false}}
            @kind="recipe"
            @kindConfig={{hash prefix="base"}}
            @load={{load}}
          />
        </template>
      );
      await click("[role='combobox']");
      await click(optionWithText("Banana"));

      for (const point of ["content", "row", "load", "change"]) {
        assert.strictEqual(
          seen[point]?.prefix,
          "base+kind",
          `${point} sees the resolved value`
        );
        assert.true(Object.isFrozen(seen[point]), `${point} gets a snapshot`);
      }
    });

    test("every point's context says whether the select holds several values", async function (assert) {
      let seen;
      extendSelects((selects) =>
        selects.forAll((spec) => {
          spec.config((current, context) => {
            seen.config = context.multiple;
          });
          spec.content((items, context) => {
            seen.content = context.multiple;
            return items;
          });
          spec.optionAttributes((attributes, context) => {
            seen.row = context.multiple;
          });
          spec.load((load, context) => {
            seen.load = context.multiple;
            return load;
          });
          spec.change((next, context) => {
            seen.change = context.multiple;
            next();
          });
        })
      );
      const load = () => ITEMS;

      for (const multiple of [false, true]) {
        seen = {};
        await render(
          <template>
            <DSelect
              @debounce={{false}}
              @load={{load}}
              @multiple={{multiple}}
            />
          </template>
        );
        await click("[role='combobox']");
        await click(optionWithText("Banana"));

        assert.deepEqual(
          seen,
          {
            config: multiple,
            content: multiple,
            row: multiple,
            load: multiple,
            change: multiple,
          },
          `every point sees multiple: ${multiple}`
        );
      }
    });

    test("a change middleware and the emit it lets through share one snapshot", async function (assert) {
      customizeRecipe();
      let middlewareConfig;
      extendSelects((selects) =>
        selects.forKind("recipe", (spec) =>
          spec.change((next, context) => {
            middlewareConfig = context.config;
            next();
          })
        )
      );
      const onChange = sinon.spy();

      await render(
        <template>
          <DSelect
            @kind="recipe"
            @kindConfig={{hash prefix="base"}}
            @onChange={{onChange}}
            @options={{ITEMS}}
          />
        </template>
      );
      await click("[role='combobox']");
      await click(optionWithText("Banana"));

      assert.strictEqual(onChange.firstCall.args[2].config, middlewareConfig);
    });

    test("the change context carries the control", async function (assert) {
      let contentControl;
      let changeControl;
      let reloadedAfterEmit = false;
      extendSelects((selects) =>
        selects.forAll((spec) => {
          spec.content((items, context) => {
            contentControl = context.control;
            return items;
          });
          spec.change(async (next, context) => {
            changeControl = context.control;
            await next();
            // Guarded so a missing control fails the assertions below, not the whole run.
            if (context.control) {
              context.control.reload();
              reloadedAfterEmit = true;
            }
          });
        })
      );

      await render(<template><DSelect @options={{ITEMS}} /></template>);
      await click("[role='combobox']");
      await click(optionWithText("Banana"));

      assert.strictEqual(changeControl, contentControl, "the same control");
      assert.true(reloadedAfterEmit, "it can reload after the emit");
    });

    test("one options callback drives a core and a recipe key from tracked setup state", async function (assert) {
      extendSelects((selects) =>
        selects.forKind("recipe", (spec) => {
          const state = trackedObject({ suggesting: false });
          spec.config(() =>
            state.suggesting
              ? { texts: { placeholder: "Suggesting" }, prefix: "suggest" }
              : { texts: { placeholder: "Browsing" }, prefix: "browse" }
          );
          spec.content((options) => [
            selectOption(
              { id: "toggle", name: "Toggle" },
              {
                onSelect() {
                  state.suggesting = !state.suggesting;
                },
              }
            ),
            ...options,
          ]);
        })
      );

      await render(<template><PrefixSelect @prefix="base" /></template>);
      await click("[role='combobox']");
      assert.dom("[role='combobox']").hasAttribute("placeholder", "Browsing");
      assert.dom(optionWithText("browse Apple")).exists();

      await click(optionWithText("browse Toggle"));
      assert.dom("[role='combobox']").hasAttribute("placeholder", "Suggesting");
      assert.dom(optionWithText("suggest Apple")).exists();
    });

    test("an async select's items function sees the resolved config during construction", async function (assert) {
      customizeRecipe();
      const calls = [];
      const itemsFor = (options) => {
        calls.push(options?.prefix);
        return [];
      };
      const load = () => ITEMS;

      await render(
        <template>
          <DSelect
            @kind="recipe"
            @kindConfig={{hash prefix="base"}}
            @load={{load}}
            @options={{itemsFor}}
          />
        </template>
      );

      assert.true(calls.length > 0, "construction read the items function");
      assert.strictEqual(calls[0], "base+kind", "with the resolved config");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | extensions | load context",
  function (hooks) {
    setupRenderingTest(hooks);

    test("spec.load sees the load context", async function (assert) {
      const seen = [];
      extendSelects((selects) =>
        selects.forKind("recipe", (spec) =>
          spec.load((load, context) => {
            seen.push(context.loadContext);
            return load;
          })
        )
      );
      const load = () => ITEMS;

      await render(
        <template>
          <DSelect
            @kind="recipe"
            @load={{load}}
            @loadContext={{hash categoryId=7}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");

      assert.strictEqual(
        seen.at(-1)?.categoryId,
        7,
        "the load extension context carries loadContext"
      );
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | extensions | options and records",
  function (hooks) {
    setupRenderingTest(hooks);

    test("option attributes get the option and its record", async function (assert) {
      const selected = { id: 1, name: "Selected" };
      const disabled = { id: 2, name: "Disabled" };
      const options = [
        selectOption(selected, { description: "Chosen" }),
        selectOption(disabled, { disabled: true }),
      ];
      const contexts = [];
      extendSelects((selects) => {
        selects.forAll((spec) => {
          spec.optionAttributes((attributes, context) => {
            contexts.push(context);
            attributes.classes.push("opt-all");
            attributes.title =
              context.option?.description ?? context.record?.name;
          });
        });
        selects.forKind("opt-attributes", (spec) =>
          spec.optionAttributes((attributes) =>
            attributes.classes.push("opt-kind")
          )
        );
        selects.forIdentifier("opt-instance", (spec) =>
          spec.optionAttributes((attributes) =>
            attributes.classes.push("opt-instance")
          )
        );
      });

      await render(
        <template>
          <DSelect
            @identifier="opt-instance"
            @kind="opt-attributes"
            @options={{options}}
            @value={{1}}
          />
        </template>
      );
      await click("[role='combobox']");

      const selectedContext = contexts.find(
        (context) => context.record === selected
      );
      const disabledContext = contexts.find(
        (context) => context.record === disabled
      );
      assert.strictEqual(
        selectedContext?.option?.record,
        selected,
        "context option holds the exact caller record"
      );
      assert.strictEqual(
        selectedContext?.option?.description,
        "Chosen",
        "context option carries settings"
      );
      assert.true(selectedContext?.selected, "the context reports selection");
      assert.false(
        selectedContext?.disabled,
        "the selected option remains enabled"
      );
      assert.true(disabledContext?.disabled, "the context reports disabled");
      assert.false(
        disabledContext?.selected,
        "the other option is not selected"
      );
      assert.true(
        contexts.length >= 2,
        "the attributes step ran for both records"
      );
      assert
        .dom("[role='option'][data-value='1']")
        .hasAttribute("title", "Chosen", "the attributes step sets the title");
      assert
        .dom("[role='option'][data-value='2']")
        .hasAttribute(
          "aria-disabled",
          "true",
          "the disabled setting reaches the DOM"
        );
    });

    test("the attributes cache reuses equal settings across new options", async function (assert) {
      const record = { id: 1, name: "Stable" };
      const settings = {
        description: "Same",
        position: "sticky",
        divider: "after",
        onSelect() {},
      };
      const original = selectOption(record, settings);
      const options = tracked([original]);
      let calls = 0;
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.optionAttributes((attributes) => {
            calls++;
            attributes.title = `Evaluation ${calls}`;
          })
        )
      );

      await render(<template><DSelect @options={{options.value}} /></template>);
      await click("[role='combobox']");
      const initialCalls = calls;
      assert.true(initialCalls > 0, "the first option was presented");
      const initialTitle = findAll("[role='option']")[0]?.getAttribute("title");
      const rebuilt = original.with({ description: "Same" });
      assert.notStrictEqual(
        rebuilt.settings,
        original.settings,
        "the fixture rebuilds the settings object"
      );
      options.value = [rebuilt];
      await settled();

      assert.strictEqual(
        calls,
        initialCalls,
        "equal settings by value do not run the attributes step again"
      );
      assert
        .dom("[role='option']")
        .hasAttribute(
          "title",
          initialTitle,
          "the cached attributes remain visible"
        );
    });

    test("the attributes cache invalidates a changed description or position with the same record", async function (assert) {
      let calls = 0;
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.optionAttributes((attributes, context) => {
            calls++;
            attributes.title = `${context.option?.description}/${context.option?.position ?? "normal"}`;
          })
        )
      );

      for (const setting of ["description", "position"]) {
        const record = { id: 1, name: "Changing" };
        const original = selectOption(record, { description: "Before" });
        const options = tracked([original]);

        await render(
          <template><DSelect @options={{options.value}} /></template>
        );
        await click("[role='combobox']");
        assert
          .dom("[role='option']")
          .hasAttribute(
            "title",
            "Before/normal",
            `${setting}: the attributes step reads the initial settings`
          );
        const initialCalls = calls;
        const replacement = original.with(
          setting === "description"
            ? { description: "After" }
            : { position: "end" }
        );
        assert.strictEqual(
          replacement.record,
          record,
          `${setting}: the invalidation does not depend on changing records`
        );
        options.value = [replacement];
        await settled();

        assert.true(
          calls > initialCalls,
          `${setting}: the changed setting runs the attributes step again`
        );
        assert
          .dom("[role='option']")
          .hasAttribute(
            "title",
            setting === "description" ? "After/normal" : "Before/end",
            `${setting}: the new attributes reach the open list`
          );
        assert
          .dom(".d-select__option-description")
          .hasText(
            setting === "description" ? "After" : "Before",
            `${setting}: the description follows the same option`
          );
      }
    });

    test("tracked content changes while open without a render error", async function (assert) {
      const first = Object.freeze({ id: 1, name: "First" });
      const second = Object.freeze({ id: 2, name: "Second" });
      const source = [first, second];
      const phase = tracked(1);
      const errors = [];
      const seen = [];
      setupOnerror((error) => errors.push(error.message));
      extendSelects((selects) =>
        selects.forAll((spec) =>
          spec.content((options) => {
            seen.push(options);
            return options
              .map((entry) => selectOption(entry))
              .filter((option) => option.record.id === phase.value)
              .map((option) =>
                option.with({ description: `Phase ${phase.value}` })
              );
          })
        )
      );
      const changes = [];
      const onChange = (value, record) => changes.push([value, record]);

      await render(
        <template>
          <DSelect @onChange={{onChange}} @options={{source}} />
        </template>
      );
      await click("[role='combobox']");
      assert
        .dom("[data-value='1']")
        .includesText("Phase 1", "the first tracked state is shown");
      phase.value = 2;
      await settled();

      assert
        .dom("[role='listbox']")
        .exists("the list stays open during the change");
      assert
        .dom("[data-value='1']")
        .doesNotExist("the previous content is removed");
      assert
        .dom("[data-value='2']")
        .includesText("Phase 2", "the new tracked content is shown");
      assert.true(seen.length > 1, "tracked state rebuilds content");
      assert.true(
        seen.every((options) => options.every(isSelectOption)),
        "every host content evaluation receives options"
      );
      assert.deepEqual(errors, [], "there is no backtracking or render error");
      await click("[data-value='2']");
      assert.deepEqual(
        changes,
        [[2, second]],
        "the rebuilt option emits the original record"
      );
    });

    test("native content keeps explicit actions and treats bare fields as data", async function (assert) {
      const calls = [];
      const bare = Object.freeze({
        id: 1,
        name: "Bare data",
        disabled: true,
        sticky: true,
        description: "Hidden data",
        onSelect() {
          calls.push("bare");
        },
      });
      const actionRecord = Object.freeze({ id: 2, name: "Deliberate action" });
      const actionOption = selectOption(actionRecord, {
        description: "Explicit description",
        onSelect: (record) => calls.push(record),
      });
      extendSelects((selects) =>
        selects.forAll((spec) => spec.content(() => [bare, actionOption]))
      );
      const onChange = (value, record) => calls.push([value, record]);

      await render(
        <template>
          <DSelect @onChange={{onChange}} @options={{null}} />
        </template>
      );
      await click("[role='combobox']");
      assert
        .dom("[data-value='1']")
        .doesNotHaveAttribute(
          "aria-disabled",
          "a bare disabled field is inert"
        );
      assert
        .dom("[data-value='1']")
        .doesNotHaveClass("--sticky", "a bare sticky field is inert");
      assert
        .dom("[data-value='1'] .d-select__option-description")
        .doesNotExist("a bare description is not displayed");
      assert
        .dom("[data-value='2'] .d-select__option-description")
        .hasText(
          "Explicit description",
          "an option keeps its explicit description"
        );
      await click("[data-value='2']");
      assert.deepEqual(
        calls,
        [actionRecord],
        "only the explicit action runs with its original record"
      );
      assert.dom("[role='listbox']").exists("the action leaves the list open");
      await click("[data-value='1']");
      assert.deepEqual(
        calls,
        [actionRecord, [1, bare]],
        "the bare result selects a value instead of running its method"
      );
    });
  }
);
