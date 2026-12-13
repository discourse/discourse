import { tracked } from "@glimmer/tracking";
import {
  blur,
  click,
  fillIn,
  find,
  focus,
  render,
  rerender,
  select,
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
          <CalendarForm @data={{data}} @onSubmit={{onSubmit}} />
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

    test("setting the time without a date selects today", async function (assert) {
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);
      await render(
        <template>
          <CalendarForm @data={{hash foo=null}} @onSubmit={{onSubmit}} />
        </template>
      );

      await formKit().field("foo").setTime("11:12");
      assert
        .dom(".date-picker-container .is-today.is-selected")
        .exists("selects today in the expanded calendar");
      await formKit().submit();

      const expected = new Date();
      expected.setHours(11, 12, 0, 0);
      assert.deepEqual(submitted, expected, "applies the time to today");
    });

    test("setting the time preserves the local day of a date-only string", async function (assert) {
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);

      await render(
        <template>
          <CalendarForm
            @data={{hash foo="2025-01-01"}}
            @expandedDatePickerOnDesktop={{false}}
            @onSubmit={{onSubmit}}
          />
        </template>
      );

      assert
        .dom(".form-kit__control-date")
        .hasValue("2025-01-01", "displays the draft as a local date");
      await formKit().field("foo").setTime("09:15");
      await formKit().submit();

      assert.deepEqual(
        submitted,
        new Date(2025, 0, 1, 9, 15),
        "submits the displayed day with the new time"
      );
    });

    test("clearing the time", async function (assert) {
      let data = { foo: new Date(2025, 4, 22, 11, 12) };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <CalendarForm @data={{data}} @onSubmit={{mutateData}} />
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

    test("arrow keys change the date only when focused on the expanded picker", async function (assert) {
      const date = new Date(2025, 4, 22, 9);
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);

      await render(
        <template>
          <Form @data={{hash foo=date}} @onSubmit={{onSubmit}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="calendar" as |field|>
              <field.Control />
            </form.Field>
            <input aria-label="Other field" />
          </Form>
        </template>
      );

      for (const input of [
        ".form-kit__control-time",
        'input[aria-label="Other field"]',
      ]) {
        await focus(input);
        await triggerKeyEvent(input, "keydown", "ArrowLeft");
      }
      await formKit().submit();
      assert.deepEqual(
        submitted,
        date,
        "keeps the date when editing other fields"
      );

      const selectedDay = ".date-picker-container .is-selected .pika-day";
      await focus(selectedDay);
      await triggerKeyEvent(selectedDay, "keydown", "ArrowLeft");
      assert
        .dom(selectedDay)
        .isFocused("keeps focus on the newly selected day");
      await formKit().submit();
      assert.deepEqual(
        submitted,
        new Date(2025, 4, 21, 9),
        "moves one day back when focused on the picker"
      );
    });

    test("keyboard activation pages months and selects only enabled days", async function (assert) {
      const date = new Date(2025, 4, 22, 9);
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);

      await render(
        <template>
          <CalendarForm
            @data={{hash foo=date}}
            @onSubmit={{onSubmit}}
            @validation="dateBeforeOrEqual:2025-05-23"
          />
        </template>
      );

      const previous = ".date-picker-container .pika-prev";
      const next = ".date-picker-container .pika-next";
      // Enter and Space generate a click without a preceding pointer event.
      const activate = (selector) => {
        const button = find(selector);
        button.focus();
        button.click();
      };

      activate(previous);
      assert.dom(".pika-select-month").hasValue("3", "opens April");
      assert.dom(previous).isFocused("keeps focus on Previous");
      activate(next);
      assert.dom(".pika-select-month").hasValue("4", "returns to May");
      assert
        .dom(previous)
        .isFocused("focuses an available month button at the bound");

      activate('.date-picker-container [data-pika-day="23"]');
      assert
        .dom(".date-picker-container .is-selected .pika-day")
        .isFocused("focuses the selected day after redraw");
      activate('.date-picker-container [data-pika-day="24"]');
      await formKit().submit();
      assert.deepEqual(
        submitted,
        new Date(2025, 4, 23, 9),
        "submits the enabled day"
      );
    });

    test("same-named calendars in different forms mount and edit independently", async function (assert) {
      const date = new Date(2025, 4, 15, 9);
      const submitted = {};
      const forms = ["first-calendar-form", "second-calendar-form"].map(
        (id) => ({
          id,
          onSubmit: ({ foo }) => (submitted[id] = foo),
        })
      );

      await render(
        <template>
          {{#each forms as |config|}}
            <CalendarForm
              id={{config.id}}
              @data={{hash foo=date}}
              @onSubmit={{config.onSubmit}}
            />
          {{/each}}
        </template>
      );

      assert
        .dom("#first-calendar-form .date-picker-container .pika-single")
        .exists({ count: 1 }, "one picker mounts in the first form");
      assert
        .dom("#second-calendar-form .date-picker-container .pika-single")
        .exists({ count: 1 }, "one picker mounts in the second form");

      const first = formKit("#first-calendar-form");
      const second = formKit("#second-calendar-form");
      await first.field("foo").setDay(16);
      await second.field("foo").setDay(17);
      await first.submit();
      await second.submit();
      assert.deepEqual(
        submitted,
        {
          "first-calendar-form": new Date(2025, 4, 16, 9),
          "second-calendar-form": new Date(2025, 4, 17, 9),
        },
        "each picker edits its own form's draft"
      );
    });

    test("@includeTime", async function (assert) {
      await render(
        <template><CalendarForm @includeTime={{false}} /></template>
      );

      assert.dom(".form-kit__control-time").doesNotExist();
    });

    test("native date input shows and clears the field value", async function (assert) {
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

      assert.dom(".form-kit__control-date").hasValue("2025-05-22");
      assert.dom(".form-kit__control-date").doesNotHaveAttribute("min");
      assert.dom(".form-kit__control-date").doesNotHaveAttribute("max");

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
          <CalendarForm
            @data={{data}}
            @expandedDatePickerOnDesktop={{false}}
            @onSubmit={{onSubmit}}
          />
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

    test("expanded picker preserves a prefilled date in year 99", async function (assert) {
      const date = new Date("0099-01-15T09:15:00");
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);

      await render(
        <template>
          <CalendarForm @data={{hash foo=date}} @onSubmit={{onSubmit}} />
        </template>
      );

      assert
        .dom('.is-selected > [data-pika-year="99"][data-pika-day="15"]')
        .exists("shows the prefilled date");
      await formKit().field("foo").setDay(16);
      await formKit().submit();

      assert.deepEqual(
        submitted,
        new Date("0099-01-16T09:15:00"),
        "changes the day and keeps the year and time"
      );
    });

    test("expanded picker can select an allowed day before year 100", async function (assert) {
      const date = new Date("0100-01-15T09:15:00");
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);

      await render(
        <template>
          <CalendarForm
            @data={{hash foo=date}}
            @onSubmit={{onSubmit}}
            @validation="dateBeforeOrEqual:0100-01-31"
          />
        </template>
      );

      await click(".date-picker-container .pika-prev");
      await click(
        'td:not(.is-disabled) > [data-pika-year="99"][data-pika-month="11"][data-pika-day="16"]'
      );
      await formKit().submit();

      assert.deepEqual(
        submitted,
        new Date("0099-12-16T09:15:00"),
        "submits the December date in year 99"
      );
    });

    test("expanded picker stops at the start of year zero", async function (assert) {
      const date = new Date("0000-01-01T09:15:00");
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);

      await render(
        <template>
          <CalendarForm @data={{hash foo=date}} @onSubmit={{onSubmit}} />
        </template>
      );

      const selectedDay = ".date-picker-container .is-selected .pika-day";
      await focus(selectedDay);
      await triggerKeyEvent(selectedDay, "keydown", "ArrowLeft");
      await formKit().submit();
      assert.deepEqual(submitted, date, "keeps January 1 of year zero");
      assert
        .dom(".date-picker-container .pika-prev")
        .hasClass("is-disabled", "prevents browsing before year zero");
    });

    test("expanded picker respects bounds in year zero", async function (assert) {
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);
      await render(
        <template>
          <CalendarForm
            @onSubmit={{onSubmit}}
            @validation="dateAfterOrEqual:0000-01-01|dateBeforeOrEqual:0000-12-31"
          />
        </template>
      );

      await formKit().field("foo").setDay(22);
      await formKit().submit();
      assert.strictEqual(
        moment(submitted ?? null).format("YYYY-MM-DD"),
        "0000-12-22",
        "submits the selected day within the allowed year"
      );
    });

    test("a blank expanded picker opens at the nearest allowed month", async function (assert) {
      await render(
        <template>
          <CalendarForm
            @data={{hash foo=null}}
            @validation="dateAfterOrEqual:1900-01-01|dateBeforeOrEqual:1900-12-31"
          />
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
          <CalendarForm
            @data={{data}}
            @onSubmit={{onSubmit}}
            @validation="dateAfterOrEqual:1900-01-01|dateBeforeOrEqual:1900-12-31"
          />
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
      await formKit().field("foo").setDay(22);
      await formKit().submit();
      assert.deepEqual(
        submitted?.foo,
        new Date(1900, 10, 22, 11, 12),
        "submits an allowed day and keeps the original time"
      );
    });

    test("a blank expanded picker keeps a selectable month when bounds change", async function (assert) {
      const validation = tracked(undefined);
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);

      await render(
        <template>
          <CalendarForm
            @data={{hash foo=null}}
            @onSubmit={{onSubmit}}
            @validation={{validation.value}}
          />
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

    test("updated bounds keep a valid selection visible when the browsed month is excluded", async function (assert) {
      const data = { foo: new Date(2050, 0, 15) };
      const validation = tracked(undefined);

      await render(
        <template>
          <CalendarForm @data={{data}} @validation={{validation.value}} />
        </template>
      );

      await click(".date-picker-container .pika-prev");
      validation.value =
        "dateAfterOrEqual:2050-01-01|dateBeforeOrEqual:2050-01-31";
      await rerender();

      assert
        .dom(
          '.is-selected:not(.is-disabled) > [data-pika-year="2050"][data-pika-month="0"][data-pika-day="15"]'
        )
        .exists("returns to January with the original day selected");
    });

    test("expanded picker uses updated date bounds", async function (assert) {
      const data = { foo: new Date(1999, 0, 1) };
      const validation = tracked(
        "dateAfterOrEqual:2025-01-01|dateBeforeOrEqual:2025-12-31"
      );

      await render(
        <template>
          <CalendarForm @data={{data}} @validation={{validation.value}} />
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

    test("expanded picker disables all days until the range becomes valid", async function (assert) {
      const validation = tracked(
        "dateAfterOrEqual:2050-07-15|dateBeforeOrEqual:2049-12-31"
      );

      await render(
        <template><CalendarForm @validation={{validation.value}} /></template>
      );

      assert
        .dom("td:not(.is-disabled) > .pika-day")
        .doesNotExist("no day satisfies the inverted range");

      validation.value =
        "dateAfterOrEqual:2050-07-15|dateBeforeOrEqual:2050-12-31";
      await rerender();

      assert
        .dom('td.is-disabled > [data-pika-day="14"][data-pika-month="6"]')
        .exists("disables the day before the minimum");
      assert
        .dom('td:not(.is-disabled) > [data-pika-day="15"][data-pika-month="6"]')
        .exists("allows the minimum day");
    });

    test("restoring an allowed selection keeps the browsed month", async function (assert) {
      const data = { foo: new Date(2050, 0, 15) };
      const validation = tracked("dateAfterOrEqual:2050-02-01");
      await render(
        <template>
          <CalendarForm @data={{data}} @validation={{validation.value}} />
        </template>
      );

      await click(".pika-next");
      validation.value = "dateAfterOrEqual:2050-01-01";
      await rerender();
      assert.dom(".pika-select-month").hasValue("2", "keeps March visible");

      await select(".pika-select-month", "0");
      assert
        .dom(".is-selected > .pika-day")
        .hasText("15", "restores January 15");
    });

    test("changing years moves to a selectable month in the boundary year", async function (assert) {
      const data = { foo: new Date(2051, 0, 1) };
      await render(
        <template>
          <CalendarForm
            @data={{data}}
            @validation="dateAfterOrEqual:2050-07-15|dateBeforeOrEqual:2051-06-30"
          />
        </template>
      );

      await select(".pika-select-year", "2050");
      assert.dom(".pika-select-month").hasValue("6", "moves forward to July");
      await select(".pika-select-year", "2051");
      assert.dom(".pika-select-month").hasValue("5", "moves back to June");
    });

    test("dateAfterOrEqual validation when entering a time without a date", async function (assert) {
      const date = moment().add(1, "day");
      const validation = `dateAfterOrEqual:${date.format("YYYY-MM-DD")}`;

      await render(
        <template><CalendarForm @validation={{validation}} /></template>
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
      const date = new Date(2025, 4, 22, 9);
      let submitted;
      const onSubmit = ({ foo }) => (submitted = foo);

      await render(
        <template>
          <CalendarForm
            @data={{hash foo=date}}
            @disabled={{true}}
            @onSubmit={{onSubmit}}
          />
        </template>
      );

      assert.dom(".form-kit__control-time").isDisabled();

      const day = find(".date-picker-container .is-selected .pika-day");
      day.focus();
      assert.dom(day).isNotFocused("the disabled picker cannot take focus");
      await triggerKeyEvent(document.activeElement, "keydown", "ArrowRight");
      await formKit().submit();
      assert.deepEqual(submitted, date, "submits the unchanged disabled date");
    });
  }
);
