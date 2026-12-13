import { tracked } from "@glimmer/tracking";
import {
  fillIn,
  focus,
  render,
  rerender,
  triggerEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DDateInput from "discourse/ui-kit/d-date-input";

const DEFAULT_DATE = moment("2019-01-29");

module("Integration | ui-kit | DDateInput", function (hooks) {
  setupRenderingTest(hooks);

  test("default", async function (assert) {
    this.date = DEFAULT_DATE;

    await render(<template><DDateInput @date={{this.date}} /></template>);

    assert.dom(".date-picker").hasValue("2019-01-29");
    assert.dom(".date-picker").hasAttribute("max", "9999-12-31");
  });

  test("prevents mutations", async function (assert) {
    this.date = DEFAULT_DATE;
    this.onChange = () => {};

    await render(
      <template>
        <DDateInput @date={{this.date}} @onChange={{this.onChange}} />
      </template>
    );

    await fillIn(".date-picker", "2019-01-02");
    await triggerEvent(".date-picker", "change");

    assert.true(this.date.isSame(DEFAULT_DATE));
  });

  test("allows mutations through actions", async function (assert) {
    const date = tracked(DEFAULT_DATE);
    const onChange = (newDate) => (date.value = newDate);

    await render(
      <template>
        <DDateInput @date={{date.value}} @onChange={{onChange}} />
      </template>
    );

    await fillIn(".date-picker", "2019-02-02");
    await triggerEvent(".date-picker", "change");

    assert.true(date.value.isSame(moment("2019-02-02")));
  });

  test("bounds the picker to the relative date and follows its changes", async function (assert) {
    const relativeDate = tracked(moment("2019-01-20"));

    await render(
      <template>
        <DDateInput
          @date={{DEFAULT_DATE}}
          @relativeDate={{relativeDate.value}}
        />
      </template>
    );

    assert
      .dom(".date-picker")
      .hasAttribute("min", "2019-01-20", "the bound is applied on load");

    relativeDate.value = moment("2019-01-25");
    await rerender();

    assert
      .dom(".date-picker")
      .hasAttribute("min", "2019-01-25", "the bound tracks the relative date");

    relativeDate.value = null;
    await rerender();

    assert
      .dom(".date-picker")
      .hasAttribute("min", "", "the bound is dropped with the relative date");
  });

  test("clears the input when the date is cleared", async function (assert) {
    const date = tracked(DEFAULT_DATE);

    await render(<template><DDateInput @date={{date.value}} /></template>);
    assert.dom(".date-picker").hasValue("2019-01-29");

    date.value = null;
    await rerender();

    assert.dom(".date-picker").hasNoValue();
  });

  test("applies attributes to the wrapper and names the input", async function (assert) {
    await render(
      <template>
        <DDateInput
          class="custom"
          @ariaLabel="Post date"
          @id="wrapper"
          @inputId="input"
          @name="post-date"
          @tabindex={{3}}
        />
      </template>
    );

    assert.dom(".d-date-input.custom#wrapper").exists();
    assert
      .dom(".date-picker#input")
      .hasAttribute("aria-label", "Post date")
      .hasAttribute("name", "post-date")
      .hasAttribute("tabindex", "3");
  });

  test("shows the date in the calendar's format", async function (assert) {
    await render(
      <template>
        <DDateInput
          @ariaLabel="End date"
          @date={{DEFAULT_DATE}}
          @format="DD/MM/YYYY"
          @useNativePicker={{false}}
        />
      </template>
    );
    await focus(".date-picker");

    assert
      .dom(".date-picker")
      .hasAttribute("type", "text")
      .hasAttribute("autocomplete", "off")
      .hasAttribute("aria-label", "End date", "opening keeps the label")
      .hasValue("29/01/2019");
  });

  test("parses calendar edits with the calendar's format", async function (assert) {
    const changes = [];
    const onChange = (date) => changes.push(date?.format("YYYY-MM-DD"));

    await render(
      <template>
        <DDateInput
          @format="YYYY-DD-MM"
          @onChange={{onChange}}
          @useNativePicker={{false}}
        />
      </template>
    );

    await fillIn(".date-picker", "2025-03-04");
    await fillIn(".date-picker", "2025-06-15T12:00:00");
    await fillIn(".date-picker", "16 Jun 2025 12:00:00 GMT");
    await fillIn(".date-picker", "");

    assert.deepEqual(changes, [
      "2025-04-03",
      "2025-06-15",
      "2025-06-16",
      undefined,
    ]);
  });

  test("assigns only changed native values", async function (assert) {
    const date = tracked(DEFAULT_DATE);
    const relativeDate = tracked(DEFAULT_DATE);

    await render(
      <template>
        <DDateInput
          @date={{date.value}}
          @relativeDate={{relativeDate.value}}
          @useNativePicker={{true}}
        />
      </template>
    );

    // Assigning a native date input's value or min resets in-progress typing.
    const writes = [];
    const input = document.querySelector(".date-picker");
    for (const name of ["min", "value"]) {
      const { get, set } = Object.getOwnPropertyDescriptor(
        HTMLInputElement.prototype,
        name
      );
      Object.defineProperty(input, name, {
        get,
        set(value) {
          writes.push(name);
          set.call(this, value);
        },
      });
    }

    date.value = moment("2019-02-02");
    await rerender();
    assert.deepEqual(writes, ["value"], "a date change");

    writes.length = 0;
    relativeDate.value = moment("2019-01-02");
    await rerender();
    assert.deepEqual(writes, ["min"], "a bound change");
  });

  test("follows date and bound changes in the calendar", async function (assert) {
    const date = tracked(null);
    const relativeDate = tracked(null);
    let changes = 0;
    const onChange = () => changes++;

    await render(
      <template>
        <div {{on "change" onChange}}>
          <DDateInput
            @date={{date.value}}
            @format="YYYY-MM-DD"
            @relativeDate={{relativeDate.value}}
            @useNativePicker={{false}}
          />
        </div>
      </template>
    );
    assert.strictEqual(changes, 0, "an empty mount dispatches no change");

    date.value = moment("2025-06-10");
    await rerender();
    assert.strictEqual(changes, 1, "a new date dispatches a change");

    relativeDate.value = moment("2025-06-15");
    await rerender();
    assert
      .dom(".date-picker")
      .hasValue("2025-06-10", "a raised bound keeps it");
    assert.strictEqual(changes, 1, "a bound change dispatches no change");

    date.value = moment("2025-06-05");
    relativeDate.value = moment("2025-06-01");
    await rerender();
    assert.dom(".date-picker").hasValue("2025-06-05", "a lowered bound");
  });

  test("always shows date in timezone of input timestamp", async function (assert) {
    const date = tracked(moment.tz("2023-05-05T01:00:00", "ETC/GMT-12"));

    await render(
      <template>
        <DDateInput class="native" @date={{date.value}} />
        <DDateInput
          class="calendar"
          @date={{date.value}}
          @format="YYYY-MM-DD"
          @useNativePicker={{false}}
        />
      </template>
    );
    assert.dom(".native .date-picker").hasValue("2023-05-05");
    assert.dom(".calendar .date-picker").hasValue("2023-05-05");

    date.value = moment.tz("2023-05-05T23:00:00", "ETC/GMT+12");
    await rerender();
    assert.dom(".native .date-picker").hasValue("2023-05-05");
    assert.dom(".calendar .date-picker").hasValue("2023-05-05");
  });

  test("shows a sample date placeholder on Android", async function (assert) {
    sinon.stub(capabilities, "isAndroid").value(true);

    await render(<template><DDateInput /></template>);

    const placeholder = document
      .querySelector(".date-picker")
      .getAttribute("placeholder");
    const year = String(new Date().getFullYear());
    assert.true(
      ["12", "31", year].every((part) => placeholder.includes(part)),
      `contains every date field (${placeholder})`
    );
  });

  test("keeps an explicit placeholder on Android", async function (assert) {
    sinon.stub(capabilities, "isAndroid").value(true);

    await render(<template><DDateInput @placeholder="from date" /></template>);

    assert.dom(".date-picker").hasAttribute("placeholder", "from date");
  });
});
