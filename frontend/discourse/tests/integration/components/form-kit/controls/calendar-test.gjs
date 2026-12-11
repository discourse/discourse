import { fillIn, focus, render, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import Form from "discourse/components/form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { fakeTime } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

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
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="calendar" as |field|>
              <field.Control />
            </form.Field>
          </Form>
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
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="calendar" as |field|>
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      await focus(".pika-button[data-pika-day='10']");
      await triggerKeyEvent(".pika-button[data-pika-day='10']", "keydown", 46);
      await formKit().submit();

      assert.deepEqual(data, { foo: new Date("2025-05-10T11:12:00") });
    });

    test("clears the date from the native date input", async function (assert) {
      let data = { foo: new Date("2025-05-10T11:12:00") };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="calendar" as |field|>
              <field.Control @expandedDatePickerOnDesktop={{false}} />
            </form.Field>
          </Form>
        </template>
      );

      await fillIn(".form-kit__control-date", "");
      await formKit().submit();

      assert.deepEqual(data, { foo: null });
    });

    test("@includeTime", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field @name="foo" @title="Foo" @type="calendar" as |field|>
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(".form-kit__control-time").exists();

      await render(
        <template>
          <Form as |form|>
            <form.Field @name="foo" @title="Foo" @type="calendar" as |field|>
              <field.Control @includeTime={{false}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(".form-kit__control-time").doesNotExist();
    });

    test("@expandedDatePickerOnDesktop", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field @name="foo" @title="Foo" @type="calendar" as |field|>
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(".date-picker-container").exists();
      assert.dom(".form-kit__control-date").doesNotExist();

      await render(
        <template>
          <Form as |form|>
            <form.Field @name="foo" @title="Foo" @type="calendar" as |field|>
              <field.Control @expandedDatePickerOnDesktop={{false}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(".date-picker-container").doesNotExist();
      assert.dom(".form-kit__control-date").exists();
    });

    test("dateBeforeOrEqual validation", async function (assert) {
      let data = { foo: moment().toDate() };
      const mutateData = (x) => (data = x);
      const date = moment().subtract(2, "days");
      const validation = `dateBeforeOrEqual:${date.format("YYYY-MM-DD")}`;

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field
              @name="foo"
              @title="Foo"
              @type="calendar"
              @validation={{validation}}
              as |field|
            >
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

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
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field
              @name="foo"
              @title="Foo"
              @type="calendar"
              @validation={{validation}}
              as |field|
            >
              <field.Control />
            </form.Field>
          </Form>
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

    test("when disabled", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field
              @disabled={{true}}
              @name="foo"
              @title="Foo"
              @type="calendar"
              as |field|
            >
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(".pika-button.pika-day").hasStyle({
        "pointer-events": "none",
      });
      assert.dom(".form-kit__control-time").isDisabled();
    });
  }
);
