import { tracked } from "@glimmer/tracking";
import {
  blur,
  click,
  fillIn,
  focus,
  render,
  rerender,
  triggerEvent,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DButton from "discourse/ui-kit/d-button";
import DDateInput from "discourse/ui-kit/d-date-input";
import DModal from "discourse/ui-kit/d-modal";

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

  test("commits a calendar date before the minimum as the minimum", async function (assert) {
    const onChange = sinon.spy();
    const min = moment("2025-06-10");

    await render(
      <template>
        <DDateInput
          @format="YYYY-MM-DD"
          @onChange={{onChange}}
          @relativeDate={{min}}
          @useNativePicker={{false}}
        />
      </template>
    );
    await fillIn(".date-picker", "2025-06-01");

    assert.deepEqual(
      onChange.args.map(([day]) => day?.format("YYYY-MM-DD")),
      ["2025-06-10"]
    );
    assert.dom(".date-picker").hasValue("2025-06-10");
  });

  test("commits a native date before the minimum as the minimum on blur", async function (assert) {
    const onChange = sinon.spy();
    const min = moment("2025-06-10");

    await render(
      <template>
        <DDateInput
          @onChange={{onChange}}
          @relativeDate={{min}}
          @useNativePicker={{true}}
        />
      </template>
    );
    await fillIn(".date-picker", "2025-06-01");
    assert.true(onChange.notCalled, "typing doesn't report it");

    await blur(".date-picker");
    assert.deepEqual(
      onChange.args.map(([day]) => day?.format("YYYY-MM-DD")),
      ["2025-06-10"]
    );
    assert.dom(".date-picker").hasValue("2025-06-10");
  });

  test("clears the input for an empty or invalid date", async function (assert) {
    const date = tracked(DEFAULT_DATE);

    await render(<template><DDateInput @date={{date.value}} /></template>);
    assert.dom(".date-picker").hasValue("2019-01-29");

    date.value = moment.invalid();
    await rerender();
    assert.dom(".date-picker").hasNoValue().doesNotHaveClass("--has-value");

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

  test("handles calendar keys and focus", async function (assert) {
    const date = tracked(DEFAULT_DATE);
    const onChange = sinon.spy((value) => (date.value = value));

    await render(
      <template>
        <DDateInput
          @date={{date.value}}
          @format="YYYY-MM-DD"
          @onChange={{onChange}}
          @useNativePicker={{false}}
        />
      </template>
    );
    await focus(".date-picker");

    assert
      .dom(".pika-single button:not([tabindex='-1'])")
      .doesNotExist("Tab skips the popup");

    await triggerKeyEvent(".date-picker", "keydown", "ArrowLeft");
    await triggerKeyEvent(".date-picker", "keydown", "Backspace");
    assert
      .dom(".date-picker")
      .hasValue("2019-01-29", "keys edit only the text");

    await triggerEvent(".pika-button[data-pika-day='10']", "mousedown");
    await waitUntil(() =>
      document.querySelector(".pika-single").classList.contains("is-hidden")
    );
    assert.dom(".date-picker").isFocused("picking a day keeps focus");

    await click(".date-picker");
    await triggerKeyEvent(".date-picker", "keydown", "Escape");
    assert.dom(".pika-single").hasClass("is-hidden", "Escape closes the popup");

    await triggerKeyEvent(".date-picker", "keydown", "ArrowDown");
    // Outlasts the hide Pikaday schedules 50ms after the field blurs.
    await new Promise((resolve) => setTimeout(resolve, 100));
    assert
      .dom("td.is-selected > .pika-day")
      .isFocused("ArrowDown enters the calendar");

    await triggerKeyEvent("td.is-selected > .pika-day", "keydown", "ArrowLeft");
    assert
      .dom("td.is-selected > .pika-day")
      .isFocused("arrows keep focus in the calendar");

    await triggerKeyEvent("td.is-selected > .pika-day", "keydown", "Enter");
    assert.dom(".date-picker").isFocused("Enter returns to the field");
    assert.dom(".pika-single").hasClass("is-hidden");
    assert.deepEqual(
      onChange.args.map(([day]) => day.format("YYYY-MM-DD")),
      ["2019-01-10", "2019-01-09"]
    );
  });

  test("opens at the minimum's month", async function (assert) {
    const min = moment().add(2, "months");

    await render(
      <template>
        <DDateInput @relativeDate={{min}} @useNativePicker={{false}} />
      </template>
    );
    await focus(".date-picker");
    await triggerKeyEvent(".date-picker", "keydown", "ArrowDown");

    assert
      .dom(
        `.pika-day[data-pika-month='${min.month()}'][data-pika-day='${min.date()}']`
      )
      .isFocused();
  });

  test("lets focus leave the calendar and the field", async function (assert) {
    await render(
      <template>
        <DDateInput @useNativePicker={{false}} />
        <button class="next" type="button">Next</button>
      </template>
    );
    await focus(".date-picker");
    await triggerKeyEvent(".date-picker", "keydown", "ArrowDown");
    await focus(".next");
    assert
      .dom(".pika-single")
      .hasClass("is-hidden", "leaving the calendar closes it");

    await focus(".date-picker");
    await triggerEvent(".pika-select-month", "mousedown");
    await focus(".pika-select-month");
    await focus(".date-picker");
    await focus(".next");
    await waitUntil(() =>
      document.querySelector(".pika-single").classList.contains("is-hidden")
    );

    await focus(".date-picker");
    // Like Tab: commit the text, then move focus before Pikaday's 1ms refocus.
    const field = document.querySelector(".date-picker");
    field.value = "2025-06-15";
    field.dispatchEvent(new Event("change"));
    document.querySelector(".next").focus();
    await new Promise((resolve) => setTimeout(resolve, 10));
    assert
      .dom(".next")
      .isFocused("a committed edit leaves focus where it moved");
  });

  test("works with a body-mounted calendar in a modal", async function (assert) {
    const closeModal = sinon.spy();
    const save = sinon.spy();
    const onChange = sinon.spy();

    await render(
      <template>
        <DModal @closeModal={{closeModal}} @inline={{true}}>
          <:body>
            <DDateInput
              @onChange={{onChange}}
              @useGlobalPickerContainer={{true}}
              @useNativePicker={{false}}
            />
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @action={{save}}
              @translatedLabel="Save"
            />
          </:footer>
        </DModal>
      </template>
    );
    await click(".date-picker");

    await triggerKeyEvent(".date-picker", "keydown", "Enter");
    assert.true(save.notCalled, "Enter stays with the field");

    await triggerKeyEvent(".date-picker", "keydown", "ArrowDown");
    await triggerKeyEvent(document.activeElement, "keydown", "ArrowRight");
    assert
      .dom("td.is-selected > .pika-day", document.body)
      .isFocused("arrows navigate the calendar");

    await triggerKeyEvent(document.activeElement, "keydown", "Escape");
    assert.true(closeModal.notCalled, "Escape closes only the calendar");
    assert.dom(".date-picker").isFocused().hasAria("expanded", "false");

    document.querySelector(".date-picker").value = "2025-06-15";
    await triggerEvent(".date-picker", "input");
    assert
      .dom(".date-picker")
      .hasAria("expanded", "true", "typing reopens the calendar");

    await triggerKeyEvent(".date-picker", "keydown", "Escape");
    assert.strictEqual(
      onChange.lastCall.args[0].format("YYYY-MM-DD"),
      "2025-06-15",
      "Escape commits the edit"
    );
  });

  test("configures the calendar input", async function (assert) {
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
    await fillIn(".date-picker", "  2025-06-15T12:00:00  ");
    await fillIn(".date-picker", "06/17/2025");
    await fillIn(".date-picker", "");

    assert.deepEqual(changes, [
      "2025-04-03",
      "2025-06-15",
      "2025-06-17",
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

    const input = document.querySelector(".date-picker");
    const min = sinon.spy(input, "min", ["set"]);
    const value = sinon.spy(input, "value", ["set"]);

    date.value = moment("2019-02-02");
    await rerender();
    assert.true(value.set.calledOnce, "a date change assigns the value");
    assert.true(min.set.notCalled, "a date change keeps the min");

    relativeDate.value = moment("2019-01-02");
    await rerender();
    assert.true(min.set.calledOnce, "a bound change assigns the min");
    assert.true(value.set.calledOnce, "a bound change keeps the value");
  });

  test("keeps the calendar date across bound changes", async function (assert) {
    const date = tracked(moment("2025-06-10"));
    const relativeDate = tracked(null);

    await render(
      <template>
        <DDateInput
          @date={{date.value}}
          @format="YYYY-MM-DD"
          @relativeDate={{relativeDate.value}}
          @useNativePicker={{false}}
        />
      </template>
    );

    relativeDate.value = moment("2025-06-15");
    await rerender();
    assert
      .dom(".date-picker")
      .hasValue("2025-06-10", "a raised bound keeps it");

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
