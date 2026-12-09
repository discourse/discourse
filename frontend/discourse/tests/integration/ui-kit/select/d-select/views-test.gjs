import { trackedObject } from "@ember/reactive/collections";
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
import SelectLiveRegions from "discourse/components/a11y/live-regions";
import { disableClearA11yAnnouncementsInTests as retainA11yAnnouncements } from "discourse/services/a11y";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  EngineProbe,
  probedEngine,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import { customizeSelects } from "discourse/tests/helpers/ui-kit/select/select-customization-helpers";
import DSelect from "discourse/ui-kit/select/d-select";
import { recordOf, selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/** Registers a `forAll` setup for every select rendered in the rest of the test. */
function customize(setup) {
  customizeSelects((selects) => selects.forAll(setup));
}
module("Integration | ui-kit | select | DSelect | list view", function (hooks) {
  setupRenderingTest(hooks);

  /** Action accessors need a standalone spy on their bound callback. */
  function spyOnHostCallback(host, name) {
    const spy = sinon.spy(host[name]);
    Object.defineProperty(host, name, { configurable: true, value: spy });
    return spy;
  }

  test("renders explicit, derived and empty resolved option presentation on value rows", async function (assert) {
    const records = [
      {
        id: "explicit",
        title: "Canonical explicit",
        detail: "Canonical detail",
      },
      { id: "derived", title: "Canonical derived", detail: "Derived detail" },
      { id: "empty", title: "Must not show", detail: "Must not describe" },
    ];
    const options = [
      selectOption(
        { ...records[0], title: "Local explicit" },
        { label: "Alias", description: "Explicit detail" }
      ),
      { ...records[1], title: "Local derived", detail: "Local detail" },
      selectOption(records[2], { label: "", description: "" }),
    ];
    await render(
      <template>
        <DSelect
          @descriptionField="detail"
          @labelField="title"
          @options={{options}}
          @valueRecords={{records}}
          @variant="static"
        />
      </template>
    );
    await dSelect().open();
    assert
      .dom('[role="option"][data-value="explicit"]')
      .hasAttribute("data-name", "Alias")
      .hasText("Alias Explicit detail", "explicit properties drive the row");
    assert
      .dom('[data-value="explicit"] .d-select__option-description')
      .hasText("Explicit detail", "the explicit description wins");
    assert
      .dom('[role="option"][data-value="derived"]')
      .hasAttribute("data-name", "Canonical derived")
      .hasText(
        "Canonical derived Derived detail",
        "fields come from the key's canonical record"
      );
    assert
      .dom('[data-value="derived"] .d-select__option-description')
      .hasText("Derived detail", "the configured description field is drawn");
    assert
      .dom('[role="option"][data-value="empty"]')
      .hasAttribute("data-name", "")
      .hasText("", "empty properties suppress both field fallbacks");
    assert
      .dom('[data-value="empty"] .d-select__option-description')
      .doesNotExist("an empty description adds no description element");
  });

  test("renders native copy presentation while clicking emits the canonical record", async function (assert) {
    const record = { id: "a", title: "Original", detail: "Original detail" };
    const options = [record];
    const onChange = sinon.spy();
    customize((spec) =>
      spec.content((inputs) =>
        inputs.map((input) => ({
          ...input.record,
          title: "Changed",
          detail: "Changed detail",
        }))
      )
    );
    await render(
      <template>
        <DSelect
          @descriptionField="detail"
          @labelField="title"
          @onChange={{onChange}}
          @options={{options}}
          @variant="static"
        />
      </template>
    );
    await dSelect().open();
    assert
      .dom('[role="option"][data-value="a"]')
      .hasAttribute("data-name", "Changed")
      .hasText(
        "Changed Changed detail",
        "copy presentation reaches the rendered resolved option"
      );
    await dSelect().select("a");
    assert.strictEqual(
      onChange.firstCall?.args[1],
      record,
      "the click emits the original record"
    );
  });

  test("local presentation changes update membership without rerunning list async data", async function (assert) {
    const state = trackedObject({ label: "Needle", detail: "Before" });
    const record = {
      id: "a",
      get name() {
        return state.label;
      },
      get detail() {
        return state.detail;
      },
    };
    const options = [record];
    let loadListContent;
    class Probe extends EngineProbe {
      constructor() {
        super(...arguments);
        loadListContent = spyOnHostCallback(this.host, "loadListContent");
      }
    }
    await render(
      <template>
        <Probe
          @debounce={{false}}
          @descriptionField="detail"
          @options={{options}}
        />
      </template>
    );
    await dSelect().search("needle");
    assert
      .dom('[role="option"][data-value="a"]')
      .exists("the initial label matches");
    const loads = loadListContent.callCount;
    assert.true(loads > 0, "the real list async-data boundary was exercised");
    state.label = "Haystack";
    await settled();
    assert
      .dom('[role="option"][data-value="a"]')
      .doesNotExist("the changed pre-content label removes the row");
    assert.strictEqual(
      loadListContent.callCount,
      loads,
      "the label is a display dependency, never an async-data dependency"
    );
    state.label = "Needle again";
    state.detail = "After";
    await settled();
    assert
      .dom('[role="option"][data-value="a"]')
      .hasAttribute("data-name", "Needle again");
    assert
      .dom('[data-value="a"] .d-select__option-description')
      .hasText("After", "the returning row uses current presentation");
    assert.strictEqual(
      loadListContent.callCount,
      loads,
      "neither presentation change reruns the list loader"
    );
  });

  test("held async data ignores presentation while the list and chips update", async function (assert) {
    const state = trackedObject({ label: "Before", detail: "Before detail" });
    const record = {
      id: "a",
      get name() {
        return state.label;
      },
      get detail() {
        return state.detail;
      },
    };
    const options = [record];
    const value = ["a"];
    let loadListContent;
    let resolveMulti;
    class Probe extends EngineProbe {
      constructor() {
        super(...arguments);
        resolveMulti = spyOnHostCallback(this.host, "resolveMulti");
        loadListContent = spyOnHostCallback(this.host, "loadListContent");
      }
    }
    await render(
      <template>
        <Probe
          @descriptionField="detail"
          @multiple={{true}}
          @options={{options}}
          @value={{value}}
        />
      </template>
    );
    await dSelect().open();
    const heldRuns = resolveMulti.callCount;
    const listRuns = loadListContent.callCount;
    assert.true(
      heldRuns > 0,
      "the real held async-data boundary was exercised"
    );
    assert.true(
      listRuns > 0,
      "the real list async-data boundary was exercised"
    );
    state.label = "After";
    state.detail = "After detail";
    await settled();
    assert
      .dom(".d-select__chip-label")
      .hasText("After", "held presentation updates outside async data");
    assert
      .dom('[role="option"][data-value="a"]')
      .hasAttribute("data-name", "After");
    assert
      .dom('[data-value="a"] .d-select__option-description')
      .hasText("After detail", "the list reads the same presentation");
    assert.strictEqual(
      resolveMulti.callCount,
      heldRuns,
      "held async data does not rerun"
    );
    assert.strictEqual(
      loadListContent.callCount,
      listRuns,
      "list async data does not rerun"
    );
  });

  test("presentation changes never restart or abort an in-flight loader", async function (assert) {
    const state = trackedObject({ label: "Before" });
    const record = {
      id: "a",
      get name() {
        return state.label;
      },
    };
    const records = [record];
    let release;
    const load = sinon.spy(
      (_filter, { signal }) =>
        new Promise((resolve) => {
          release = () => resolve(records);
          assert.false(signal.aborted, "the pending request starts live");
        })
    );
    await render(
      <template><DSelect @load={{load}} @valueRecords={{records}} /></template>
    );
    const opening = dSelect().open();
    try {
      await waitUntil(() => load.called);
      const signal = load.firstCall.args[1].signal;
      state.label = "After";
      await new Promise((resolve) =>
        requestAnimationFrame(() => requestAnimationFrame(resolve))
      );
      assert.strictEqual(
        load.callCount,
        1,
        "presentation never starts another load"
      );
      assert.false(
        signal.aborted,
        "presentation never aborts the existing load"
      );
    } finally {
      release?.();
      await opening;
    }
    assert
      .dom('[role="option"][data-value="a"]')
      .hasAttribute(
        "data-name",
        "After",
        "the accepted page draws current presentation"
      );
  });

  test("option attributes reuse equivalent resolved options and recompute for resolved option and placement changes", async function (assert) {
    const listed = { id: "a", name: "Local" };
    const record = { ...listed, name: "Canonical" };
    const other = { id: "b", name: "Other" };
    const state = trackedObject({
      options: [listed, other],
      records: [selectOption(record, { description: "Before" })],
    });
    const attributes = sinon.spy((attrs, context) => {
      attrs.title = context.record.name;
    });
    customize((spec) => spec.optionAttributes(attributes));
    await render(
      <template>
        <DSelect
          @options={{state.options}}
          @valueRecords={{state.records}}
          @variant="static"
        />
      </template>
    );
    await dSelect().open();
    const initial = attributes.callCount;
    assert.strictEqual(
      initial,
      2,
      "each rendered row invokes the customization once"
    );
    assert.strictEqual(
      attributes.firstCall.args[1].record,
      record,
      "the customization receives the canonical record"
    );
    assert
      .dom('[role="option"][data-value="a"]')
      .hasAttribute(
        "title",
        "Canonical",
        "the returned attributes use that canonical record"
      );
    state.options = [selectOption(listed), other];
    await settled();
    assert.strictEqual(
      attributes.callCount,
      initial,
      "equivalent rebuilt inputs reuse the resolved option's attributes"
    );
    await triggerKeyEvent('[role="combobox"]', "keydown", "Home");
    await triggerKeyEvent('[role="combobox"]', "keydown", "ArrowDown");
    assert
      .dom('[role="option"].--active')
      .hasAttribute(
        "data-value",
        "b",
        "navigation really moved to a different row"
      );
    assert.strictEqual(
      attributes.callCount,
      initial,
      "moving the active row does not change its resolved option or placement"
    );
    state.records = [selectOption(record, { description: "After" })];
    await settled();
    assert.strictEqual(
      attributes.callCount,
      initial + 1,
      "a merged resolved option property changes even though the input record and settings did not"
    );
    assert
      .dom('[data-value="a"] .d-select__option-description')
      .hasText("After", "the changed resolved option reaches the row");
    state.options = [selectOption(listed, { position: "sticky" }), other];
    await settled();
    assert.strictEqual(
      attributes.callCount,
      initial + 2,
      "placement invalidates attributes independently of resolved option properties"
    );
    assert
      .dom('[role="option"][data-value="a"]')
      .hasClass("--sticky", "the placement really changed");
    state.options = [selectOption(listed, { position: "sticky" }), other];
    await settled();
    assert.strictEqual(
      attributes.callCount,
      initial + 2,
      "equal placement and resolved option do not invalidate the cache"
    );
  });

  test("rows honor disabled behavior contributed by valueRecords", async function (assert) {
    const record = { id: "a", name: "Apple" };
    const options = [record];
    const records = [selectOption(record, { disabled: true })];
    const onChange = sinon.spy();
    await render(
      <template>
        <DSelect
          @onChange={{onChange}}
          @options={{options}}
          @valueRecords={{records}}
          @variant="static"
        />
      </template>
    );
    await dSelect().open();

    assert
      .dom('[role="option"][data-value="a"]')
      .hasAttribute(
        "aria-disabled",
        "true",
        "the row exposes the disabled behavior from valueRecords"
      );
    await dSelect().select("a");
    assert.true(onChange.notCalled, "clicking the disabled row emits no value");
    assert
      .dom('[role="listbox"]')
      .exists("the disabled click keeps the list open");
  });

  test("rows run actions contributed by valueRecords instead of selecting a value", async function (assert) {
    const record = { id: "a", name: "Apple" };
    const options = [record];
    const onSelect = sinon.spy();
    const records = [selectOption(record, { onSelect })];
    const onChange = sinon.spy();
    await render(
      <template>
        <DSelect
          @onChange={{onChange}}
          @options={{options}}
          @valueRecords={{records}}
          @variant="static"
        />
      </template>
    );
    await dSelect().select("a");

    assert.strictEqual(
      onSelect.callCount,
      1,
      "clicking the row runs the action from valueRecords"
    );
    assert.strictEqual(
      onSelect.firstCall?.args[1],
      record,
      "the action receives the canonical record"
    );
    assert.true(onChange.notCalled, "the action never emits a selected value");
    assert.dom('[role="listbox"]').exists("the action keeps the list open");
    assert
      .dom('[role="option"][data-value="a"]')
      .doesNotHaveAttribute(
        "aria-selected",
        "the action row is never announced as a value"
      );
  });

  for (const origin of ["extra", "content"]) {
    test(`${origin} copies retain presentation when their source row is filtered out`, async function (assert) {
      const record = { id: "a", name: "Apple" };
      const copy = { id: "a", name: "All fruit" };
      const options = [record];
      const extraOptions = () => (origin === "extra" ? [copy] : []);
      const onChange = sinon.spy();
      if (origin === "content") {
        customize((spec) => spec.content(() => [copy]));
      }
      await render(
        <template>
          <DSelect
            @debounce={{false}}
            @extraOptions={{extraOptions}}
            @onChange={{onChange}}
            @options={{options}}
          />
        </template>
      );
      await dSelect().open();
      assert
        .dom('[role="option"][data-value="a"]')
        .hasText("All fruit", "the copy has its own presentation at rest");

      await dSelect().search("no matching fruit");

      assert
        .dom('[role="option"][data-value="a"]')
        .hasText(
          "All fruit",
          `the ${origin} copy keeps its label after Apple is filtered out`
        );
      assert
        .dom('[role="option"]')
        .exists({ count: 1 }, "only the injected copy is shown");
      await dSelect().select("a");
      assert.strictEqual(
        onChange.firstCall?.args[0],
        "a",
        "clicking the copy emits its value"
      );
      assert.strictEqual(
        onChange.firstCall?.args[1],
        record,
        "the filtered-out source record remains canonical"
      );
    });
  }

  test("paste ignores a local option removed while the select is closed", async function (assert) {
    const record = { id: "a", name: "Apple" };
    const created = { id: "new:Kiwi", name: "Kiwi" };
    const state = trackedObject({ options: [record] });
    const onChange = sinon.spy();
    const allowCreate = sinon.spy((name) => name === "Kiwi");
    const createOption = sinon.spy(() => created);
    await render(
      <template>
        <DSelect
          @allowCreate={{allowCreate}}
          @createOption={{createOption}}
          @multiple={{true}}
          @onChange={{onChange}}
          @options={{state.options}}
          @value={{(array)}}
        />
      </template>
    );
    await dSelect().open();
    assert
      .dom('[role="option"][data-value="a"]')
      .hasText("Apple", "the list initially shows the option");
    await dSelect().close();
    state.options = [];
    await settled();
    assert
      .dom('[role="listbox"]')
      .doesNotExist("the source changes while closed");

    const data = new DataTransfer();
    data.setData("text/plain", "Apple | Kiwi");
    find('[role="combobox"]').dispatchEvent(
      new ClipboardEvent("paste", {
        clipboardData: data,
        bubbles: true,
        cancelable: true,
      })
    );
    await settled();

    assert.deepEqual(
      onChange.lastCall?.args[0],
      [created.id],
      "paste emits no removed source value"
    );
    assert.deepEqual(
      allowCreate.args.map(([name]) => name),
      ["Apple", "Kiwi"],
      "the removed label reaches creation instead of matching the old row"
    );
    assert.deepEqual(
      createOption.args.map(([name]) => name),
      ["Kiwi"],
      "only the allowed unknown name is created"
    );
    assert.strictEqual(
      onChange.lastCall?.args[1]?.[0],
      created,
      "paste emits the created record"
    );
  });

  test("option attributes follow own settings when merged resolved option presentation stays unchanged", async function (assert) {
    const record = { id: "a", name: "Apple" };
    const records = [selectOption(record, { description: "Detail" })];
    const state = trackedObject({ options: [record] });
    const attributes = sinon.spy((attrs, context) => {
      attrs.title = context.option.description ?? "No option description";
    });
    customize((spec) => spec.optionAttributes(attributes));
    await render(
      <template>
        <DSelect
          @options={{state.options}}
          @valueRecords={{records}}
          @variant="static"
        />
      </template>
    );
    await dSelect().open();
    assert.strictEqual(
      attributes.callCount,
      1,
      "the rendered row evaluates attributes once"
    );
    assert.strictEqual(
      attributes.firstCall.args[1].record,
      record,
      "attributes receive the canonical record"
    );
    assert.strictEqual(
      attributes.firstCall.args[1].option.description,
      undefined,
      "the source option has no own description"
    );
    assert
      .dom('[data-value="a"] .d-select__option-description')
      .hasText(
        "Detail",
        "valueRecords supplies the merged resolved option description"
      );
    assert
      .dom('[role="option"][data-value="a"]')
      .hasAttribute(
        "title",
        "No option description",
        "attributes read the option's own description"
      );

    state.options = [selectOption(record)];
    await settled();
    assert.strictEqual(
      attributes.callCount,
      1,
      "equal own settings reuse the attribute cache"
    );

    state.options = [selectOption(record, { description: "Detail" })];
    await settled();
    assert.strictEqual(
      attributes.callCount,
      2,
      "changed own option settings recompute attributes even when the merged resolved option is unchanged"
    );
    assert.strictEqual(
      attributes.lastCall.args[1].option.description,
      "Detail",
      "the callback receives the new own description"
    );
    assert
      .dom('[role="option"][data-value="a"]')
      .hasAttribute(
        "title",
        "Detail",
        "the rendered attributes follow the new own settings"
      );
    assert
      .dom('[data-value="a"] .d-select__option-description')
      .hasText(
        "Detail",
        "the merged resolved option description remains unchanged"
      );

    state.options = [selectOption(record, { description: "Detail" })];
    await settled();
    assert.strictEqual(
      attributes.callCount,
      2,
      "equivalent own settings still reuse attributes"
    );

    state.options = [record];
    await settled();
    assert.strictEqual(
      attributes.callCount,
      3,
      "removing an own setting recomputes attributes"
    );
    assert.strictEqual(
      attributes.lastCall.args[1].option.description,
      undefined,
      "the callback sees the removed own description"
    );
    assert
      .dom('[role="option"][data-value="a"]')
      .hasAttribute(
        "title",
        "No option description",
        "removing the own setting restores the initial attributes"
      );
    assert
      .dom('[data-value="a"] .d-select__option-description')
      .hasText(
        "Detail",
        "valueRecords continues supplying the resolved option description"
      );
  });
});
module(
  "Integration | ui-kit | select | DSelect | local inputs",
  function (hooks) {
    setupRenderingTest(hooks);

    test("chips and the trigger share one record with list blocks and refresh together", async function (assert) {
      for (const multiple of [false, true]) {
        const surface = multiple ? "chips" : "the trigger";
        const state = trackedObject({ label: "Before" });
        const options = () => [
          { id: "a", name: state.label },
          { id: "b", name: "Other" },
        ];
        const value = multiple ? ["a"] : "a";
        const variant = multiple ? "typeahead" : "button";
        const selections = new Map();
        const listed = new Map();
        const showSelection = (input) => {
          const record = recordOf(input);
          selections.set(record.id, record);
          return record.name;
        };
        const showOption = (input) => {
          const record = recordOf(input);
          listed.set(record.id, record);
          return record.name;
        };
        await render(
          <template>
            <DSelect
              @multiple={{multiple}}
              @options={{options}}
              @value={{value}}
              @variant={{variant}}
            >
              <:selection as |option|>
                <span class="local-inputs__selection">{{showSelection
                    option.record
                  }}</span>
              </:selection>
              <:option as |option|>
                <span class="local-inputs__option">{{showOption
                    option.record
                  }}</span>
              </:option>
            </DSelect>
          </template>
        );
        assert
          .dom(".local-inputs__selection")
          .hasText(
            "Before",
            `${surface}: the held surface renders before opening`
          );
        const before = selections.get("a");
        await dSelect().open();
        assert
          .dom('[role="option"][data-value="a"]')
          .hasAttribute(
            "data-name",
            "Before",
            `${surface}: the row's public label starts as the record's`
          );
        assert.strictEqual(
          listed.get("a"),
          before,
          `${surface}: the list block and the held block receive the same local record`
        );
        await dSelect().close();
        await dSelect().open();
        assert.strictEqual(
          listed.get("a"),
          before,
          `${surface}: reopening retains the local record`
        );
        assert.strictEqual(
          selections.get("a"),
          before,
          `${surface}: reopening retains the held record`
        );

        state.label = "After";
        await settled();
        const after = selections.get("a");
        assert
          .dom(".local-inputs__selection")
          .hasText(
            "After",
            `${surface}: the held block refreshes from the tracked builder`
          );
        assert
          .dom('[role="option"][data-value="a"] .local-inputs__option')
          .hasText("After", `${surface}: the open list block refreshes too`);
        assert
          .dom('[role="option"][data-value="a"]')
          .hasAttribute(
            "data-name",
            "After",
            `${surface}: the row's public label follows the new record`
          );
        assert
          .dom(".d-select")
          .hasAttribute(
            "data-name",
            "After",
            `${surface}: the root's held label follows the new record`
          );
        assert
          .dom(multiple ? '.d-select__chip[data-value="a"]' : ".d-select")
          .hasAttribute(
            "data-name",
            "After",
            `${surface}: the held surface's public label follows the new record`
          );
        assert.notStrictEqual(
          after,
          before,
          `${surface}: the tracked change replaces the held record`
        );
        assert.strictEqual(
          listed.get("a"),
          after,
          `${surface}: the refreshed list and held blocks share the new record`
        );
        await dSelect().close();
        await dSelect().open();
        assert.strictEqual(
          listed.get("a"),
          after,
          `${surface}: later list reads retain the refreshed record`
        );
        assert.strictEqual(
          selections.get("a"),
          after,
          `${surface}: later held reads retain the refreshed record`
        );
      }
    });

    test("reuse option attributes across filtering until a builder dependency changes", async function (assert) {
      const state = trackedObject({ prefix: "Alpha" });
      const options = () => [
        { id: "a", name: `${state.prefix} A` },
        { id: "b", name: `${state.prefix} B` },
      ];
      const attributes = sinon.spy((attrs, { record }) => {
        attrs.title = record.name;
      });
      customize((spec) => spec.optionAttributes(attributes));
      await render(
        <template>
          <DSelect
            @debounce={{false}}
            @options={{options}}
            @variant="typeahead"
          />
        </template>
      );
      await dSelect().open();
      assert.strictEqual(
        attributes.callCount,
        2,
        "each initial row evaluates its attributes once"
      );
      assert
        .dom('[role="option"][data-value="a"]')
        .hasAttribute(
          "title",
          "Alpha A",
          "the customization draws the initial record"
        );
      const original = attributes.firstCall.args[1].record;

      await dSelect().search("alpha");
      assert
        .dom('[role="option"]')
        .exists({ count: 2 }, "the query keeps both keys displayed");
      assert.strictEqual(
        attributes.callCount,
        2,
        "filtering unchanged local inputs reuses cached option attributes"
      );
      await triggerKeyEvent('[role="combobox"]', "keydown", "Home");
      await triggerKeyEvent('[role="combobox"]', "keydown", "ArrowDown");
      await triggerKeyEvent('[role="combobox"]', "keydown", "ArrowDown");
      assert
        .dom('[role="option"].--active')
        .hasAttribute("data-value", "b", "navigation changes the active row");
      assert.strictEqual(
        attributes.callCount,
        2,
        "navigation also retains the cached attributes"
      );

      state.prefix = "Alpha refreshed";
      await settled();
      assert.strictEqual(
        attributes.callCount,
        4,
        "a tracked builder change recomputes each row's attributes once"
      );
      assert
        .dom('[role="option"][data-value="a"]')
        .hasAttribute(
          "title",
          "Alpha refreshed A",
          "the first row uses its refreshed record"
        );
      assert
        .dom('[role="option"][data-value="b"]')
        .hasAttribute(
          "title",
          "Alpha refreshed B",
          "the second row uses its refreshed record"
        );
      const refreshed = attributes
        .getCalls()
        .findLast((call) => call.args[1].record.id === "a").args[1].record;
      assert.notStrictEqual(
        refreshed,
        original,
        "attribute callbacks receive the new local record"
      );
      await dSelect().search("alpha refreshed");
      assert
        .dom('[role="option"]')
        .exists({ count: 2 }, "the next query still displays both keys");
      assert.strictEqual(
        attributes.callCount,
        4,
        "later filtering reuses the refreshed resolved options' attributes"
      );
    });
  }
);
module("Integration | ui-kit | select | DSelect | held view", function (hooks) {
  setupRenderingTest(hooks);

  /** Wrap the bound action callback; action accessors cannot be spied on as methods. */
  function spyOnHeldData(host, name) {
    const spy = sinon.spy(host[name]);
    Object.defineProperty(host, name, { configurable: true, value: spy });
    return spy;
  }

  function deferred() {
    let resolve;
    const promise = new Promise((res) => (resolve = res));
    return { promise, resolve };
  }

  ["typeahead", "button", "static"].forEach((variant) => {
    test(`${variant} single trigger updates resolved option presentation outside held async data`, async function (assert) {
      const record = { id: "a", name: "Record", detail: "Record detail" };
      const options = [selectOption(record, { label: "Source" })];
      const filterBy = () => true;
      const state = trackedObject({ label: "Before" });
      customize((spec) =>
        spec.content((inputs, { filter, control }) =>
          inputs.map((option) =>
            option.with({
              label: filter || state.label,
              icon: control.filter ? "xmark" : "star",
              description: `${state.label} detail`,
            })
          )
        )
      );
      let resolveSingle;
      class Probe extends EngineProbe {
        constructor() {
          super(...arguments);
          resolveSingle = spyOnHeldData(this.host, "resolveSingle");
        }
      }
      await render(
        <template>
          <Probe
            @debounce={{false}}
            @filterBy={{filterBy}}
            @options={{options}}
            @value="a"
            @variant={{variant}}
          />
        </template>
      );
      const label =
        variant === "typeahead" ? ".d-select__input" : ".d-select__value";
      if (variant === "typeahead") {
        assert
          .dom(label)
          .hasValue(
            "Before",
            "the resting input shows the held resolved option label"
          );
      } else {
        assert
          .dom(label)
          .hasText(
            "Before",
            "the closed trigger shows the held resolved option label"
          );
      }
      assert
        .dom("[role='listbox']")
        .doesNotExist("the held view runs while closed");
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-name",
          "Before",
          "the trigger hook reads the held resolved option"
        );
      const engine = probedEngine();
      assert.strictEqual(
        engine.heldOption?.(record)?.icon,
        "star",
        "the closed trigger carries the content icon"
      );
      assert.strictEqual(
        engine.heldOption?.(record)?.description,
        "Before detail",
        "the held resolved option carries the content description"
      );
      const runs = resolveSingle.callCount;
      assert.true(
        runs > 0,
        "the actual single held async-data boundary was exercised"
      );
      state.label = "After";
      await settled();
      if (variant === "typeahead") {
        assert
          .dom(label)
          .hasValue(
            "After",
            "closed resolved option presentation updates the resting input"
          );
      } else {
        assert
          .dom(label)
          .hasText(
            "After",
            "closed resolved option presentation updates the trigger"
          );
      }
      assert
        .dom(".d-select")
        .hasAttribute("data-name", "After", "the held hook updates too");
      assert.strictEqual(
        engine.heldOption?.(record)?.record,
        record,
        "the held resolved option retains the canonical record"
      );
      assert.strictEqual(
        engine.heldOption?.(record)?.description,
        "After detail",
        "content re-derives the description"
      );
      assert.strictEqual(
        resolveSingle.callCount,
        runs,
        "presentation never re-runs single held async data"
      );
      const query = variant === "static" ? "" : "query";
      if (query) {
        await dSelect().search(query);
      } else {
        await dSelect().open();
      }
      const listedLabel = query || "After";
      assert
        .dom('[role="option"][data-value="a"]')
        .hasText(
          `${listedLabel} After detail`,
          "the list content sees its own filter"
        );
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-name",
          "After",
          "list activity never changes the held name"
        );
      assert.strictEqual(
        engine.heldOption?.(record)?.icon,
        "star",
        "list activity never changes the held icon through control.filter"
      );
      assert.strictEqual(
        engine.heldOption?.(record)?.description,
        "After detail",
        "list activity never changes held detail"
      );
      await dSelect().close();
    });
  });

  test("chips update and keep at-rest properties while typing without rerunning held async data", async function (assert) {
    const records = [
      { id: "a", name: "Record A" },
      { id: "b", name: "Record B" },
    ];
    const state = trackedObject({ label: "Before" });
    const filterBy = () => true;
    customize((spec) =>
      spec.content((inputs, { filter, control }) =>
        inputs.map((option) =>
          option.with({
            label: `${filter || state.label} ${option.record.id}`,
            icon: control.filter ? "xmark" : "star",
          })
        )
      )
    );
    let resolveMulti;
    class Probe extends EngineProbe {
      constructor() {
        super(...arguments);
        resolveMulti = spyOnHeldData(this.host, "resolveMulti");
      }
    }
    await render(
      <template>
        <Probe
          @debounce={{false}}
          @filterBy={{filterBy}}
          @multiple={{true}}
          @options={{records}}
          @value={{array "a" "b"}}
        />
      </template>
    );
    assert
      .dom('.d-select__chip[data-value="a"] .d-select__chip-label')
      .hasText(
        "Before a",
        "chips read the held resolved option before opening"
      );
    assert
      .dom('.d-select__chip[data-value="b"]')
      .hasAttribute(
        "data-name",
        "Before b",
        "each chip has its resolved option name"
      );
    const runs = resolveMulti.callCount;
    assert.true(
      runs > 0,
      "the real multi held async-data boundary was exercised"
    );
    assert.strictEqual(
      probedEngine().heldOption?.(records[0])?.icon,
      "star",
      "chips carry the at-rest content icon"
    );
    state.label = "After";
    await settled();
    assert
      .dom('.d-select__chip[data-value="a"] .d-select__chip-label')
      .hasText("After a", "closed chips follow content dependencies");
    assert
      .dom('.d-select__chip[data-value="b"]')
      .hasAttribute("data-name", "After b", "chip names update outside data");
    await dSelect().search("query");
    assert
      .dom('[role="option"][data-value="a"]')
      .hasText("query a", "the list has live content properties");
    assert
      .dom('.d-select__chip[data-value="a"] .d-select__chip-label')
      .hasText("After a", "typing leaves held labels at rest");
    assert
      .dom(".d-select")
      .hasAttribute(
        "data-name",
        "After a,After b",
        "the trigger names every at-rest held resolved option"
      );
    assert.strictEqual(
      probedEngine().heldOption?.(records[0])?.icon,
      "star",
      "typing leaves the held icon at rest"
    );
    assert.strictEqual(
      resolveMulti.callCount,
      runs,
      "neither presentation nor typing re-runs held async data"
    );
  });

  test("compact chips strip and screen-reader list share current resolved option labels", async function (assert) {
    const records = [
      { id: "a", name: "Record A" },
      { id: "b", name: "Record B" },
    ];
    const state = trackedObject({ prefix: "Before" });
    const filterBy = () => true;
    customize((spec) =>
      spec.content((inputs, { filter }) =>
        inputs.map((option) =>
          option.with({
            label: `${filter || state.prefix} ${option.record.id}`,
          })
        )
      )
    );
    let resolveMulti;
    class Probe extends EngineProbe {
      constructor() {
        super(...arguments);
        resolveMulti = spyOnHeldData(this.host, "resolveMulti");
      }
    }
    await render(
      <template>
        <Probe
          @debounce={{false}}
          @filterBy={{filterBy}}
          @maxVisibleChips={{1}}
          @multiple={{true}}
          @options={{records}}
          @value={{array "a" "b"}}
          @variant="typeahead"
        />
      </template>
    );
    assert
      .dom('.d-select__chip[data-value="a"] .d-select__chip-label')
      .hasText(
        "Before a",
        "the visible compact chip reads its resolved option"
      );
    await click(".d-select__input");
    assert
      .dom(".d-select__strip")
      .hasAttribute("role", "list", "the strip says it is a list");
    assert.deepEqual(
      findAll("ul.sr-only li").map((element) => element.textContent.trim()),
      ["Before a", "Before b"],
      "the held description includes the overflow resolved option's label too"
    );
    const descriptions = find(".d-select__input")
      .getAttribute("aria-describedby")
      .split(/\s+/);
    assert.true(
      descriptions.includes(find("ul.sr-only").id),
      "the combobox actually references the held list"
    );
    await dSelect().open();
    assert
      .dom('.d-select__strip-item[data-value="b"] .d-select__strip-label')
      .hasText(
        "Before b",
        "the compact typeahead renders a strip for the overflow resolved option"
      );
    const runs = resolveMulti.callCount;
    state.prefix = "After";
    await settled();
    assert
      .dom('.d-select__strip-item[data-value="a"]')
      .hasAttribute(
        "data-name",
        "After a",
        "strip names use the resolved option"
      );
    assert
      .dom('.d-select__strip-item[data-value="b"] .d-select__strip-label')
      .hasText("After b", "strip labels update outside held data");
    assert.deepEqual(
      findAll("ul.sr-only li").map((element) => element.textContent.trim()),
      ["After a", "After b"],
      "the screen-reader held list updates outside data"
    );
    await dSelect().search("query");
    assert
      .dom('.d-select__strip-item[data-value="b"] .d-select__strip-label')
      .hasText("After b", "typing cannot change strip presentation");
    assert.strictEqual(
      resolveMulti.callCount,
      runs,
      "the strip and screen-reader list do not rerun held async data"
    );
  });

  test("content dropping two held inputs leaves their chips and values intact", async function (assert) {
    const records = [
      { id: "a", name: "Record A" },
      { id: "b", name: "Record B" },
      { id: "c", name: "Record C" },
    ];
    const options = records.map((record) =>
      selectOption(record, { label: `Held ${record.id}` })
    );
    const state = trackedObject({ drop: false });
    customize((spec) =>
      spec.content((inputs) =>
        inputs
          .filter((option) => !state.drop || option.record.id === "c")
          .map((option) =>
            option.with({ label: `Content ${option.record.id}` })
          )
      )
    );
    const onChange = sinon.spy();
    await render(
      <template>
        <EngineProbe
          @multiple={{true}}
          @onChange={{onChange}}
          @options={{options}}
          @value={{array "a" "b"}}
        />
      </template>
    );
    assert
      .dom('.d-select__chip[data-value="a"] .d-select__chip-label')
      .hasText("Content a", "held content runs before opening");
    await dSelect().open();
    state.drop = true;
    await settled();
    assert
      .dom('[role="option"]')
      .exists(
        { count: 1 },
        "the step really drops both held rows from the list"
      );
    assert
      .dom(".d-select__chip")
      .exists({ count: 2 }, "neither held chip is dropped");
    for (const key of ["a", "b"]) {
      assert
        .dom(`.d-select__chip[data-value="${key}"] .d-select__chip-label`)
        .hasText(
          `Held ${key}`,
          "a dropped input falls back to its own properties"
        );
    }
    assert
      .dom(".d-select")
      .hasAttribute("data-value", "a,b", "content never removes held values");
    assert.true(
      onChange.notCalled,
      "a presentation change emits no selection change"
    );
  });

  test("control.pending re-derives the closed trigger resolved option without loading", async function (assert) {
    const record = { id: "a", name: "Record" };
    const records = [record];
    const load = sinon.spy(() => []);
    customize((spec) =>
      spec.content((inputs, { control }) =>
        inputs.map((option) =>
          option.with({
            label: "Held",
            icon: control.pending ? "spinner" : "star",
          })
        )
      )
    );
    await render(
      <template>
        <EngineProbe
          @load={{load}}
          @value="a"
          @valueRecords={{records}}
          @variant="button"
        />
      </template>
    );
    assert
      .dom(".d-select__value")
      .hasText("Held", "the trigger reads native content while closed");
    const engine = probedEngine();
    assert.strictEqual(
      engine.heldOption?.(record)?.icon,
      "star",
      "the closed resolved option starts idle"
    );
    const gate = deferred();
    const updating = engine.update(() => gate.promise);
    try {
      await waitUntil(() => engine.pending);
      assert.strictEqual(
        engine.heldOption?.(record)?.icon,
        "spinner",
        "pending invalidates content while closed"
      );
      assert.dom('[role="listbox"]').doesNotExist("the control stays closed");
      assert.true(load.notCalled, "the at-rest view starts no paged load");
    } finally {
      gate.resolve();
      await updating;
      await settled();
    }
    assert.strictEqual(
      engine.heldOption?.(record)?.icon,
      "star",
      "settling invalidates the view again"
    );
  });

  [false, true].forEach((multiple) => {
    test(`typing with a paged source never aborts a pending ${multiple ? "batch" : "single"} resolve`, async function (assert) {
      const record = { id: "a", name: "Answer" };
      const gate = deferred();
      const resolve = sinon.spy(() => gate.promise);
      const resolveValue = multiple ? undefined : resolve;
      const resolveValues = multiple ? resolve : undefined;
      const value = multiple ? ["a"] : "a";
      const load = sinon.spy((filter) => [
        { id: "page", name: filter || "Page" },
      ]);
      customize((spec) =>
        spec.content((inputs, { filter }) =>
          inputs.map((option) =>
            option.with({ label: filter || "Held answer" })
          )
        )
      );
      const rendering = render(
        <template>
          <EngineProbe
            @debounce={{false}}
            @load={{load}}
            @multiple={{multiple}}
            @resolveValue={{resolveValue}}
            @resolveValues={{resolveValues}}
            @value={{value}}
            @variant="typeahead"
          />
        </template>
      );
      let opening;
      let typing;
      try {
        await waitUntil(() => resolve.called && find(".d-select"));
        opening = dSelect().open();
        await waitUntil(() => find('[role="option"][data-value="page"]'));
        const signal = resolve.firstCall.args[1].signal;
        typing = dSelect().search("query");
        await waitUntil(
          () =>
            find('[role="option"][data-value="page"]')?.dataset.name === "query"
        );
        assert.false(
          signal.aborted,
          "typing and accepting a query page never abort held resolution"
        );
        assert.strictEqual(
          resolve.callCount,
          1,
          "typing never starts a second held request"
        );
        assert.true(
          load.args.some(([filter]) => filter === "query"),
          "a real paged query ran while the held value was pending"
        );
      } finally {
        gate.resolve(multiple ? [record] : record);
        await rendering;
        await opening;
        await typing;
        await settled();
      }
      if (multiple) {
        assert
          .dom('.d-select__chip[data-value="a"] .d-select__chip-label')
          .hasText(
            "Held answer",
            "the original resolve settles into the at-rest chip"
          );
      } else {
        await dSelect().close();
        assert
          .dom(".d-select__input")
          .hasValue(
            "Held answer",
            "the original resolve settles into the resting trigger"
          );
      }
      assert
        .dom(".d-select")
        .doesNotHaveAttribute(
          "data-unresolved",
          "the original answer is resolved"
        );
      assert.strictEqual(
        probedEngine().heldOption?.(record)?.record,
        record,
        "the original request supplies the key's record"
      );
    });
  });

  test("reload retries an unresolved trigger or chip and replaces its fallback", async function (assert) {
    for (const multiple of [false, true]) {
      const surface = multiple ? "chip" : "trigger";
      const record = { id: "a", name: "Recovered record" };
      const resolve = sinon
        .stub()
        .onFirstCall()
        .returns(multiple ? [] : undefined)
        .onSecondCall()
        .returns(
          multiple
            ? [selectOption(record, { label: "Recovered resolved option" })]
            : selectOption(record, { label: "Recovered resolved option" })
        );
      const resolveValue = multiple ? undefined : resolve;
      const resolveValues = multiple ? resolve : undefined;
      const value = multiple ? ["a"] : "a";
      const options = [];
      await render(
        <template>
          <EngineProbe
            @multiple={{multiple}}
            @options={{options}}
            @resolveValue={{resolveValue}}
            @resolveValues={{resolveValues}}
            @value={{value}}
            @variant="button"
          />
        </template>
      );
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-unresolved",
          "true",
          `${surface}: the first answer is an unresolved fallback`
        );
      probedEngine().reload();
      await settled();
      assert.strictEqual(
        resolve.callCount,
        2,
        `${surface}: reload eviction retries the mounted held async data`
      );
      assert
        .dom(".d-select")
        .doesNotHaveAttribute(
          "data-unresolved",
          `${surface}: the retried record clears unresolved state`
        );
      assert
        .dom(multiple ? ".d-select__chip-label" : ".d-select__value")
        .hasText(
          "Recovered resolved option",
          `${surface}: the retried answer's explicit label reaches the held surface`
        );
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-name",
          "Recovered resolved option",
          `${surface}: the retried resolved option names the trigger`
        );
    }
  });

  [false, true].forEach((unresolved) => {
    test(`announcer speaks the at-rest ${unresolved ? "unresolved" : "resolved"} option when a chip is removed under a live filter`, async function (assert) {
      retainA11yAnnouncements();
      const record = { id: "a", name: "Record name" };
      const options = unresolved
        ? [{ id: "b", name: "Other" }]
        : [record, { id: "b", name: "Other" }];
      const resolveValues = () => [];
      const filterBy = () => true;
      const state = trackedObject({ value: ["a"], label: "Before" });
      const onChange = (value) => (state.value = value);
      customize((spec) =>
        spec.content((inputs, { filter }) =>
          inputs.map((option) => option.with({ label: filter || state.label }))
        )
      );
      await render(
        <template>
          <EngineProbe
            @debounce={{false}}
            @filterBy={{filterBy}}
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{options}}
            @resolveValues={{resolveValues}}
            @value={{state.value}}
          /><SelectLiveRegions />
        </template>
      );
      state.label = "After";
      await settled();
      await dSelect().search("query");
      await dSelect().remove("a");
      assert
        .dom("#a11y-announcements-polite")
        .hasText(
          probedEngine().text("optionRemoved", { item: "After" }),
          "removal announces the current at-rest resolved option, not the record or the query's row"
        );
      assert
        .dom(".d-select__chip")
        .doesNotExist("the real chip removal occurred");
    });
  });

  ["trigger", "chips", "strip"].forEach((surface) => {
    test(`${surface} keeps the unresolved branch until a page supplies its record`, async function (assert) {
      const multiple = surface !== "trigger";
      const value = multiple ? ["missing", "other"] : "missing";
      const variant = multiple ? "typeahead" : "button";
      const records = [{ id: "other", name: "Other" }];
      let page = [];
      const load = () => page;
      const resolveValue = () => undefined;
      const resolveValues = () => [];
      customize((spec) =>
        spec.content((inputs) =>
          inputs.map((option) =>
            option.with({
              label:
                option.record.name === "Arrived"
                  ? "Available missing"
                  : `Unavailable ${option.record.id}`,
            })
          )
        )
      );
      let heldData;
      class Probe extends EngineProbe {
        constructor() {
          super(...arguments);
          heldData = spyOnHeldData(
            this.host,
            multiple ? "resolveMulti" : "resolveSingle"
          );
        }
      }
      await render(
        <template>
          <Probe
            @debounce={{false}}
            @load={{load}}
            @maxVisibleChips={{1}}
            @multiple={{multiple}}
            @resolveValue={{resolveValue}}
            @resolveValues={{resolveValues}}
            @value={{value}}
            @valueRecords={{records}}
            @variant={{variant}}
          />
        </template>
      );
      if (multiple) {
        await dSelect().open();
      }
      const selector =
        surface === "trigger"
          ? ".d-select__value"
          : surface === "chips"
            ? '.d-select__chip[data-value="missing"]'
            : '.d-select__strip-item[data-value="missing"]';
      assert
        .dom(`${selector} .d-select__unresolved`)
        .hasText(
          "Unavailable missing",
          "the explicit resolved option label stays inside unresolved markup"
        );
      assert
        .dom(surface === "trigger" ? ".d-select" : selector)
        .hasAttribute(
          "data-name",
          "Unavailable missing",
          "unresolved surface hooks use resolved option labels"
        );
      assert
        .dom(".d-select")
        .hasAttribute(
          "data-unresolved",
          "true",
          "an explicit resolved option label never resolves a fallback"
        );
      const fallback = probedEngine().resolveSingleSync("missing");
      assert.true(
        probedEngine().heldOption?.(fallback)?.unresolved,
        "the surface shows the resolved option's unresolved state"
      );
      const runs = heldData.callCount;
      const arrived = { id: "missing", name: "Arrived" };
      page = [arrived];
      await dSelect().search("query");
      assert
        .dom(`${selector} .d-select__unresolved`)
        .doesNotExist(
          "the current resolved option leaves the unresolved branch even though async data still holds the fallback"
        );
      assert
        .dom(selector)
        .includesText(
          "Available missing",
          "the held surface reads the newly canonical resolved option"
        );
      assert
        .dom(".d-select")
        .doesNotHaveAttribute(
          "data-unresolved",
          "the arriving page resolves the held resolved option"
        );
      assert.strictEqual(
        probedEngine().heldOption?.(fallback)?.record,
        arrived,
        "the old descriptor's floor never replaces the page record"
      );
      assert.strictEqual(
        heldData.callCount,
        runs,
        "page presentation refreshes outside held async data"
      );
    });
  });

  ["trigger", "chips", "strip"].forEach((surface) => {
    test(`${surface} custom blocks receive the current record after a fallback gains a page record`, async function (assert) {
      const multiple = surface !== "trigger";
      const value = multiple ? ["missing", "other"] : "missing";
      const variant = multiple ? "typeahead" : "button";
      const records = [{ id: "other", name: "Other" }];
      const arrived = { id: "missing", name: "Arrived" };
      const updated = { id: "missing", name: "Updated" };
      const yielded = new Map();
      const showRecord = (branch, record) => {
        yielded.set(`${branch}:${record.id}`, record);
        return record.name;
      };
      let page = [];
      const load = () => page;
      const resolveValue = () => undefined;
      const resolveValues = () => [];
      const createUnresolvedRecord = (id) => ({ id, name: "Fallback" });
      customize((spec) =>
        spec.content((inputs) =>
          inputs.map((option) =>
            option.with({ label: `Display ${option.record.name}` })
          )
        )
      );
      await render(
        <template>
          <DSelect
            @createUnresolvedRecord={{createUnresolvedRecord}}
            @debounce={{false}}
            @load={{load}}
            @maxVisibleChips={{1}}
            @multiple={{multiple}}
            @resolveValue={{resolveValue}}
            @resolveValues={{resolveValues}}
            @value={{value}}
            @valueRecords={{records}}
            @variant={{variant}}
          >
            <:selection as |option|>
              <span class="held-block__selection">{{showRecord
                  "selection"
                  option.record
                }}</span>
            </:selection>
            <:unresolved as |option|>
              <span class="held-block__unresolved">{{showRecord
                  "unresolved"
                  option.record
                }}</span>
            </:unresolved>
          </DSelect>
        </template>
      );
      if (surface === "strip") {
        await dSelect().open();
      }
      const selector =
        surface === "trigger"
          ? ".d-select__value"
          : surface === "chips"
            ? '.d-select .d-select__chip[data-value="missing"]'
            : '.d-select__strip-item[data-value="missing"]';
      const nameSelector = surface === "trigger" ? ".d-select" : selector;
      assert
        .dom(`${selector} .held-block__unresolved`)
        .hasText(
          "Fallback",
          "the unresolved block receives the fallback record"
        );
      assert.strictEqual(
        yielded.get("unresolved:missing")?.id,
        "missing",
        "the unresolved block receives the held key"
      );
      assert
        .dom(nameSelector)
        .hasAttribute(
          "data-name",
          "Display Fallback",
          "the surface name uses content presentation rather than the block's record name"
        );

      page = [arrived];
      await dSelect().search("first");
      assert
        .dom(`${selector} .held-block__unresolved`)
        .doesNotExist(
          "the page record takes the surface out of the unresolved branch"
        );
      assert
        .dom(`${selector} .held-block__selection`)
        .hasText(
          "Arrived",
          "the selection block renders the current page record's name"
        );
      assert.strictEqual(
        yielded.get("selection:missing"),
        arrived,
        "the selection block receives the actual page record rather than a fallback or a presentation copy"
      );
      assert
        .dom(nameSelector)
        .hasAttribute(
          "data-name",
          "Display Arrived",
          "the surface name and block follow the same key's record"
        );

      page = [updated];
      await dSelect().search("second");
      assert
        .dom(`${selector} .held-block__selection`)
        .hasText(
          "Updated",
          "the resolved block also follows a later replacement record"
        );
      assert.strictEqual(
        yielded.get("selection:missing"),
        updated,
        "the block keeps receiving the current record after the branch has already changed"
      );
    });
  });

  test("adding the first chip announces the native content label", async function (assert) {
    retainA11yAnnouncements();
    const record = { id: "a", name: "Raw" };
    const options = [record];
    const state = trackedObject({ value: [] });
    const onChange = (value) => (state.value = value);
    customize((spec) =>
      spec.content((inputs) =>
        inputs.map((option) => option.with({ label: "Pretty" }))
      )
    );
    await render(
      <template>
        <DSelect
          @multiple={{true}}
          @onChange={{onChange}}
          @options={{options}}
          @value={{state.value}}
        /><SelectLiveRegions />
      </template>
    );
    assert.dom(".d-select__chip").doesNotExist("the multi-select starts empty");
    await dSelect().open();
    assert
      .dom('[role="option"][data-value="a"]')
      .hasText("Pretty", "native content names the option before it is held");
    await dSelect().select("a");
    assert
      .dom('.d-select__chip[data-value="a"] .d-select__chip-label')
      .hasText("Pretty", "the newly held chip shows the content label");
    assert
      .dom("#a11y-announcements-polite")
      .hasText(
        i18n("d_select.option_added", { item: "Pretty" }),
        "adding the first held value announces the same content label as its chip"
      );
  });
});
module(
  "Integration | ui-kit | select | DSelect | disabled picks",
  function (hooks) {
    setupRenderingTest(hooks);

    test("click and keyboard Enter refuse a row disabled by the list or by valueRecords", async function (assert) {
      retainA11yAnnouncements();
      for (const source of ["list", "valueRecords"]) {
        for (const gesture of ["click", "keyboard Enter"]) {
          const name = `${gesture} by ${source}`;
          const blocked = { id: "blocked", name: "Blocked" };
          const enabled = { id: "enabled", name: "Enabled" };
          const disabled = selectOption(blocked, { disabled: true });
          const options = [enabled, source === "list" ? disabled : blocked];
          const records = source === "valueRecords" ? [disabled] : [];
          const state = trackedObject({ value: [] });
          const onChange = sinon.spy((value) => (state.value = value));
          await render(
            <template>
              <DSelect
                @multiple={{true}}
                @onChange={{onChange}}
                @options={{options}}
                @value={{state.value}}
                @valueRecords={{records}}
                @variant="typeahead"
              /><SelectLiveRegions />
            </template>
          );
          await dSelect().open();
          assert
            .dom('[role="option"][data-value="blocked"]')
            .hasAttribute(
              "aria-disabled",
              "true",
              `${name}: the merged resolved option disables the actual option`
            );
          if (gesture === "click") {
            await click('[role="option"][data-value="blocked"]');
          } else {
            assert
              .dom("input.d-select__input")
              .exists(
                `${name}: the rendered typeahead supplies the keyboard target`
              );
            await triggerKeyEvent(
              "input.d-select__input",
              "keydown",
              "ArrowDown"
            );
            assert
              .dom('[role="option"][data-value="blocked"]')
              .hasClass(
                "--active",
                `${name}: keyboard navigation reaches the disabled row`
              );
            await triggerKeyEvent("input.d-select__input", "keydown", "Enter");
          }
          assert.strictEqual(
            onChange.callCount,
            0,
            `${name}: activating the disabled row emits nothing`
          );
          assert.deepEqual(
            state.value,
            [],
            `${name}: the value stays unchanged`
          );
          assert
            .dom(".d-select__chip")
            .doesNotExist(`${name}: no chip is added`);
          assert
            .dom('[role="listbox"]')
            .exists(`${name}: refusal leaves the list open`);
          assert
            .dom("#a11y-announcements-polite")
            .doesNotIncludeText(
              i18n("d_select.option_added", { item: blocked.name }),
              `${name}: refusal never announces an addition`
            );
        }
      }
    });

    test("a closed control.select leaves no chip or add announcement", async function (assert) {
      const blocked = { id: "blocked", name: "Blocked" };
      const options = [selectOption(blocked, { disabled: true })];
      const state = trackedObject({ value: [] });
      const onChange = sinon.spy((value) => (state.value = value));
      let control;
      customize((spec) =>
        spec.config((_config, context) => {
          control = context.control;
        })
      );
      retainA11yAnnouncements();
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{options}}
            @value={{state.value}}
            @variant="typeahead"
          /><SelectLiveRegions />
        </template>
      );

      control.select({ ...blocked, name: "Programmatic copy" });
      await settled();

      assert.strictEqual(
        onChange.callCount,
        0,
        "a closed programmatic pick consults the listed resolved option"
      );
      assert.deepEqual(state.value, [], "the parent value stays unchanged");
      assert.dom(".d-select__chip").doesNotExist("no refused chip appears");
      assert
        .dom('[role="listbox"]')
        .doesNotExist("the pick never opens the list");
      assert
        .dom("#a11y-announcements-polite")
        .doesNotIncludeText(
          i18n("d_select.option_added", { item: blocked.name }),
          "the canonical resolved option is not announced as added"
        );
      assert
        .dom("#a11y-announcements-polite")
        .doesNotIncludeText(
          i18n("d_select.option_added", { item: "Programmatic copy" }),
          "the passed copy is not announced as added"
        );
    });

    for (const parser of ["default", "custom"]) {
      test(`${parser} multi paste drops refused inputs before the cap`, async function (assert) {
        const blocked = { id: "blocked", name: "Blocked" };
        const a = { id: "a", name: "A" };
        const b = { id: "b", name: "B" };
        const c = { id: "c", name: "C" };
        const options = [blocked, a, b, c];
        const records = [selectOption(blocked, { disabled: true })];
        const parsePaste =
          parser === "custom"
            ? () => [
                blocked,
                blocked,
                selectOption(a, { disabled: true }),
                a,
                a,
                b,
                c,
              ]
            : undefined;
        const state = trackedObject({ value: [] });
        const onChange = sinon.spy((value) => (state.value = value));
        retainA11yAnnouncements();
        await render(
          <template>
            <DSelect
              @maximum={{2}}
              @multiple={{true}}
              @onChange={{onChange}}
              @options={{options}}
              @parsePaste={{parsePaste}}
              @value={{state.value}}
              @valueRecords={{records}}
              @variant="typeahead"
            /><SelectLiveRegions />
          </template>
        );
        assert
          .dom("input.d-select__input")
          .exists("the typeahead has a native paste target");
        const data = new DataTransfer();
        data.setData("text/plain", "Blocked | Blocked | A | A | B | C");
        const event = new ClipboardEvent("paste", {
          clipboardData: data,
          bubbles: true,
          cancelable: true,
        });
        find("input.d-select__input").dispatchEvent(event);
        await settled();

        assert.deepEqual(
          state.value,
          ["a", "b"],
          "refused inputs leave capacity for later eligible keys"
        );
        assert.true(
          event.defaultPrevented,
          "the real paste handler consumes the batch"
        );
        assert.strictEqual(
          onChange.callCount,
          1,
          "paste emits one combined change"
        );
        assert.deepEqual(
          onChange.firstCall?.args[1],
          [a, b],
          "the payload contains only accepted records"
        );
        assert.false(
          "origin" in onChange.firstCall.args[2],
          "the change keeps the engine's own bookkeeping to itself"
        );
        assert.dom("#a11y-announcements-polite").includesText(
          i18n("d_select.bulk_add_summary", {
            added: i18n("d_select.bulk_add_summary", {
              added: i18n("d_select.options_added", { count: 2 }),
              not_added: i18n("d_select.options_not_added_held", { count: 1 }),
            }),
            not_added: i18n("d_select.options_not_added_limit", { count: 1 }),
          }),
          "refused inputs do not inflate held or cap counts"
        );
        assert
          .dom('.d-select__chip[data-value="blocked"]')
          .doesNotExist("the refused key has no chip");
        assert
          .dom(".d-select__chip")
          .exists({ count: 2 }, "both eligible values are held");
        assert
          .dom("#a11y-announcements-polite")
          .doesNotIncludeText(
            blocked.name,
            "the batch announcement never names the refused input"
          );
      });
    }

    test("an entirely refused custom paste emits and announces no addition", async function (assert) {
      const blocked = { id: "blocked", name: "Blocked" };
      const options = [selectOption(blocked, { disabled: true })];
      const parsePaste = () => [blocked, { ...blocked }];
      const state = trackedObject({ value: [] });
      const onChange = sinon.spy((value) => (state.value = value));
      retainA11yAnnouncements();
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{options}}
            @parsePaste={{parsePaste}}
            @value={{state.value}}
            @variant="typeahead"
          /><SelectLiveRegions />
        </template>
      );
      assert
        .dom("input.d-select__input")
        .exists("the typeahead supplies the paste target");
      const data = new DataTransfer();
      data.setData("text/plain", "Blocked | Blocked");
      find("input.d-select__input").dispatchEvent(
        new ClipboardEvent("paste", {
          clipboardData: data,
          bubbles: true,
          cancelable: true,
        })
      );
      await settled();

      assert.strictEqual(
        onChange.callCount,
        0,
        "an all-refused batch emits nothing"
      );
      assert.deepEqual(state.value, [], "the value remains empty");
      assert
        .dom(".d-select__chip")
        .doesNotExist("no chip survives the refused paste");
      assert
        .dom("#a11y-announcements-polite")
        .hasNoText(
          "a fully refused paste announces neither an addition nor a held or capped input"
        );
    });

    test("a held disabled chip remains removable", async function (assert) {
      const record = { id: "held", name: "Held" };
      const options = [selectOption(record, { disabled: true })];
      const state = trackedObject({ value: [record.id] });
      const onChange = sinon.spy((value) => (state.value = value));
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{options}}
            @value={{state.value}}
            @variant="typeahead"
          />
        </template>
      );
      assert
        .dom('.d-select__chip[data-value="held"] .d-select__chip-remove')
        .exists(
          "disabled describes additions, so the held chip still offers removal"
        );
      await click('.d-select__chip[data-value="held"] .d-select__chip-remove');
      assert.deepEqual(
        state.value,
        [],
        "removing the disabled held value succeeds"
      );
      assert.strictEqual(onChange.callCount, 1, "removal emits once");
      assert.dom(".d-select__chip").doesNotExist("the chip is removed");
    });

    for (const { gesture, disabled } of [
      { gesture: "click", disabled: false },
      { gesture: "control.select", disabled: false },
      { gesture: "control.select", disabled: true },
    ]) {
      test(`${gesture} ${disabled ? "refuses a query-disabled row and accepts" : "accepts a query-enabled row and refuses"} it after closing`, async function (assert) {
        const record = { id: "query", name: "Query row" };
        const options = [record];
        const state = trackedObject({ value: [] });
        const onChange = sinon.spy((value) => (state.value = value));
        let control;
        customize((spec) => {
          spec.config((_config, context) => {
            control = context.control;
          });
          spec.content((inputs, { filter }) =>
            inputs.map((option) =>
              option.with({
                disabled: filter === "query" ? disabled : !disabled,
              })
            )
          );
        });
        await render(
          <template>
            <DSelect
              @multiple={{true}}
              @onChange={{onChange}}
              @options={{options}}
              @value={{state.value}}
              @variant="typeahead"
            />
          </template>
        );
        await dSelect().search("query");
        if (disabled) {
          assert
            .dom('[role="option"][data-value="query"]')
            .hasAttribute(
              "aria-disabled",
              "true",
              "the query disables the row"
            );
        } else {
          assert
            .dom('[role="option"][data-value="query"]')
            .exists("the query lists the row")
            .doesNotHaveAttribute("aria-disabled", "the query enables the row");
        }

        if (gesture === "click") {
          await dSelect().select(record.id);
        } else {
          control.select(record);
          await settled();
        }

        assert.strictEqual(
          onChange.callCount,
          disabled ? 0 : 1,
          "picking follows the row's displayed disabled state"
        );
        assert.deepEqual(
          state.value,
          disabled ? [] : [record.id],
          "the caller holds exactly the pick permitted by the query"
        );
        if (disabled) {
          assert
            .dom(".d-select__chip")
            .doesNotExist("the refused pick adds no chip");
        } else {
          assert
            .dom('.d-select__chip[data-value="query"]')
            .exists("the accepted pick adds its chip");
        }

        control.deselect(record);
        await settled();
        await dSelect().close();
        onChange.resetHistory();
        assert.dom('[role="listbox"]').doesNotExist("the list is closed");
        assert
          .dom("input.d-select__input")
          .hasValue("", "closing resets the query");

        control.select(record);
        await settled();

        assert.strictEqual(
          onChange.callCount,
          disabled ? 1 : 0,
          "a closed pick follows the opposite at-rest disabled state"
        );
        assert.deepEqual(
          state.value,
          disabled ? [record.id] : [],
          "the old list cannot decide a pick after the query resets"
        );
        assert
          .dom('[role="listbox"]')
          .doesNotExist("the control pick stays closed");
      });
    }

    test("a closed control.select refuses a source option disabled after the empty-query list closes", async function (assert) {
      const record = { id: "changed", name: "Changed row" };
      const enabled = selectOption(record, { disabled: false });
      const state = trackedObject({ value: [], options: [enabled] });
      const onChange = sinon.spy((value) => (state.value = value));
      let control;
      customize((spec) =>
        spec.config((_config, context) => {
          control = context.control;
        })
      );
      await render(
        <template>
          <DSelect
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{state.options}}
            @value={{state.value}}
            @variant="typeahead"
          />
        </template>
      );
      await dSelect().open();
      assert
        .dom("input.d-select__input")
        .hasValue("", "the list is built for the empty query");
      assert
        .dom('[role="option"][data-value="changed"]')
        .exists("the empty query lists the source option")
        .doesNotHaveAttribute("aria-disabled", "the listed row is enabled");

      await dSelect().close();
      state.options = [enabled.with({ disabled: true })];
      await settled();
      assert.dom('[role="listbox"]').doesNotExist("the list stays closed");
      assert
        .dom("input.d-select__input")
        .hasValue("", "closing leaves the same empty query");

      control.select(record);
      await settled();

      assert.strictEqual(
        onChange.callCount,
        0,
        "the closed pick consults the newly disabled source option"
      );
      assert.deepEqual(state.value, [], "the parent value stays empty");
      assert
        .dom(".d-select__chip")
        .doesNotExist("the refused pick adds no chip");
      assert
        .dom('[role="listbox"]')
        .doesNotExist("the refused control pick keeps the list closed");
    });

    test("the displayed row follows the live query and accepts a click while its load is pending", async function (assert) {
      const record = { id: "query", name: "Query row" };
      const state = trackedObject({ value: [] });
      const onChange = sinon.spy((value) => (state.value = value));
      let release;
      const pending = new Promise((resolve) => {
        release = () => resolve([record]);
      });
      let pendingStarted = false;
      const load = (filter) => {
        if (filter === "qu") {
          pendingStarted = true;
          return pending;
        }
        return Promise.resolve([record]);
      };
      customize((spec) => {
        spec.content((inputs, { filter }) =>
          inputs.map((option) =>
            option.with({
              disabled: !filter,
              label: filter ? `Results for ${filter}` : "At rest",
            })
          )
        );
      });
      await render(
        <template>
          <DSelect
            @load={{load}}
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{state.value}}
            @variant="typeahead"
          />
        </template>
      );
      await dSelect().open();
      assert
        .dom('[role="option"][data-value="query"]')
        .hasAttribute("aria-disabled", "true", "the at-rest row is disabled");
      await dSelect().search("q");
      assert
        .dom('[role="option"][data-value="query"]')
        .hasAttribute("data-name", "Results for q", "q's results are displayed")
        .doesNotHaveAttribute("aria-disabled", "the query enables the row");

      const typing = fillIn("input.d-select__input", "qu");
      try {
        await waitUntil(() => pendingStarted);
        assert
          .dom("input.d-select__input")
          .hasValue("qu", "the live input has advanced to qu");
        assert
          .dom('[role="option"][data-value="query"]')
          .hasAttribute(
            "data-name",
            "Results for qu",
            "the retained row reflects the live query while qu is pending"
          )
          .doesNotHaveAttribute(
            "aria-disabled",
            "the displayed row stays enabled"
          );

        // The test helper would wait for the pending load before clicking.
        find('[role="option"][data-value="query"]').click();

        assert.strictEqual(
          onChange.callCount,
          1,
          "clicking the displayed enabled row emits one selection"
        );
        assert.deepEqual(
          state.value,
          [record.id],
          "the parent holds the selected value while qu is pending"
        );
        assert.deepEqual(
          onChange.firstCall?.args[1],
          [record],
          "the accepted selection supplies the record to the parent"
        );
      } finally {
        release();
        await typing;
      }
      assert
        .dom('.d-select__chip[data-value="query"]')
        .exists("the accepted displayed row adds its chip");
    });

    test("control.select uses the at-rest view after minChars unmounts the list without closing", async function (assert) {
      const a = { id: "a", name: "Apple" };
      const options = [a];
      const state = trackedObject({ value: [] });
      const onChange = sinon.spy((value) => (state.value = value));
      let control;
      customize((spec) => {
        spec.config((_config, context) => {
          control = context.control;
        });
        spec.content((inputs, { filter }) =>
          inputs.map((option) => option.with({ disabled: filter !== "ap" }))
        );
      });
      await render(
        <template>
          <DSelect
            @minChars={{2}}
            @multiple={{true}}
            @onChange={{onChange}}
            @options={{options}}
            @value={{state.value}}
            @variant="typeahead"
          />
        </template>
      );
      await dSelect().search("ap");
      assert
        .dom('[role="option"][data-value="a"]')
        .exists("the qualifying query lists A")
        .doesNotHaveAttribute("aria-disabled", "the query enables A");

      await fillIn("input.d-select__input", "");

      assert
        .dom("input.d-select__input")
        .hasValue("", "the query is cleared")
        .hasAttribute("aria-expanded", "true", "the menu remains open");
      assert.dom(".d-select__panel").exists("the panel remains mounted");
      assert
        .dom(".d-select__min-chars")
        .exists("the minimum query hint replaces the list");
      assert
        .dom('[role="listbox"]')
        .doesNotExist("clearing below minChars unmounts the listbox");

      control.select(a);
      await settled();

      assert.strictEqual(
        onChange.callCount,
        0,
        "the at-rest disabled state refuses A once its listbox unmounts"
      );
      assert.deepEqual(state.value, [], "the parent value remains empty");
      assert
        .dom(".d-select__chip")
        .doesNotExist("the refused pick adds no chip");
    });
  }
);
