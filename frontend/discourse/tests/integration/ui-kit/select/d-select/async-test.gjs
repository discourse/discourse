import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import {
  click,
  fillIn,
  find,
  findAll,
  render,
  rerender,
  resetOnerror,
  settled,
  setupOnerror,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import A11yLiveRegions from "discourse/components/a11y/live-regions";
import { forceMobile } from "discourse/lib/mobile";
import { disableClearA11yAnnouncementsInTests } from "discourse/services/a11y";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { settledAfterFrame } from "discourse/tests/helpers/qunit-helpers";
import dSelect, {
  settledWhileLoading,
} from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  EngineProbe,
  ITEMS,
  probedEngine,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import {
  normalMotion,
  slowMotion,
} from "discourse/tests/helpers/ui-kit/select/d-select-motion";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";

const resolveNone = () => Promise.resolve([]);

module("Integration | ui-kit | select | DSelect | async", function (hooks) {
  setupRenderingTest(hooks);

  hooks.afterEach(function () {
    resetOnerror();
  });

  test("synchronous resolvers supply the desktop typeahead label", async function (assert) {
    const resolveValue = (value) => ({ id: value, name: `Topic #${value}` });
    const resolveValues = (values) =>
      values.map((value) => ({ id: value, name: `Category #${value}` }));

    await render(
      <template>
        <DSelect
          class="sync-resolve-value"
          @options={{(array)}}
          @resolveValue={{resolveValue}}
          @value={{123}}
        />
        <DSelect
          class="sync-resolve-values"
          @options={{(array)}}
          @resolveValues={{resolveValues}}
          @value={{456}}
        />
      </template>
    );

    assert
      .dom(".sync-resolve-value [role='combobox']")
      .hasValue(
        "Topic #123",
        "the synchronously resolveValue label reaches the plain input"
      );
    assert
      .dom(".sync-resolve-values [role='combobox']")
      .hasValue(
        "Category #456",
        "the synchronously resolveValues label reaches the plain input"
      );
  });

  test("a held async value remains readable after the control remounts", async function (assert) {
    class RemountHost extends Component {
      @tracked mounted = true;
      value = "en";

      @action
      load() {
        return Promise.resolve([]);
      }

      @action
      resolveValue(value) {
        return { id: value, name: "English (US)" };
      }

      @action
      toggle() {
        this.mounted = !this.mounted;
      }

      <template>
        {{#if this.mounted}}
          <DSelect
            @load={{this.load}}
            @minChars={{3}}
            @resolveValue={{this.resolveValue}}
            @value={{this.value}}
          />
        {{/if}}
        <button class="toggle" type="button" {{on "click" this.toggle}}>
          Toggle
        </button>
      </template>
    }

    await render(<template><RemountHost /></template>);

    assert
      .dom("[role='combobox']")
      .hasValue("English (US)", "the initial held value resolves");

    await click(".toggle");
    await click(".toggle");

    assert
      .dom("[role='combobox']")
      .hasValue("English (US)", "the held value resolves after remounting");
  });

  test("a synchronous resolver's label follows a later @value change", async function (assert) {
    const resolveValue = (value) => ({ id: value, name: `Topic #${value}` });

    class SyncHost extends Component {
      @tracked value = 1;

      @action
      bump() {
        this.value = 2;
      }

      <template>
        <DSelect
          @options={{(array)}}
          @resolveValue={{resolveValue}}
          @value={{this.value}}
        />
        <button
          class="bump"
          type="button"
          {{on "click" this.bump}}
        >bump</button>
      </template>
    }

    await render(<template><SyncHost /></template>);
    assert
      .dom("[role='combobox']")
      .hasValue("Topic #1", "the initial synchronous label renders");

    await click(".bump");
    assert
      .dom("[role='combobox']")
      .hasValue(
        "Topic #2",
        "a value change re-resolves rather than showing the stale label"
      );
  });

  test("an unresolvable single value shows as unknown", async function (assert) {
    const resolveValue = () => Promise.reject(new Error("403"));

    await render(
      <template>
        <DSelect
          @options={{(array)}}
          @resolveValue={{resolveValue}}
          @value={{7}}
        />
      </template>
    );

    assert
      .dom("[role='combobox']")
      .hasValue(
        "Unknown item (7)",
        "the held value is shown as unknown rather than blanking"
      );
  });

  // With only @load a held value never resolves. It would read "Unknown item (N)" after a reload,
  // so this asserts.
  test("asserts when an async source has no way to resolve a held value", async function (assert) {
    let fired = false;
    setupOnerror((error) => {
      fired = true;
      assert.true(
        error.message.includes("@resolveValue"),
        "the assertion names the missing argument"
      );
    });

    const load = () => Promise.resolve([{ id: 1, name: "One" }]);

    await render(<template><DSelect @load={{load}} @value={{2}} /></template>);

    assert.true(fired, "the misconfiguration asserts during render");
  });

  // The assert must be silent wherever the consumer HAS supplied a way to resolve, including
  // the cases that merely look like the broken one. A false positive here is worse than no
  // assert at all: it throws on working code.
  test("does not assert when an identity mechanism is supplied", async function (assert) {
    let fired = false;
    setupOnerror(() => (fired = true));

    const load = () => Promise.resolve([{ id: 1, name: "One" }]);
    const resolveValue = (value) => ({ id: value, name: `Topic #${value}` });
    // Declared but still empty: the late-arrival pattern mid-flight, which must not be
    // mistaken for supplying nothing.
    const pendingValueItems = undefined;

    await render(
      <template>
        <DSelect
          class="with-resolver"
          @load={{load}}
          @resolveValue={{resolveValue}}
          @value={{2}}
        />
        <DSelect
          class="with-pending-value-items"
          @load={{load}}
          @value={{2}}
          @valueRecords={{pendingValueItems}}
        />
        {{! A client source resolves from its own list, so a missing id is data, not config. }}
        <DSelect class="client" @options={{ITEMS}} @value={{99}} />
      </template>
    );

    assert.false(fired, "no assertion fires when resolution is expressible");
    assert
      .dom(".with-resolver [role='combobox']")
      .hasValue("Topic #2", "the resolver still supplies the label");
  });

  test("asserts when a multi-select mounts holding values it cannot resolve", async function (assert) {
    let fired = false;
    setupOnerror((error) => {
      fired = true;
      assert.true(
        error.message.includes("@resolveValue"),
        "the assertion names the missing argument"
      );
    });

    const load = () => Promise.resolve([{ id: 1, name: "One" }]);

    await render(
      <template>
        <DSelect @load={{load}} @multiple={{true}} @value={{array 2}} />
      </template>
    );

    assert.true(fired, "the misconfiguration asserts during render");
  });

  // The broken configuration is only broken once a value is held at mount. Mounting empty and
  // picking from the list is the session where everything looks right, so it must stay quiet.
  test("does not assert when an async-only select mounts empty and a value is picked", async function (assert) {
    let error;
    setupOnerror((e) => (error = e));

    const load = () => Promise.resolve([{ id: 1, name: "One" }]);

    class PickHost extends Component {
      @tracked value = null;

      @action
      onChange(value) {
        this.value = value;
      }

      <template>
        <DSelect
          class="pick"
          @load={{load}}
          @onChange={{this.onChange}}
          @value={{this.value}}
        />
        <DSelect
          class="empty-multi"
          @load={{load}}
          @multiple={{true}}
          @value={{(array)}}
        />
      </template>
    }

    await render(<template><PickHost /></template>);

    assert.strictEqual(
      error?.message,
      undefined,
      "an empty mount does not assert"
    );

    await fillIn(".pick [role='combobox']", "One");
    await click("[role='option']");

    assert.strictEqual(
      error?.message,
      undefined,
      "a picked value does not assert"
    );
    assert
      .dom(".pick [role='combobox']")
      .hasValue("One", "the picked value resolves from the loaded rows");
  });

  test("a :skeleton block replaces each placeholder row of the first load", async function (assert) {
    let resolveLoad;
    const load = () => new Promise((resolve) => (resolveLoad = resolve));

    await render(
      <template>
        <DSelect @load={{load}}>
          <:skeleton><span class="custom-loading-row"></span></:skeleton>
        </DSelect>
      </template>
    );
    const typing = fillIn("[role='combobox']", "x");
    await waitFor(".d-select__skeleton");

    const rows = findAll(".d-select__skeleton");
    assert.true(rows.length > 0, "the first load shows placeholder rows");
    assert.strictEqual(
      findAll(".d-select__skeleton .custom-loading-row").length,
      rows.length,
      "every placeholder row renders the block"
    );
    assert
      .dom(".d-select__skeleton .d-skeleton")
      .doesNotExist("the default bar is replaced");

    resolveLoad([]);
    await typing;
  });

  test("multi renders resolved chips plus an unavailable chip for an id that cannot resolve", async function (assert) {
    const resolveValues = (values) =>
      Promise.resolve(
        values.filter((v) => v === 1).map((v) => ({ id: v, name: "One" }))
      );

    await render(
      <template>
        <DSelect
          @multiple={{true}}
          @options={{(array)}}
          @resolveValues={{resolveValues}}
          @value={{array 1 2}}
        />
      </template>
    );

    assert.dom(".d-select__chip").exists({ count: 2 }, "one chip per held id");
    assert
      .dom(".d-select__unresolved")
      .exists(
        { count: 1 },
        "the id that cannot resolve renders as unavailable"
      );
    assert
      .dom(".d-select__unresolved")
      .hasText(
        "Unknown item (2)",
        "the chip says what it is in visible text, keeping ids distinct"
      );
    assert
      .dom(".d-select__unresolved .d-icon")
      .doesNotExist("no icon stands in for the text");
    assert
      .dom(".d-select__unresolved")
      .doesNotHaveAttribute("title", "no tooltip repeats it");
    assert
      .dom(".d-select__unresolved .sr-only")
      .doesNotExist("no hidden text differs from what is shown");
  });

  test("an unresolved chip with a named fallback shows that name as-is", async function (assert) {
    const createUnresolvedRecord = (value) => ({
      id: value,
      name: "Deleted user",
    });

    await render(
      <template>
        <DSelect
          @createUnresolvedRecord={{createUnresolvedRecord}}
          @multiple={{true}}
          @options={{(array)}}
          @resolveValues={{resolveNone}}
          @value={{array 2}}
        />
      </template>
    );

    assert
      .dom(".d-select__unresolved")
      .hasText("Deleted user", "a named fallback already explains itself");
  });

  test("removing an unresolved chip announces it by its label", async function (assert) {
    disableClearA11yAnnouncementsInTests();

    class RemoveHost extends Component {
      @tracked value = [2];

      @action
      onChange(value) {
        this.value = value;
      }

      <template>
        <A11yLiveRegions />
        <DSelect
          @multiple={{true}}
          @onChange={{this.onChange}}
          @options={{(array)}}
          @resolveValues={{resolveNone}}
          @value={{this.value}}
        />
      </template>
    }

    await render(<template><RemoveHost /></template>);
    await click(".d-select__chip-remove");

    assert
      .dom("#a11y-announcements-polite")
      .hasText("Removed Unknown item (2)", "the announcement names it");
  });

  test("a single button trigger shows and names an unresolved value the same way", async function (assert) {
    await render(
      <template>
        <DSelect
          @options={{(array)}}
          @resolveValues={{resolveNone}}
          @value={{7}}
          @variant="button"
        />
      </template>
    );

    assert
      .dom(".d-select__trigger .d-select__unresolved")
      .hasText("Unknown item (7)", "the visible text");
    assert.true(
      find(".d-select__trigger")
        .getAttribute("aria-label")
        .endsWith("Unknown item (7)"),
      "the accessible name ends with the same text"
    );
  });

  test("@valueRecords seeds part of an async multi selection", async function (assert) {
    const resolvedValues = [];
    const valueRecords = { id: 1, name: "One" };
    const resolveValues = (values) => {
      resolvedValues.push(...values);
      return Promise.resolve(
        values.map((value) => ({ id: value, name: "Two" }))
      );
    };

    await render(
      <template>
        <DSelect
          @multiple={{true}}
          @options={{(array)}}
          @resolveValues={{resolveValues}}
          @value={{array 1 2}}
          @valueRecords={{valueRecords}}
        />
      </template>
    );

    assert
      .dom(".d-select__chip")
      .exists({ count: 2 }, "both selected values render as chips");
    assert.deepEqual(
      resolvedValues,
      [2],
      "only the value missing from @valueRecords is resolved"
    );
  });

  test("with motion on, chips dropped while the held labels load never come back to exit", async function (assert) {
    slowMotion();
    const pending = [];
    const releaseAll = () => pending.splice(0).forEach((release) => release());
    try {
      const resolveValues = (values) =>
        new Promise((resolve) =>
          pending.push(() =>
            resolve(values.map((id) => ({ id, name: `Item ${id}` })))
          )
        );
      const held = tracked([1, 2]);
      // Not awaited: the render settles only once the labels are released.
      const rendering = render(
        <template>
          <DSelect
            @multiple={{true}}
            @options={{(array)}}
            @resolveValues={{resolveValues}}
            @value={{held.value}}
          />
        </template>
      );
      await waitFor(".d-select__chip.--loading");
      releaseAll();
      await rendering;
      assert.dom(".d-select__chip").exists({ count: 2 }, "two chips are held");

      held.value = [3];
      await waitFor(".d-select__chip.--loading");
      assert
        .dom(".d-select__chip.--exiting")
        .doesNotExist("nothing exits beside the placeholders");

      releaseAll();
      await settled();
      assert.deepEqual(
        findAll(".d-select__chip").map(
          (chip) =>
            `${chip.dataset.name}${chip.classList.contains("--exiting") ? " (exiting)" : ""}`
        ),
        ["Item 3"],
        "only the newly held chip shows once the labels arrive"
      );
    } finally {
      // Settles anything still waiting, so a failure stays in this test.
      releaseAll();
      await settled();
      normalMotion();
    }
  });

  test("createUnresolvedRecord names the fallback in the plain input", async function (assert) {
    const resolveValue = () => Promise.reject(new Error("404"));
    const cases = [
      {
        name: "a custom builder",
        createUnresolvedRecord: (id) => ({ id, name: `Topic #${id}` }),
        expected: "Topic #123",
        message:
          "the named fallback reaches the plain input, with no generic suffix",
      },
      {
        name: "a throwing builder",
        createUnresolvedRecord: () => {
          throw new Error("builder failed");
        },
        expected: "Unknown item (123)",
        message: "the default fallback is used when the builder throws",
      },
    ];

    for (const { name, createUnresolvedRecord, expected, message } of cases) {
      await render(
        <template>
          <DSelect
            @createUnresolvedRecord={{createUnresolvedRecord}}
            @options={{(array)}}
            @resolveValue={{resolveValue}}
            @value={{123}}
          />
        </template>
      );

      assert.dom("[role='combobox']").hasValue(expected, `${name}: ${message}`);
    }
  });

  test("resolving a fallback label keeps the focused input mounted", async function (assert) {
    let resolveSelection;
    const selectionPromise = new Promise((resolve) => {
      resolveSelection = resolve;
    });
    const resolveValue = () => selectionPromise;

    const renderPromise = render(
      <template>
        <DSelect
          @options={{(array)}}
          @resolveValue={{resolveValue}}
          @value={{2}}
        />
      </template>
    );
    await waitFor("[role='combobox']");

    const input = find("[role='combobox']");
    input.focus();
    resolveSelection({ id: 2, name: "Banana" });
    await renderPromise;

    assert.strictEqual(
      find("[role='combobox']"),
      input,
      "the resolution updates the existing input"
    );
    assert.strictEqual(
      document.activeElement,
      input,
      "the input keeps focus while its label resolves"
    );
    assert
      .dom(input)
      .hasValue("Banana", "the resolved fallback becomes the input value");
    assert.strictEqual(
      input.selectionStart,
      input.selectionEnd,
      "a label arriving under an already-focused input is not auto-selected"
    );
  });

  test("an error can be retried without changing the query", async function (assert) {
    let requestCount = 0;
    let retryFilter;
    let resolveRetry;
    const retryPromise = new Promise((resolve) => {
      resolveRetry = resolve;
    });
    const load = (filter) => {
      requestCount++;

      if (requestCount === 1) {
        return Promise.reject(new Error("The first request failed"));
      }

      retryFilter = filter;
      return retryPromise;
    };

    await render(
      <template>
        <DSelect @load={{load}}>
          <:selection as |option|>
            {{~option.record.name~}}
          </:selection>
          <:option as |option|>
            {{~option.record.name~}}
          </:option>
        </DSelect>
      </template>
    );
    await fillIn("[role='combobox']", "ban");

    assert
      .dom(".d-select__error .d-icon-triangle-exclamation")
      .exists("the first request displays the muted async error state");
    assert
      .dom(".d-select__retry")
      .hasText("Retry", "the error offers a recovery action");

    const retryClick = click(".d-select__retry");
    await waitFor(".d-select__skeleton");
    assert
      .dom(".d-select__skeleton")
      .exists("retry transitions back through the loading state");
    resolveRetry(ITEMS.filter((item) => item.name === "Banana"));
    await retryClick;

    assert.dom(".d-select__error").doesNotExist("the error is cleared");
    assert.strictEqual(requestCount, 2, "retry makes one additional request");
    assert.strictEqual(retryFilter, "ban", "retry preserves the current query");
    assert
      .dom("[role='option']")
      .exists({ count: 1 }, "the successful retry displays its results")
      .hasText("Banana");
  });
});

module(
  "Integration | ui-kit | select | DSelect | held-value requests",
  function (hooks) {
    setupRenderingTest(hooks);

    test("removing the select aborts its held value's request", async function (assert) {
      for (const multiple of [false, true]) {
        const shown = tracked(true);
        const signals = [];
        const pending = [];
        const resolveValue = (id, { signal }) => {
          signals.push(signal);
          return new Promise((resolve) => {
            pending.push(resolve);
            signal.addEventListener("abort", () => resolve(null));
          });
        };
        const value = multiple ? [7] : 7;
        const options = [];

        const rendered = render(
          <template>
            {{#if shown.value}}
              <DSelect
                @multiple={{multiple}}
                @options={{options}}
                @resolveValue={{resolveValue}}
                @value={{value}}
              />
            {{/if}}
          </template>
        );
        await waitUntil(() => signals.length > 0);
        shown.value = false;

        await waitUntil(() => signals.every((signal) => signal.aborted), {
          timeout: 1000,
        }).catch(() => {});
        assert.true(
          signals.every((signal) => signal.aborted),
          `multiple: ${multiple}: no request outlives the select`
        );
        pending.forEach((resolve) => resolve(null));
        await rendered;
      }
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | error state",
  function (hooks) {
    setupRenderingTest(hooks);

    test("the default error state is a muted inline message, not the alert box", async function (assert) {
      const load = () => Promise.reject(new Error("boom"));
      await render(<template><DSelect @load={{load}} /></template>);
      await fillIn("[role='combobox']", "x");

      assert.dom(".d-select__error").exists();
      assert
        .dom(".d-select__error .d-icon-triangle-exclamation")
        .exists("the error shows a muted icon");
      assert
        .dom(".d-select__error [role='alert']")
        .doesNotExist("the heavy alert box is gone");
      assert
        .dom(".d-select__retry.btn-flat")
        .exists("the retry is a low-emphasis button");
    });

    test("@retryable={{false}} hides the retry button", async function (assert) {
      const load = () => Promise.reject(new Error("boom"));
      await render(
        <template><DSelect @load={{load}} @retryable={{false}} /></template>
      );
      await fillIn("[role='combobox']", "x");

      assert.dom(".d-select__error").exists("the error still renders");
      assert
        .dom(".d-select__retry")
        .doesNotExist("a non-retryable source hides the retry");
    });

    test("an :error block replaces the default and its retry action reloads", async function (assert) {
      let calls = 0;
      const load = () => {
        calls++;
        return calls === 1
          ? Promise.reject(new Error("boom"))
          : Promise.resolve([{ id: 1, name: "Apple" }]);
      };
      await render(
        <template>
          <DSelect @load={{load}}>
            <:error as |error retry|>
              <div class="custom-error">{{error.message}}</div>
              <button
                class="custom-retry"
                type="button"
                {{on "click" retry}}
              >go</button>
            </:error>
            <:option as |option|>
              {{~option.record.name~}}
            </:option>
          </DSelect>
        </template>
      );
      await fillIn("[role='combobox']", "x");

      assert
        .dom(".custom-error")
        .hasText("boom", "the :error block renders with the error");
      assert
        .dom(".d-select__error .d-icon-triangle-exclamation")
        .doesNotExist("the default body is replaced by the block");

      await click(".custom-retry");
      assert
        .dom("[role='option']")
        .exists({ count: 1 }, "the yielded retry action reloads the source");
    });

    // The block fills the alert container and never replaces it, so the failure is still announced.
    test("an :error block cannot drop the alert role", async function (assert) {
      const load = () => Promise.reject(new Error("boom"));

      await render(
        <template>
          <DSelect @load={{load}}>
            <:error>
              <span class="custom-error">Could not load</span>
            </:error>
          </DSelect>
        </template>
      );
      await fillIn("[role='combobox']", "x");

      assert
        .dom(".d-select__error[role='alert']")
        .exists("the component keeps the alert container around the block");
      assert
        .dom(".d-select__error .custom-error")
        .hasText("Could not load", "the block supplies the contents");
      assert
        .dom(".d-select__error .d-select__error-message")
        .doesNotExist("the default message gives way to the block");
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | :selectionLoading",
  function (hooks) {
    setupRenderingTest(hooks);

    let release;
    const resolveValue = (value) =>
      new Promise(
        (resolve) => (release = () => resolve({ id: value, name: "Banana" }))
      );
    const resolveValues = (values) =>
      new Promise(
        (resolve) =>
          (release = () =>
            resolve(values.map((id) => ({ id, name: "Banana" }))))
      );

    const releasePending = () => release?.();

    hooks.beforeEach(function () {
      release = undefined;
    });

    // One case per surface that shows a placeholder while a held value resolves.
    const cases = [
      {
        name: "the desktop typeahead",
        Host: <template>
          <DSelect
            @options={{(array)}}
            @resolveValue={{resolveValue}}
            @value={{2}}
          >
            <:selectionLoading><span
                class="custom-selection-loading"
              ></span></:selectionLoading>
          </DSelect>
        </template>,
      },
      {
        name: "the desktop typeahead with a :selection block",
        Host: <template>
          <DSelect
            @options={{(array)}}
            @resolveValue={{resolveValue}}
            @value={{2}}
          >
            <:selection as |option|>
              {{~option.record.name~}}
            </:selection>
            <:selectionLoading><span
                class="custom-selection-loading"
              ></span></:selectionLoading>
          </DSelect>
        </template>,
      },
      {
        name: "the mobile typeahead",
        mobile: true,
        Host: <template>
          <DSelect
            @options={{(array)}}
            @resolveValue={{resolveValue}}
            @value={{2}}
          >
            <:selectionLoading><span
                class="custom-selection-loading"
              ></span></:selectionLoading>
          </DSelect>
        </template>,
      },
      {
        name: "the button trigger",
        Host: <template>
          <DSelect
            @options={{(array)}}
            @resolveValue={{resolveValue}}
            @value={{2}}
            @variant="button"
          >
            <:selectionLoading><span
                class="custom-selection-loading"
              ></span></:selectionLoading>
          </DSelect>
        </template>,
      },
      {
        name: "a chip",
        Host: <template>
          <DSelect
            @multiple={{true}}
            @options={{(array)}}
            @resolveValues={{resolveValues}}
            @value={{array 2}}
          >
            <:selectionLoading><span
                class="custom-selection-loading"
              ></span></:selectionLoading>
          </DSelect>
        </template>,
      },
    ];

    async function assertSelectionLoading(assert, { name, Host }) {
      release = undefined;
      const rendering = render(<template><Host /></template>);
      try {
        await waitFor(".custom-selection-loading");

        assert
          .dom(".custom-selection-loading")
          .exists(`${name}: the block renders while the value resolves`);
        assert
          .dom(".d-select__trigger .d-skeleton")
          .doesNotExist(`${name}: the default bar is replaced`);
      } finally {
        // Settle the render even when an assertion above throws, so a failure stays in
        // this test instead of leaving a pending render to break the ones after it.
        releasePending();
        await rendering;
      }

      assert
        .dom(".custom-selection-loading")
        .doesNotExist(`${name}: the block goes once the value resolves`);
    }

    test("a :selectionLoading block replaces the placeholder on desktop surfaces", async function (assert) {
      for (const surface of cases.filter(({ mobile }) => !mobile)) {
        await assertSelectionLoading(assert, surface);
      }
    });

    test("a :selectionLoading block replaces the placeholder in the mobile typeahead", async function (assert) {
      forceMobile();

      for (const surface of cases.filter(({ mobile }) => mobile)) {
        await assertSelectionLoading(assert, surface);
      }
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | :unresolved",
  function (hooks) {
    setupRenderingTest(hooks);

    // Every surface that renders a held item, each with a `:selection` block, so the tests show
    // that an unresolved item never reaches `:selection`.
    const surfaces = [
      {
        name: "a chip",
        Plain: <template>
          <DSelect
            @multiple={{true}}
            @options={{(array)}}
            @resolveValues={{resolveNone}}
            @value={{array 2}}
          >
            <:selection as |option|><span class="custom-selection">
                {{~option.record.name~}}
              </span></:selection>
          </DSelect>
        </template>,
        Custom: <template>
          <DSelect
            @multiple={{true}}
            @options={{(array)}}
            @resolveValues={{resolveNone}}
            @value={{array 2}}
          >
            <:selection as |option|><span class="custom-selection">
                {{~option.record.name~}}
              </span></:selection>
            <:unresolved as |option|><span class="custom-unresolved">Missing
                {{option.record.id~}}
              </span></:unresolved>
          </DSelect>
        </template>,
      },
      {
        name: "the button trigger",
        Plain: <template>
          <DSelect
            @options={{(array)}}
            @resolveValues={{resolveNone}}
            @value={{2}}
            @variant="button"
          >
            <:selection as |option|><span class="custom-selection">
                {{~option.record.name~}}
              </span></:selection>
          </DSelect>
        </template>,
        Custom: <template>
          <DSelect
            @options={{(array)}}
            @resolveValues={{resolveNone}}
            @value={{2}}
            @variant="button"
          >
            <:selection as |option|><span class="custom-selection">
                {{~option.record.name~}}
              </span></:selection>
            <:unresolved as |option|><span class="custom-unresolved">Missing
                {{option.record.id~}}
              </span></:unresolved>
          </DSelect>
        </template>,
      },
      {
        name: "the desktop typeahead",
        Plain: <template>
          <DSelect
            @options={{(array)}}
            @resolveValues={{resolveNone}}
            @value={{2}}
          >
            <:selection as |option|><span class="custom-selection">
                {{~option.record.name~}}
              </span></:selection>
          </DSelect>
        </template>,
        Custom: <template>
          <DSelect
            @options={{(array)}}
            @resolveValues={{resolveNone}}
            @value={{2}}
          >
            <:selection as |option|><span class="custom-selection">
                {{~option.record.name~}}
              </span></:selection>
            <:unresolved as |option|><span class="custom-unresolved">Missing
                {{option.record.id~}}
              </span></:unresolved>
          </DSelect>
        </template>,
      },
      {
        name: "the mobile typeahead",
        mobile: true,
        Plain: <template>
          <DSelect
            @options={{(array)}}
            @resolveValues={{resolveNone}}
            @value={{2}}
          >
            <:selection as |option|><span class="custom-selection">
                {{~option.record.name~}}
              </span></:selection>
          </DSelect>
        </template>,
        Custom: <template>
          <DSelect
            @options={{(array)}}
            @resolveValues={{resolveNone}}
            @value={{2}}
          >
            <:selection as |option|><span class="custom-selection">
                {{~option.record.name~}}
              </span></:selection>
            <:unresolved as |option|><span class="custom-unresolved">Missing
                {{option.record.id~}}
              </span></:unresolved>
          </DSelect>
        </template>,
      },
    ];

    for (const mobile of [false, true]) {
      const host = mobile ? "the mobile surface" : "desktop surfaces";
      const group = surfaces.filter((surface) => !!surface.mobile === mobile);

      test(`without :unresolved, ${host} show the built-in label, not :selection`, async function (assert) {
        if (mobile) {
          forceMobile();
        }

        for (const { name, Plain } of group) {
          await render(<template><Plain /></template>);

          assert
            .dom(".custom-selection")
            .doesNotExist(
              `${name}: :selection never receives an unresolved item`
            );
          assert
            .dom(".d-select__unresolved")
            .hasText("Unknown item (2)", `${name}: the built-in label is used`);
        }
      });

      test(`with :unresolved, ${host} render that block`, async function (assert) {
        if (mobile) {
          forceMobile();
        }

        for (const { name, Custom } of group) {
          await render(<template><Custom /></template>);

          assert
            .dom(".custom-unresolved")
            .hasText(
              "Missing 2",
              `${name}: the block receives the unresolved item`
            );
          assert
            .dom(".custom-selection")
            .doesNotExist(
              `${name}: :selection never receives an unresolved item`
            );
        }
      });
    }
  }
);

module(
  "Integration | ui-kit | select | DSelect | pending update on mobile",
  function (hooks) {
    setupRenderingTest(hooks);

    test("an empty mobile select shows pending selection feedback", async function (assert) {
      forceMobile();

      for (const multiple of [false, true]) {
        const name = multiple ? "multi" : "single";
        let release;
        const gate = new Promise((resolve) => (release = resolve));
        const items = [
          selectOption(
            { id: "suggest", name: "Suggest" },
            {
              onSelect(_record, control) {
                control.close();
                control.update(async () => {
                  await gate;
                });
              },
            }
          ),
        ];
        await render(
          <template>
            <DSelect
              @multiple={{multiple}}
              @options={{items}}
              @texts={{hash placeholder="Pick a value"}}
            />
          </template>
        );
        await click(".d-select__trigger");
        const clicking = click(".d-select__option");
        try {
          await waitFor(".d-select__pending-icon", { timeout: 2000 });
          assert
            .dom(".d-select__trigger .d-skeleton")
            .exists(`${name}: an empty selection still has a loading slot`);
          assert
            .dom(".d-select__trigger")
            .hasAttribute(
              "aria-busy",
              "true",
              `${name}: the mobile trigger is busy`
            );
          assert
            .dom(".d-select__placeholder")
            .doesNotExist(`${name}: the placeholder is replaced`);
        } finally {
          release();
          await clicking;
        }
        assert
          .dom(".d-select__trigger")
          .doesNotHaveAttribute(
            "aria-busy",
            `${name}: the mobile trigger finishes loading`
          );
      }
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | async loading inputs",
  function (hooks) {
    setupRenderingTest(hooks);

    /** Dispatches without waiting for an unresolved source's test waiter. */
    function press(key, selector = "[role='combobox']") {
      find(selector).dispatchEvent(
        new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true })
      );
    }

    test("own key counts and nested identity determine reloads", async function (assert) {
      const inherited = { ignored: 1 };
      const reference = {};
      const context = tracked(
        Object.assign(Object.create(inherited), { reference })
      );
      const calls = [];
      const load = (_filter, opts) => {
        calls.push(opts.context);
        return ITEMS;
      };

      await render(
        <template>
          <DSelect @load={{load}} @loadContext={{context.value}} />
        </template>
      );
      await click("[role='combobox']");
      const initial = calls.length;

      context.value = { reference };
      await settled();
      assert.strictEqual(calls.length, initial, "inherited keys are ignored");

      context.value = { reference, extra: undefined };
      await settled();
      assert.strictEqual(
        calls.length,
        initial + 1,
        "an added undefined key counts"
      );

      context.value = { reference };
      await settled();
      assert.strictEqual(
        calls.length,
        initial + 2,
        "removing that key counts too"
      );

      context.value = { reference: {} };
      await settled();
      assert.strictEqual(
        calls.length,
        initial + 3,
        "nested objects compare by identity"
      );
    });

    test("an equal array re-derived after a pick neither reloads nor moves the list", async function (assert) {
      const held = tracked([]);
      const exclude = tracked([1000]);
      let loads = 0;
      const load = () => {
        loads++;
        return Array.from({ length: 60 }, (_, id) => ({
          id,
          name: `Row ${id}`,
        }));
      };
      // Call sites derive the excluded ids afresh on every render, so each pick hands the
      // select a new array with the same contents.
      const onChange = (value) => {
        held.value = value;
        exclude.value = [1000];
      };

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
            @load={{load}}
            @loadContext={{hash exclude=exclude.value}}
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{held.value}}
          />
        </template>
      );
      await click("[role='combobox']");
      const initial = loads;
      const viewport = find(".d-virtual-list");
      viewport.scrollTop = 400;
      await settled();
      const top = viewport.scrollTop;
      assert.true(top > 0, "the list was scrolled");

      const visible = findAll("[role='option']").find((option) => {
        const box = option.getBoundingClientRect();
        const frame = viewport.getBoundingClientRect();
        return box.top >= frame.top && box.bottom <= frame.bottom;
      });
      await click(visible);

      assert.strictEqual(held.value.length, 1, "the pick was kept");
      assert.strictEqual(loads, initial, "the equal array did not reload");
      assert.strictEqual(
        find(".d-virtual-list").scrollTop,
        top,
        "the list keeps its scroll position"
      );
    });

    test("arrays in the context compare by their elements", async function (assert) {
      const nested = [1];
      const context = tracked({ ids: [1, 2], nested: [nested] });
      let loads = 0;
      const load = () => {
        loads++;
        return ITEMS;
      };

      await render(
        <template>
          <DSelect @load={{load}} @loadContext={{context.value}} />
        </template>
      );
      await click("[role='combobox']");
      const initial = loads;

      context.value = { ids: [1, 2], nested: [nested] };
      await settled();
      assert.strictEqual(loads, initial, "equal elements do not reload");

      context.value = { ids: [1, 3], nested: [nested] };
      await settled();
      assert.strictEqual(
        loads,
        initial + 1,
        "a changed element of the same length reloads"
      );

      context.value = { ids: [1, 3], nested: [[1]] };
      await settled();
      assert.strictEqual(
        loads,
        initial + 2,
        "elements compare by identity, one level deep"
      );
    });

    test("an array changed in place reloads, and never changes a context already given to the loader", async function (assert) {
      const ids = [1, 2];
      const context = tracked({ ids });
      const given = [];
      let loads = 0;
      const load = (filter, opts) => {
        loads++;
        given.push(opts.context);
        return ITEMS;
      };

      await render(
        <template>
          <DSelect @load={{load}} @loadContext={{context.value}} />
        </template>
      );
      await click("[role='combobox']");
      const initial = loads;
      press("Escape");
      await settled();

      ids[1] = 3;
      await click("[role='combobox']");
      assert.strictEqual(
        loads,
        initial + 1,
        "the next open notices an element changed under the same reference"
      );
      // A later page of the earlier query asks with that context, so it must keep its elements.
      assert.deepEqual(
        given[0].ids,
        [1, 2],
        "the earlier context keeps the elements it was loaded with"
      );

      press("Escape");
      await settled();
      ids[1] = 4;
      context.value = { ids: [1, 4] };
      await settled();
      await click("[role='combobox']");
      assert.strictEqual(
        loads,
        initial + 2,
        "an in-place change still counts when an equal array replaces it"
      );
    });

    test("a tracked array changed in place reloads an open list", async function (assert) {
      const ids = trackedArray([1, 2]);
      const context = { ids };
      let loads = 0;
      const load = () => {
        loads++;
        return ITEMS;
      };

      await render(
        <template><DSelect @load={{load}} @loadContext={{context}} /></template>
      );
      await click("[role='combobox']");
      const initial = loads;

      ids.push(3);
      await settled();
      assert.strictEqual(
        loads,
        initial + 1,
        "the open list queries again with the new element"
      );
    });

    test("every page uses the first request's context snapshot", async function (assert) {
      const context = { categoryId: 1 };
      const requests = [];
      const load = (_filter, opts) => {
        requests.push(opts.context);
        return {
          options: Array.from({ length: 50 }, (_, i) => ({
            id: (opts.offset ?? 0) + i,
            name: `Row ${(opts.offset ?? 0) + i}`,
          })),
          total: 150,
        };
      };
      await render(
        <template>
          <EngineProbe @load={{load}} @loadContext={{context}} />
        </template>
      );
      await click("[role='combobox']");
      const snapshot = requests[0];
      context.categoryId = 2;
      probedEngine().revealMore();
      await settled();
      assert.true(requests.length > 1, "another page was requested");
      assert.true(
        requests.every(
          (request) => request === snapshot && request.categoryId === 1
        ),
        "all pages share the original snapshot, despite mutation of the caller's object"
      );

      press("Escape");
      await settled();
      await click("[role='combobox']");
      assert.strictEqual(
        requests.at(-1).categoryId,
        2,
        "the next open notices mutation"
      );
      assert.notStrictEqual(
        requests.at(-1),
        snapshot,
        "the new query owns a new snapshot"
      );
    });

    test("while a new query loads, the earlier rows stay as they were", async function (assert) {
      const answers = {};
      const load = (filter) =>
        new Promise((resolve) => (answers[filter] = resolve));
      const names = () =>
        findAll("[role='option']").map((option) => option.textContent.trim());
      await render(
        <template><DSelect @debounce={{false}} @load={{load}} /></template>
      );
      const opening = click("[role='combobox']");
      await waitUntil(() => answers[""]);
      answers[""]([
        { id: 1, name: "Apple" },
        { id: 2, name: "Banana" },
        { id: 3, name: "Blueberry" },
      ]);
      await opening;

      const typing = fillIn("[role='combobox']", "b");
      await waitUntil(() => answers.b);
      await rerender();
      assert.deepEqual(
        names(),
        ["Apple", "Banana", "Blueberry"],
        "the earlier rows stay until the answer arrives"
      );
      answers.b([{ id: 4, name: "Bilberry" }]);
      await typing;
      assert.deepEqual(names(), ["Bilberry"], "the answer replaces them");
    });

    test("a promise after a synchronous answer keeps the earlier rows until the loading delay, and a skeleton that shows stays its minimum time", async function (assert) {
      const answers = {};
      const load = (filter) =>
        filter
          ? new Promise((resolve) => (answers[filter] = resolve))
          : [
              { id: 1, name: "Apple" },
              { id: 2, name: "Banana" },
            ];
      const names = () =>
        findAll("[role='option']").map((option) => option.textContent.trim());
      await render(<template><DSelect @load={{load}} /></template>);
      await click("[role='combobox']");
      assert.deepEqual(names(), ["Apple", "Banana"]);

      // These searches don't settle: the skeleton shows only while an answer is pending.
      const typed = dSelect().search("b", { settle: false });
      assert.true(Boolean(answers.b), "the query is asked at once");
      await typed;
      assert.deepEqual(
        names(),
        ["Apple", "Banana"],
        "the earlier rows stay in the keystroke's render"
      );
      await waitUntil(() => find(".d-select__skeleton"));
      assert.deepEqual(
        names(),
        [],
        "the skeleton replaces them once the loading delay passes"
      );

      await dSelect().search("bi", { settle: false });
      assert.deepEqual(
        names(),
        [],
        "typing on before an answer doesn't bring the earlier rows back"
      );
      await waitUntil(() => answers.bi);
      answers.bi([{ id: 3, name: "Bilberry" }]);
      await rerender();
      assert.deepEqual(
        names(),
        [],
        "an answer that lands right after the skeleton shows waits out its minimum time"
      );
      assert.dom(".d-select__skeleton").exists("the skeleton stays meanwhile");
      await settled();
      assert.deepEqual(names(), ["Bilberry"], "the answer replaces it");

      const fast = dSelect().search("bil", { settle: false });
      await waitUntil(() => answers.bil);
      answers.bil([{ id: 4, name: "Bilberry jam" }]);
      await fast;
      await rerender();
      assert.deepEqual(
        names(),
        ["Bilberry jam"],
        "an answer before the skeleton shows lands at once"
      );
      assert.dom(".d-select__skeleton").doesNotExist();
    });

    test("a first page that lands right after its skeleton paints waits out the skeleton's minimum time", async function (assert) {
      let resolveLoad;
      const load = () => new Promise((resolve) => (resolveLoad = resolve));
      await render(<template><DSelect @load={{load}} /></template>);

      const opening = click("[role='combobox']");
      await waitFor(".d-select__skeleton");
      await settledWhileLoading();
      resolveLoad([{ id: 1, name: "Apple" }]);
      await rerender();
      assert
        .dom(".d-select__skeleton")
        .exists("the skeleton that fills the list stays for its minimum time");
      assert.dom("[role='option']").doesNotExist();

      await opening;
      assert.dom("[role='option']").exists({ count: 1 }, "then the page lands");
    });

    test("after a search that found nothing, the next keystroke shows the skeleton at once, and it stays its minimum time", async function (assert) {
      const answers = {};
      const load = (filter) =>
        new Promise((resolve) => (answers[filter] = resolve));
      await render(<template><DSelect @load={{load}} /></template>);
      const opening = click("[role='combobox']");
      await waitUntil(() => answers[""]);
      answers[""]([{ id: 1, name: "Apple" }]);
      await opening;

      const searching = dSelect().search("zz", { settle: false });
      await waitUntil(() => answers.zz);
      answers.zz([]);
      await searching;
      await settled();
      assert.dom(".d-select__empty").exists("the search found nothing");

      const typed = dSelect().search("zzz", { settle: false });
      await typed;
      assert
        .dom(".d-select__skeleton")
        .exists(
          "the skeleton shows in the keystroke's render, so the message never answers the new search"
        );
      assert.dom(".d-select__empty").doesNotExist();

      await waitUntil(() => answers.zzz);
      await settledWhileLoading();
      answers.zzz([{ id: 2, name: "Zzz" }]);
      await rerender();
      assert
        .dom(".d-select__skeleton")
        .exists("an answer right after it waits out its minimum time");

      await settled();
      assert
        .dom("[role='option']")
        .exists({ count: 1 }, "then the answer lands");
    });

    test("an immediate reload's skeleton shows at once and stays its minimum time", async function (assert) {
      let answer = [{ id: 1, name: "Apple" }];
      let resolveReload;
      const load = () =>
        answer ?? new Promise((resolve) => (resolveReload = resolve));
      await render(<template><EngineProbe @load={{load}} /></template>);
      await click("[role='combobox']");
      assert.dom("[role='option']").exists({ count: 1 });

      answer = null;
      probedEngine().control.reload({ immediate: true });
      await waitFor(".d-select__skeleton");
      assert
        .dom("[role='option']")
        .doesNotExist("the skeleton replaces the rows without the delay");
      await settledWhileLoading();
      await waitUntil(() => resolveReload);
      resolveReload([{ id: 2, name: "Banana" }]);
      await rerender();
      assert
        .dom(".d-select__skeleton")
        .exists("the answer waits out the skeleton's minimum time");

      await settled();
      assert.dom("[role='option']").hasText("Banana", "then the answer lands");
    });

    test("retained rows hold keyboard activation before the skeleton", async function (assert) {
      let resolve;
      let requested = false;
      let activeId;
      const pending = new Promise((r) => (resolve = r));
      const changes = [];
      const load = (filter) => {
        if (filter) {
          // Run before the shortened feedback timer replaces the retained rows in tests.
          press("ArrowDown");
          activeId = find("[role='combobox']").getAttribute(
            "aria-activedescendant"
          );
          press("Enter");
          requested = true;
          return pending;
        }
        return ITEMS;
      };
      const onChange = (value) => changes.push(value);
      await render(
        <template>
          <DSelect @debounce={{false}} @load={{load}} @onChange={{onChange}} />
        </template>
      );
      await click("[role='combobox']");
      const typing = fillIn("[role='combobox']", "ba");
      try {
        await waitUntil(() => requested);
        assert.true(
          Boolean(activeId),
          "the pending query's Enter targeted a retained active row"
        );
        assert.deepEqual(changes, [], "the retained active row cannot emit");
      } finally {
        resolve([{ id: 99, name: "Bacon" }]);
        await typing;
      }
      await triggerKeyEvent("[role='combobox']", "keydown", "Enter");
      assert.deepEqual(
        changes,
        [99],
        "settled results are activated only by a fresh Enter"
      );
    });

    test("repeated skeleton Enter is delivered again in the mobile modal", async function (assert) {
      forceMobile();
      disableClearA11yAnnouncementsInTests();
      let resolve;
      const pending = new Promise((r) => (resolve = r));
      const load = () => pending;
      const a11y = this.owner.lookup("service:a11y");
      const reports = () =>
        a11y.announcementHistory.filter((record) =>
          record.text.includes("Still loading")
        );
      await render(
        <template><A11yLiveRegions /><DSelect @load={{load}} /></template>
      );
      const opening = click(".d-select__trigger");
      try {
        await waitUntil(() => find(".d-select__panel input"));
        press("Enter", ".d-select__panel input");
        // The region shows a message a run-loop turn after the write is recorded.
        await waitUntil(
          () =>
            reports().length === 1 &&
            find("#a11y-announcements-polite").textContent.includes(
              "Still loading"
            )
        );
        assert.dom("#a11y-announcements-polite").includesText("Still loading");
        press("Enter", ".d-select__panel input");
        await waitUntil(
          () =>
            reports().length === 2 &&
            a11y.politeMessage?.includes("Still loading")
        );
        assert.strictEqual(
          reports().length,
          2,
          "both presses reached the polite region"
        );
      } finally {
        resolve(ITEMS);
        await opening;
      }
    });

    test("Enter during reveal still activates an existing row", async function (assert) {
      let resolve;
      let requested = false;
      const pending = new Promise((r) => (resolve = r));
      const changes = [];
      const load = (_filter, { offset = 0 }) => {
        if (offset) {
          requested = true;
          return pending;
        }
        return {
          options: Array.from({ length: 50 }, (_, id) => ({
            id,
            name: `Row ${id}`,
          })),
          total: 100,
        };
      };
      const onChange = (value) => changes.push(value);
      await render(
        <template>
          <EngineProbe @load={{load}} @onChange={{onChange}} />
        </template>
      );
      await click("[role='combobox']");
      await triggerKeyEvent("[role='combobox']", "keydown", "ArrowDown");
      const active = Number(find("[role='option'].--active").dataset.value);
      probedEngine().revealMore();
      try {
        await waitUntil(() => requested);
        press("Enter");
        assert.deepEqual(
          changes,
          [active],
          "a reveal does not hold the visible row"
        );
      } finally {
        resolve({ options: [], hasMore: false });
        await settled();
      }
    });

    test("Enter with no active row during a reveal says nothing about loading", async function (assert) {
      const announce = sinon.stub(
        this.owner.lookup("service:a11y"),
        "announce"
      );
      let resolve;
      let requested = false;
      const pending = new Promise((r) => (resolve = r));
      const load = (_filter, { offset = 0 }) => {
        if (offset) {
          requested = true;
          return pending;
        }
        return {
          options: Array.from({ length: 50 }, (_, id) => ({
            id,
            name: `Row ${id}`,
          })),
          total: 100,
        };
      };
      await render(
        <template><EngineProbe @load={{load}} @variant="button" /></template>
      );
      await click(".d-select__trigger");
      assert
        .dom(".d-select__panel .d-select__filter")
        .doesNotHaveAttribute("aria-activedescendant", "no row is active");
      probedEngine().revealMore();
      try {
        await waitUntil(() => requested);
        press("Enter", ".d-select__panel .d-select__filter");
        assert.false(
          announce.calledWithMatch("Still loading"),
          "the rows on screen stay correct while more load, so Enter is not held"
        );
      } finally {
        resolve({ options: [], hasMore: false });
        await settled();
      }
    });

    test("a context reload announces even an unchanged result count", async function (assert) {
      const announce = sinon.stub(
        this.owner.lookup("service:a11y"),
        "announce"
      );
      const context = tracked({ categoryId: 1 });
      const load = () => ITEMS;
      const counts = () =>
        announce.args.filter(([text]) => text === "3 results");
      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadContext={{context.value}}
            @variant="button"
          />
        </template>
      );
      await click(".d-select__trigger");
      assert.strictEqual(
        counts().length,
        1,
        "opening announces the initial count"
      );
      context.value = { categoryId: 2 };
      await settled();
      assert.strictEqual(
        counts().length,
        2,
        "a new context is news even with the same count"
      );
    });

    test("a count waiting to be spoken gives way to a query that started loading", async function (assert) {
      const loads = [];
      const load = (filter) =>
        new Promise((resolve) => loads.push({ filter, resolve }));
      const latest = (filter) => loads.findLast((l) => l.filter === filter);
      const announce = sinon.spy(this.owner.lookup("service:a11y"), "announce");
      await render(
        <template>
          <DSelect @debounce={{false}} @load={{load}} @variant="button" />
        </template>
      );
      const opening = click(".d-select__trigger");
      await waitUntil(() => latest(""));
      latest("").resolve(ITEMS);
      await opening;

      // These searches don't settle: each load answers only when the test resolves it.
      await dSelect().search("a", { settle: false });
      await waitUntil(() => latest("a"));
      latest("a").resolve([ITEMS[0]]);
      await rerender();
      announce.resetHistory();
      await dSelect().search("ab", { settle: false });
      await waitUntil(() => latest("ab"));
      try {
        await new Promise((resolve) => setTimeout(resolve, 100));
        assert.false(
          announce.calledWithMatch(sinon.match(/result/)),
          "the rows on screen no longer answer the question being asked"
        );
      } finally {
        latest("ab").resolve([]);
        await settled();
      }
    });

    test("below minChars keeps the typing hint instead of announcing loading", async function (assert) {
      const announce = sinon.stub(
        this.owner.lookup("service:a11y"),
        "announce"
      );
      let resolve;
      let requested = false;
      const pending = new Promise((r) => (resolve = r));
      const load = () => {
        requested = true;
        return pending;
      };
      await render(
        <template><DSelect @load={{load}} @minChars={{2}} /></template>
      );
      await click("[role='combobox']");
      const typing = fillIn("[role='combobox']", "ab");
      let clearing;
      try {
        await waitUntil(() => requested);
        clearing = fillIn("[role='combobox']", "a");
        await waitUntil(() => find(".d-select__min-chars"));
        press("Enter");
        assert.false(
          announce.calledWithMatch("Still loading"),
          "below the threshold stays silent about loading"
        );
      } finally {
        resolve(ITEMS);
        await typing;
        await clearing;
      }
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | loadingStatus",
  function (hooks) {
    setupRenderingTest(hooks);

    test("the loading status captions the skeleton with a spinner and is spoken once", async function (assert) {
      let resolveLoad;
      const load = () => new Promise((resolve) => (resolveLoad = resolve));
      const announce = sinon.spy(this.owner.lookup("service:a11y"), "announce");

      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadingStatus={{true}}
            @skeletonCount={{3}}
            @texts={{hash loadingLabel="Generating suggestions"}}
          />
        </template>
      );
      const typing = fillIn("[role='combobox']", "x");
      await waitFor(".d-select__skeleton");

      assert
        .dom(".d-select__loading-status")
        .doesNotHaveAttribute(
          "role",
          "a live region mounted with its text speaks unreliably"
        )
        .hasText("Generating suggestions");
      assert.strictEqual(
        announce.withArgs("Generating suggestions").callCount,
        1,
        "the announcer speaks the caption instead"
      );
      assert
        .dom(".d-select__loading-status .d-select__pending-icon")
        .exists("the caption carries the loading spinner");
      assert.strictEqual(
        findAll(".d-select__skeleton").length,
        3,
        "the skeleton keeps its own rows below the caption"
      );

      resolveLoad([]);
      await typing;
      assert
        .dom(".d-select__loading-status")
        .doesNotExist("the caption leaves with the skeleton");
    });

    test("the loading status takes a skeleton row's place, and the list area keeps its height", async function (assert) {
      const rows = [
        { id: 1, name: "One" },
        { id: 2, name: "Two" },
        { id: 3, name: "Three" },
        { id: 4, name: "Four" },
      ];
      let resolveLoad;
      const load = (filter) =>
        filter
          ? new Promise((resolve) => (resolveLoad = resolve))
          : Promise.resolve(rows);

      await render(
        <template>
          <DSelect
            @load={{load}}
            @loadingStatus={{true}}
            @texts={{hash loadingLabel="Generating suggestions"}}
          />
        </template>
      );
      await click("[role='combobox']");
      await waitFor("[role='option']");
      await settledAfterFrame();
      const before = find(".d-select__panel > .d-virtual-list").offsetHeight;

      const typing = fillIn("[role='combobox']", "x");
      await waitFor(".d-select__skeleton");

      assert.strictEqual(
        findAll(".d-select__skeleton").length,
        3,
        "the caption stands in for one of the four rows"
      );
      const during = find(".d-select__listbox.--loading").offsetHeight;
      assert.true(
        Math.abs(during - before) <= 1,
        `the list area keeps its height (${before}px before, ${during}px while loading)`
      );

      resolveLoad([]);
      await typing;
    });

    test("the loading status line is off by default", async function (assert) {
      let resolveLoad;
      const load = () => new Promise((resolve) => (resolveLoad = resolve));

      await render(<template><DSelect @load={{load}} /></template>);
      const typing = fillIn("[role='combobox']", "x");
      await waitFor(".d-select__skeleton");

      assert.dom(".d-select__loading-status").doesNotExist();

      resolveLoad([]);
      await typing;
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | a page in flight",
  function (hooks) {
    setupRenderingTest(hooks);

    async function openWhilePending(assert, name, change) {
      const kindContext = tracked({ step: 1 });
      const placeholder = tracked("First");
      const releases = [];
      const load = () =>
        new Promise((resolve) =>
          releases.push(() => resolve([{ id: 1, name: "One" }]))
        );

      await render(
        <template>
          <DSelect
            @kind="probe"
            @kindContext={{kindContext.value}}
            @load={{load}}
            @texts={{hash placeholder=placeholder.value}}
          />
        </template>
      );
      const opening = click("[role='combobox']");
      await waitUntil(() => releases.length > 0);
      change({ kindContext, placeholder });
      await rerender();
      releases.forEach((release) => release());
      await opening;
      await waitFor("[role='option']");

      assert.strictEqual(
        releases.length,
        1,
        `${name}: the page is asked for once`
      );
      assert
        .dom("[role='option']")
        .hasText("One", `${name}: the page's row renders`);
    }

    test("a changed kind context or placeholder keeps the page in flight", async function (assert) {
      await openWhilePending(assert, "kind context", ({ kindContext }) => {
        kindContext.value = { step: 2 };
      });
      await openWhilePending(assert, "placeholder", ({ placeholder }) => {
        placeholder.value = "Second";
      });
    });

    test("a failed page offers retry after asking once", async function (assert) {
      const kindContext = tracked({ step: 1 });
      let calls = 0;
      const load = () => {
        calls++;
        return Promise.reject(new Error("boom"));
      };

      await render(
        <template>
          <DSelect
            @kind="probe"
            @kindContext={{kindContext.value}}
            @load={{load}}
          />
        </template>
      );
      await click("[role='combobox']");
      await waitFor(".d-select__retry");
      kindContext.value = { step: 2 };
      await settled();

      assert.strictEqual(calls, 1, "the failed page is not asked for again");
      assert.dom(".d-select__retry").exists();
    });
  }
);

module(
  "Integration | ui-kit | select | DSelect | async across a breakpoint",
  function (hooks) {
    setupRenderingTest(hooks);

    let calls;
    hooks.beforeEach(function (assert) {
      assert.timeout(5000);
      calls = [];
    });
    hooks.afterEach(function () {
      calls.forEach((call) => call.resolve([]));
    });

    test("a first page loading while the menu moves into a modal is asked for again and shows", async function (assert) {
      const narrow = tracked(false);
      sinon
        .stub(this.owner.lookup("service:site"), "mobileView")
        .get(() => narrow.value);
      // Rejects on abort, as fetch does.
      const load = (filter, { signal }) =>
        new Promise((resolve, reject) => {
          calls.push({ resolve, signal });
          signal.addEventListener("abort", () =>
            reject(new DOMException("Aborted", "AbortError"))
          );
        });
      let probe;
      class FeedbackProbe extends DSelect {
        constructor() {
          super(...arguments);
          probe = this;
        }
      }
      await render(
        <template>
          <FeedbackProbe @identifier="breakpoint" @load={{load}} />
        </template>
      );

      click(".d-select__trigger");
      await waitUntil(() => calls.length === 1);
      narrow.value = true;
      await waitUntil(() => find(".fk-d-menu-modal"));
      await rerender();
      assert.strictEqual(calls.length, 2, "the modal's list asks again");

      assert.true(calls[0].signal.aborted, "the popover's request goes");
      assert.dom(".d-select__empty").doesNotExist("no false empty result");
      await waitUntil(() => probe.feedback.showingSkeleton);
      assert.true(
        probe.feedback.showingSkeleton,
        "the popover leaving doesn't stop the modal's loading feedback"
      );
      calls[1].resolve([{ id: 1, name: "Row 1" }]);
      await settled();
      assert
        .dom(".fk-d-menu-modal [role='option']")
        .exists("the modal shows it");
      assert.false(probe.engine.serverPending);
    });
  }
);
