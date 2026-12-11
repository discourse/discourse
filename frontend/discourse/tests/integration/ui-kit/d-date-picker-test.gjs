import { tracked } from "@glimmer/tracking";
import { run } from "@ember/runloop";
import {
  click,
  fillIn,
  find,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DDatePicker from "discourse/ui-kit/d-date-picker";

module("Integration | ui-kit | DDatePicker", function (hooks) {
  setupRenderingTest(hooks);

  test("applies attributes to the wrapper", async function (assert) {
    await render(<template><DDatePicker class="foo" id="bar" /></template>);

    assert.dom(".date-picker-wrapper.foo#bar").exists();
    assert.dom("input.date-picker").doesNotHaveAttribute("id");
  });

  test("reports a cleared date before the field blurs", async function (assert) {
    let selected;
    const onSelect = (date) => (selected = date);

    await render(
      <template>
        <DDatePicker @onSelect={{onSelect}} @value="2026-12-01" />
      </template>
    );
    find("input.date-picker").value = "";
    await triggerEvent("input.date-picker", "input");

    assert.strictEqual(selected, "");
  });

  test("reports a typed date before the field blurs", async function (assert) {
    let selected;
    const onInput = (date) => (selected = date);

    await render(<template><DDatePicker @onInput={{onInput}} /></template>);
    find("input.date-picker").value = "2026-12-05";
    await triggerEvent("input.date-picker", "input");
    assert.strictEqual(selected, "2026-12-05");

    find("input.date-picker").value = "2026-12-06 ";
    await triggerEvent("input.date-picker", "input");
    assert.strictEqual(
      selected,
      "2026-12-06",
      "ignores surrounding whitespace"
    );

    find("input.date-picker").value = "2026-12-7";
    await triggerEvent("input.date-picker", "input");
    assert.strictEqual(selected, "2026-12-07", "accepts a single-digit day");

    find("input.date-picker").value = "not a date";
    await triggerEvent("input.date-picker", "input");
    assert.strictEqual(selected, "", "clears the date for other text");
  });

  test("keeps the typed text when the date is written back", async function (assert) {
    const value = tracked("2026-12-01");
    const onInput = (date) => (value.value = date);

    await render(
      <template>
        <DDatePicker @onInput={{onInput}} @value={{value.value}} />
      </template>
    );
    find("input.date-picker").value = "2026-1";
    await triggerEvent("input.date-picker", "input");

    assert.strictEqual(value.value, "2026-01-01");
    assert.dom("input.date-picker").hasValue("2026-1");
  });

  test("follows the value once typed text is committed", async function (assert) {
    const value = tracked("2026-12-01");
    const onInput = (date) => (value.value = date);

    await render(
      <template>
        <DDatePicker @onInput={{onInput}} @value={{value.value}} />
      </template>
    );
    await fillIn("input.date-picker", "not a date");
    assert.strictEqual(value.value, "");

    value.value = null;
    await settled();

    assert.dom("input.date-picker").hasNoValue();
  });

  test("reports typed dates only to @onInput", async function (assert) {
    let selected;
    const onSelect = (date) => (selected = date);

    await render(<template><DDatePicker @onSelect={{onSelect}} /></template>);
    find("input.date-picker").value = "2026-12-2";
    await triggerEvent("input.date-picker", "input");

    assert.strictEqual(selected, undefined);
  });

  test("reports a date cleared with Delete in the calendar", async function (assert) {
    let selected;
    const onSelect = (date) => (selected = date);

    await render(
      <template>
        <DDatePicker @onSelect={{onSelect}} @value="2026-12-01" />
      </template>
    );
    await click("input.date-picker");
    await triggerKeyEvent("input.date-picker", "keydown", 46);

    assert.strictEqual(selected, "");
  });

  test("ignores Backspace in another field", async function (assert) {
    let selected;
    const onSelect = (date) => (selected = date);

    await render(
      <template>
        <DDatePicker
          @containerId="calendar"
          @onSelect={{onSelect}}
          @value="2026-12-01"
        />
        <div id="calendar"></div>
        <input class="other" />
      </template>
    );
    await click(".other");
    await triggerKeyEvent(".other", "keydown", 8);

    assert.strictEqual(selected, undefined);
  });

  test("attaches one calendar when set up again while loading", async function (assert) {
    const containerId = tracked("first");

    await render(
      <template>
        <DDatePicker @containerId={{containerId.value}} />
        <div id="first"></div>
        <div id="second"></div>
      </template>
    );
    run(() => (containerId.value = "second"));
    run(() => (containerId.value = "first"));
    await settled();

    assert.dom(".pika-single").exists({ count: 1 });
  });

  test("reports a cleared native date", async function (assert) {
    forceMobile();
    let selected;
    const onSelect = (date) => (selected = date);

    await render(
      <template>
        <DDatePicker @onSelect={{onSelect}} @value="2026-12-01" />
      </template>
    );
    await fillIn("input.date-picker", "2026-12-05");
    assert.strictEqual(selected, "2026-12-05", "reports a picked date");

    await fillIn("input.date-picker", "");
    assert.strictEqual(selected, "", "reports a cleared date");
  });
});
