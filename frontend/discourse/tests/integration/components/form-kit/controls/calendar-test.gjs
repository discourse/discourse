import { tracked } from "@glimmer/tracking";
import {
  blur,
  click,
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

// `fillIn` can't leave a native input partially cleared
function stubBadInput(selector, badInput) {
  Object.defineProperty(find(selector), "validity", {
    configurable: true,
    value: { badInput },
  });
}

module(
  "Integration | Component | FormKit | Controls | Calendar",
  function (hooks) {
    setupRenderingTest(hooks);

    let clock = null;
    hooks.beforeEach(() => {
      clock = fakeTime("2025-05-03T08:17:00", "America/Chicago", true);
    });

    hooks.afterEach(() => {
      clock.restore();
    });

    test("picking a day from an empty string defaults to the current time", async function (assert) {
      let data = { foo: "" };
      const onSubmit = (values) => (data = values);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{onSubmit}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="calendar" as |field|>
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      const field = formKit().field("foo");
      await field.setDay(22);
      assert
        .dom(".form-kit__control-time")
        .hasValue(
          moment().format("HH:mm"),
          "defaults to the current local time"
        );

      await field.setTime("11:12");
      await formKit().submit();
      assert.deepEqual(
        data.foo,
        new Date(`${moment().format("YYYY-MM")}-22T11:12:00`),
        "submits the selected day with the edited time"
      );
    });

    test.each(
      "setting the time without a date",
      [null, ""],
      async function (assert, value) {
        let data = { foo: value };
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

        await formKit().field("foo").setTime("11:12");
        assert
          .dom(".date-picker-container .is-today.is-selected")
          .exists("selects today in the expanded calendar");
        await formKit().submit();

        const expected = new Date();
        expected.setHours(11, 12, 0, 0);
        assert.deepEqual(data, { foo: expected }, "applies the time to today");
      }
    );

    test("clearing the time", async function (assert) {
      let data = { foo: new Date(2025, 4, 22, 11, 12) };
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

      stubBadInput(".form-kit__control-time", true);
      await fillIn(".form-kit__control-time", "");
      await blur(".form-kit__control-time");

      assert
        .dom(".form-kit__control-time")
        .hasValue("11:12", "restores a partially cleared time on blur");

      stubBadInput(".form-kit__control-time", false);
      await fillIn(".form-kit__control-time", "");
      await formKit().submit();

      assert.deepEqual(data, { foo: new Date(2025, 4, 22, 0, 0) });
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

    test("forcing the native picker on desktop leaves unset bounds absent", async function (assert) {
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
      assert.dom(".form-kit__control-date").doesNotHaveAttribute("min");
      assert.dom(".form-kit__control-date").doesNotHaveAttribute("max");
    });

    test("native date input shows and clears the field value", async function (assert) {
      let data = { foo: new Date(2025, 4, 22, 11, 12) };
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

      assert.dom(".form-kit__control-date").hasValue("2025-05-22");

      stubBadInput(".form-kit__control-date", true);
      await fillIn(".form-kit__control-date", "");
      await blur(".form-kit__control-date");

      assert
        .dom(".form-kit__control-date")
        .hasValue("2025-05-22", "restores a partially cleared date on blur");

      // Clearing the last segment fires no input or change event, and the
      // input keeps focus when the form is submitted
      stubBadInput(".form-kit__control-date", false);
      await focus(".form-kit__control-date");
      find(".form-kit__control-date").value = "";
      await triggerKeyEvent(".form-kit__control-date", "keyup", "Backspace");
      await formKit().submit();

      assert.deepEqual(data, { foo: null });
    });

    test("leaving an undisplayable native date untouched preserves it", async function (assert) {
      const date = new Date(2000, 0, 1);
      date.setFullYear(0);
      const data = { foo: date };
      let submitted;
      const onSubmit = (values) => (submitted = values);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{onSubmit}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="calendar" as |field|>
              <field.Control @expandedDatePickerOnDesktop={{false}} />
            </form.Field>
          </Form>
        </template>
      );

      await focus(".form-kit__control-date");
      assert
        .dom(".form-kit__control-date")
        .hasValue("", "the browser cannot display year zero");
      await triggerKeyEvent(".form-kit__control-date", "keyup", "Tab");
      await blur(".form-kit__control-date");
      await formKit().submit();

      assert.deepEqual(submitted, data, "submits the original date");
    });

    test("desktop uses the native picker for a range in year 2", async function (assert) {
      let submitted;
      const onSubmit = (values) => (submitted = values);

      await render(
        <template>
          <Form @onSubmit={{onSubmit}} as |form|>
            <form.Field
              @name="foo"
              @title="Foo"
              @type="calendar"
              @validation="dateAfterOrEqual:0002-01-01|dateBeforeOrEqual:0002-12-31"
              as |field|
            >
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      await fillIn(".form-kit__control-date", "0002-05-22");
      assert
        .dom(".form-kit__control-date")
        .hasValue("0002-05-22", "keeps the typed year in the native input");
      await formKit().submit();

      assert.strictEqual(
        moment(submitted.foo).format("YYYY-MM-DD"),
        "0002-05-22",
        "submits the selected day in year 2"
      );
    });

    test("a blank expanded picker opens at the nearest allowed month", async function (assert) {
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);

      await render(
        <template>
          <Form @data={{hash foo=null}} @onSubmit={{onSubmit}} as |form|>
            <form.Field
              @name="foo"
              @title="Foo"
              @type="calendar"
              @validation="dateAfterOrEqual:1900-01-01|dateBeforeOrEqual:1900-12-31"
              as |field|
            >
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      assert
        .dom(
          'td:not(.is-disabled) > [data-pika-year="1900"][data-pika-month="11"]'
        )
        .exists("opens with selectable days in December 1900");
      assert
        .dom(".date-picker-container .is-selected")
        .doesNotExist("leaves all days unselected");
      await formKit().submit();
      assert.strictEqual(submitted, null, "submits the blank draft");

      await click(".date-picker-container .pika-prev");
      await formKit().field("foo").setTime("10:30");
      assert
        .dom(".date-picker-container .pika-select-month")
        .hasValue("10", "keeps the browsed month after setting the time");
    });

    test("expanded picker opens at the latest allowed month for a later draft", async function (assert) {
      const data = { foo: new Date(2026, 0, 1, 11, 12) };
      let submitted;
      const onSubmit = (values) => (submitted = values);
      const date = moment("1900-12-31");

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{onSubmit}} as |form|>
            <form.Field
              @name="foo"
              @title="Foo"
              @type="calendar"
              @validation="dateAfterOrEqual:1900-01-01|dateBeforeOrEqual:1900-12-31"
              as |field|
            >
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      assert
        .dom(".date-picker-container .pika-select-year")
        .hasValue("1900", "opens at the allowed year");
      assert
        .dom(".date-picker-container .pika-select-month")
        .hasValue("11", "opens at the latest allowed month");
      assert
        .dom(".date-picker-container .is-selected")
        .doesNotExist("does not highlight the maximum for a later date");
      await formKit().submit();

      assert
        .form()
        .field("foo")
        .hasError(
          i18n("form_kit.errors.date_before_or_equal", {
            date: date.format("LL"),
          })
        );

      await click(".date-picker-container .pika-prev");
      await formKit().field("foo").setTime("10:30");
      assert
        .dom(".date-picker-container .pika-select-month")
        .hasValue(
          "10",
          "keeps the month the user navigated to after a time edit"
        );

      await formKit().field("foo").setDay(22);
      await formKit().submit();
      assert.deepEqual(
        submitted?.foo,
        new Date(1900, 10, 22, 10, 30),
        "submits an allowed day with the edited time"
      );
    });

    test("a blank expanded picker keeps a selectable month when bounds change", async function (assert) {
      const validation = tracked(undefined);
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);

      await render(
        <template>
          <Form @data={{hash foo=null}} @onSubmit={{onSubmit}} as |form|>
            <form.Field
              @name="foo"
              @title="Foo"
              @type="calendar"
              @validation={{validation.value}}
              as |field|
            >
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      validation.value = "dateBeforeOrEqual:1900-12-31";
      await rerender();
      assert
        .dom(
          'td:not(.is-disabled) > [data-pika-year="1900"][data-pika-month="11"]'
        )
        .exists("moves to December 1900 when the current month is excluded");

      await click(".date-picker-container .pika-prev");
      validation.value =
        "dateAfterOrEqual:1900-11-15|dateBeforeOrEqual:1900-12-30";
      await rerender();
      assert
        .dom(
          'td:not(.is-disabled) > [data-pika-year="1900"][data-pika-month="10"]'
        )
        .exists("keeps November visible while it still has selectable days");
      assert
        .dom(".date-picker-container .is-selected")
        .doesNotExist("leaves all days unselected");
      await formKit().submit();
      assert.strictEqual(submitted, null, "submits the blank draft");
    });

    test("expanded picker uses updated date bounds", async function (assert) {
      const data = { foo: new Date(1999, 0, 1) };
      const validation = tracked(
        "dateAfterOrEqual:2025-01-01|dateBeforeOrEqual:2025-12-31"
      );

      await render(
        <template>
          <Form @data={{data}} as |form|>
            <form.Field
              @name="foo"
              @title="Foo"
              @type="calendar"
              @validation={{validation.value}}
              as |field|
            >
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      validation.value =
        "dateAfterOrEqual:2000-01-15|dateBeforeOrEqual:2000-01-22";
      await rerender();

      assert
        .dom(
          'td:not(.is-disabled) > [data-pika-year="2000"][data-pika-day="15"]'
        )
        .exists("opens at the new minimum with selectable days");
      assert
        .dom('.date-picker-container td.is-disabled[data-day="23"]')
        .exists("disables days past the new maximum");
    });

    test("dateAfterOrEqual validation when entering a time without a date", async function (assert) {
      const date = moment().add(1, "day");
      const validation = `dateAfterOrEqual:${date.format("YYYY-MM-DD")}`;

      await render(
        <template>
          <Form as |form|>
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

      await formKit().field("foo").setTime("11:12");
      assert
        .dom(".date-picker-container .is-selected")
        .doesNotExist("does not highlight tomorrow for today's draft");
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
