import { tracked } from "@glimmer/tracking";
import {
  click,
  fillIn,
  find,
  focus,
  render,
  rerender,
  settled,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DDatePicker from "discourse/ui-kit/d-date-picker";

async function typeDate(text) {
  find("input.date-picker").value = text;
  await triggerEvent("input.date-picker", "input");
}

module("Integration | ui-kit | DDatePicker", function (hooks) {
  setupRenderingTest(hooks);

  test("applies attributes to the wrapper", async function (assert) {
    await render(<template><DDatePicker class="foo" id="bar" /></template>);

    assert.dom(".date-picker-wrapper.foo#bar").exists();
    assert.dom("input.date-picker").doesNotHaveAttribute("id");
  });

  test("reports typing to @onInput and clearing to @onSelect", async function (assert) {
    let typed;
    let picked;
    const onInput = (date) => (typed = date);
    const onSelect = (date) => (picked = date);

    await render(
      <template>
        <DDatePicker @onInput={{onInput}} @onSelect={{onSelect}} />
      </template>
    );
    await typeDate("2026-12-05");
    assert.strictEqual(typed, "2026-12-05", "reports a typed date");

    await typeDate("not a date");
    assert.strictEqual(typed, "", "clears the date for other text");
    assert.strictEqual(picked, undefined, "reports typing only to @onInput");

    await typeDate("");
    assert.strictEqual(picked, "", "reports a cleared field before it blurs");
  });

  test("keeps the typed text until it is committed", async function (assert) {
    const value = tracked("2026-12-01");
    const onInput = (date) => (value.value = date);

    await render(
      <template>
        <DDatePicker @onInput={{onInput}} @value={{value.value}} />
      </template>
    );
    await typeDate("not a date");
    assert.strictEqual(value.value, "");
    assert
      .dom("input.date-picker")
      .hasValue("not a date", "keeps the text when the date is written back");

    await triggerEvent("input.date-picker", "change");
    value.value = null;
    await rerender();
    assert
      .dom("input.date-picker")
      .hasNoValue("follows the value once the text is committed");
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

  test("attaches one calendar when set up again while loading", async function (assert) {
    const containerId = tracked("first");

    await render(
      <template>
        <DDatePicker @containerId={{containerId.value}} />
        <div id="first"></div>
        <div id="second"></div>
      </template>
    );
    containerId.value = "second";
    await rerender();
    containerId.value = "first";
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

  test("bound calendar", async function (assert) {
    await render(<template><DDatePicker /></template>);
    await focus(".date-picker");

    assert
      .dom(".date-picker")
      .doesNotHaveAttribute("aria-label", "keeps the field's own label");
    assert
      .dom(".pika-single .pika-day", document.body)
      .hasAttribute("tabindex", "-1", "keeps the popup out of the tab order");
  });
});
