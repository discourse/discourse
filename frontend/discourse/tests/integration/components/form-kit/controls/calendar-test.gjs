import { tracked } from "@glimmer/tracking";
import {
  blur,
  fillIn,
  find,
  focus,
  render,
  rerender,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import Form from "discourse/components/form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { fakeTime } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const CalendarForm = <template>
  <Form ...attributes @data={{@data}} @onSubmit={{@onSubmit}} as |form|>
    <form.Field
      @disabled={{@disabled}}
      @name="foo"
      @title="Foo"
      @type="calendar"
      @validation={{@validation}}
      as |field|
    >
      <field.Control
        @expandedDatePickerOnDesktop={{@expandedDatePickerOnDesktop}}
        @includeTime={{@includeTime}}
      />
    </form.Field>
  </Form>
</template>;

module(
  "Integration | Component | FormKit | Controls | Calendar",
  function (hooks) {
    setupRenderingTest(hooks);

    let clock = null;
    hooks.beforeEach(() => {
      clock = fakeTime("2025-05-03T08:00:00", "America/Chicago", true);
    });

    hooks.afterEach(() => {
      clock.restore();
    });

    test("default", async function (assert) {
      let data = { foo: null };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <CalendarForm @data={{data}} @onSubmit={{mutateData}} />
        </template>
      );

      await formKit().field("foo").setDay(22);
      await formKit().field("foo").setTime("11:12");
      await formKit().submit();

      assert.deepEqual(data, {
        foo: new Date(`${moment().format("YYYY-MM")}-22T11:12:00`),
      });
    });

    test("keeps the date when the calendar is cleared with Delete", async function (assert) {
      let data = { foo: new Date("2025-05-10T11:12:00") };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <CalendarForm @data={{data}} @onSubmit={{mutateData}} />
        </template>
      );

      await focus(".pika-button[data-pika-day='10']");
      await triggerKeyEvent(".pika-button[data-pika-day='10']", "keydown", 46);
      await formKit().submit();

      assert.deepEqual(data, { foo: new Date("2025-05-10T11:12:00") });
    });

    test("@includeTime", async function (assert) {
      await render(<template><CalendarForm /></template>);

      assert.dom(".form-kit__control-time").exists();

      await render(
        <template><CalendarForm @includeTime={{false}} /></template>
      );

      assert.dom(".form-kit__control-time").doesNotExist();
    });

    test("@expandedDatePickerOnDesktop", async function (assert) {
      await render(<template><CalendarForm /></template>);

      assert.dom(".date-picker-container").exists();
      assert.dom(".form-kit__control-date").doesNotExist();

      await render(
        <template>
          <CalendarForm @expandedDatePickerOnDesktop={{false}} />
        </template>
      );

      assert.dom(".date-picker-container").doesNotExist();
      assert.dom(".form-kit__control-date").exists();
    });

    test("native date input", async function (assert) {
      let data = { foo: new Date(2025, 4, 22, 11, 12) };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <CalendarForm
            @data={{data}}
            @expandedDatePickerOnDesktop={{false}}
            @onSubmit={{mutateData}}
          />
        </template>
      );

      const input = find(".form-kit__control-date");
      assert.dom(input).hasValue("2025-05-22");
      assert.dom(input).doesNotHaveAttribute("min");
      assert.dom(input).doesNotHaveAttribute("max");

      // `fillIn` can't leave a native input partially cleared
      Object.defineProperty(input, "validity", {
        configurable: true,
        value: { badInput: true },
      });
      await fillIn(input, "");
      await blur(input);
      assert.dom(input).hasValue("2025-05-22", "restores a partial edit");

      delete input.validity;
      input.value = "";
      await triggerKeyEvent(input, "keyup", "Backspace");
      await formKit().submit();
      assert.deepEqual(data, { foo: null }, "clears the date");
    });

    test("setting the time", async function (assert) {
      let data = { foo: "2025-01-01" };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <CalendarForm @data={{data}} @onSubmit={{mutateData}} />
        </template>
      );

      await formKit().field("foo").setTime("09:15");
      await formKit().submit();
      assert.deepEqual(data.foo, new Date(2025, 0, 1, 9, 15), "keeps the day");

      await formKit().field("foo").setTime("");
      await formKit().submit();
      assert.deepEqual(data.foo, new Date(2025, 0, 1), "clears to midnight");
    });

    test("setting the time without a date", async function (assert) {
      let data = { foo: null };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <CalendarForm @data={{data}} @onSubmit={{mutateData}} />
        </template>
      );

      await formKit().field("foo").setTime("11:12");
      await formKit().submit();

      assert.deepEqual(data.foo, new Date(2025, 4, 3, 11, 12), "uses today");
      assert.dom(".is-today").hasClass("is-selected");
    });

    test("dateBeforeOrEqual validation", async function (assert) {
      let data = { foo: moment().toDate() };
      const mutateData = (x) => (data = x);
      const date = moment().subtract(2, "days");
      const validation = `dateBeforeOrEqual:${date.format("YYYY-MM-DD")}`;

      await render(
        <template>
          <CalendarForm
            @data={{data}}
            @onSubmit={{mutateData}}
            @validation={{validation}}
          />
        </template>
      );

      assert
        .dom(".is-selected")
        .doesNotExist("doesn't select the bound instead of the date");

      await formKit().submit();

      assert
        .form()
        .field("foo")
        .hasError(
          i18n("form_kit.errors.date_before_or_equal", {
            date: date.format("LL"),
          })
        );
    });

    test("dateAfterOrEqual validation", async function (assert) {
      let data = { foo: moment().toDate() };
      const mutateData = (x) => (data = x);
      const date = moment().add(2, "days");
      const validation = `dateAfterOrEqual:${date.format("YYYY-MM-DD")}`;

      await render(
        <template>
          <CalendarForm
            @data={{data}}
            @onSubmit={{mutateData}}
            @validation={{validation}}
          />
        </template>
      );

      await formKit().submit();

      assert
        .form()
        .field("foo")
        .hasError(
          i18n("form_kit.errors.date_after_or_equal", {
            date: date.format("LL"),
          })
        );
    });

    test("opens on the nearest allowed month", async function (assert) {
      await render(
        <template>
          <CalendarForm @validation="dateBeforeOrEqual:2025-03-15" />
        </template>
      );

      assert.dom(".pika-select-month").hasValue("2");
    });

    test("updated date bounds", async function (assert) {
      const validation = tracked("dateAfterOrEqual:2025-05-01");

      await render(
        <template><CalendarForm @validation={{validation.value}} /></template>
      );

      validation.value = "dateAfterOrEqual:2025-05-10";
      await rerender();

      assert.dom("td.is-disabled > [data-pika-day='9']").exists();
      assert.dom("td:not(.is-disabled) > [data-pika-day='10']").exists();
    });

    test("arrow keys", async function (assert) {
      let data = { foo: new Date(2025, 4, 22, 9) };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <CalendarForm @data={{data}} @onSubmit={{mutateData}} />
        </template>
      );

      await triggerKeyEvent(".form-kit__control-time", "keydown", "ArrowLeft");
      assert.dom(".is-selected").hasText("22", "ignores other fields");

      await triggerKeyEvent(".is-selected .pika-day", "keydown", "ArrowLeft");
      await formKit().submit();

      assert.dom(".is-selected .pika-day").isFocused();
      assert.deepEqual(data.foo, new Date(2025, 4, 21, 9));
    });

    test("keyboard activation", async function (assert) {
      let data = { foo: new Date(2025, 4, 22, 9) };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <CalendarForm @data={{data}} @onSubmit={{mutateData}} />
        </template>
      );

      // Enter and Space click without a preceding mousedown
      find(".pika-next").click();
      assert.dom(".pika-select-month").hasValue("5");
      assert.dom(".pika-next").isFocused();

      find("[data-pika-day='3']").click();
      assert.dom(".is-selected .pika-day").isFocused();

      await formKit().submit();
      assert.deepEqual(data.foo, new Date(2025, 5, 3, 9));
    });

    test("same-named fields in different forms", async function (assert) {
      await render(
        <template>
          <CalendarForm class="first" />
          <CalendarForm class="second" />
        </template>
      );

      assert.dom(".first .pika-single").exists({ count: 1 });
      assert.dom(".second .pika-single").exists({ count: 1 });
    });

    test("when disabled", async function (assert) {
      await render(<template><CalendarForm @disabled={{true}} /></template>);

      assert.dom(".pika-button.pika-day").hasStyle({
        "pointer-events": "none",
      });
      assert.dom(".date-picker-container").hasAttribute("inert");
      assert.dom(".form-kit__control-time").isDisabled();
    });
  }
);
