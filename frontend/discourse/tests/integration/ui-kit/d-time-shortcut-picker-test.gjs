import { click, fillIn, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { fakeTime } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import DTimeShortcutPicker from "discourse/ui-kit/d-time-shortcut-picker";
import { i18n } from "discourse-i18n";

module("Integration | ui-kit | DTimeShortcutPicker", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.keyboardShortcuts = {};
    const itsatrapStub = {
      bind: (combo, callback) => (this.keyboardShortcuts[combo] = callback),
      unbind: () => {},
    };

    this.itsatrap = itsatrapStub;
  });

  hooks.afterEach(function () {
    this.clock?.restore();
  });

  test("shows default options", async function (assert) {
    this.siteSettings.suggest_weekends_in_date_pickers = true;
    const tuesday = "2100-06-08T08:00:00";
    this.clock = fakeTime(tuesday, this.currentUser.user_option.timezone, true);

    await render(
      <template><DTimeShortcutPicker @_itsatrap={{this.itsatrap}} /></template>
    );

    const expected = [
      i18n("time_shortcut.later_today"),
      i18n("time_shortcut.tomorrow"),
      i18n("time_shortcut.later_this_week"),
      i18n("time_shortcut.this_weekend"),
      i18n("time_shortcut.start_of_next_business_week"),
      i18n("time_shortcut.next_month"),
      i18n("time_shortcut.custom"),
      i18n("time_shortcut.none"),
    ];

    const options = findAll("div.tap-tile-grid div.tap-tile-title").map((div) =>
      div.innerText.trim()
    );

    assert.deepEqual(options, expected);
  });

  test("default custom date time is in one hour from now", async function (assert) {
    this.clock = fakeTime(
      "2100-12-11T17:00:00",
      this.currentUser.user_option.timezone,
      true
    );

    await render(
      <template><DTimeShortcutPicker @_itsatrap={{this.itsatrap}} /></template>
    );

    await click("#tap_tile_custom");
    assert.dom("#custom-date > input").hasValue("2100-12-11");
    assert.dom("#custom-time").hasValue("18:00");
  });

  test("reports no time when the custom date is cleared", async function (assert) {
    const onTimeSelected = sinon.spy();

    await render(
      <template>
        <DTimeShortcutPicker
          @_itsatrap={{this.itsatrap}}
          @onTimeSelected={{onTimeSelected}}
        />
      </template>
    );

    await click("#tap_tile_custom");
    await fillIn("#custom-date > input", "");

    assert.deepEqual(onTimeSelected.lastCall.args, ["custom", null]);
  });

  test("shows 'Next Monday' instead of 'Monday' on Sundays", async function (assert) {
    const sunday = "2100-01-24T08:00:00";
    this.clock = fakeTime(sunday, this.currentUser.user_option.timezone, true);

    await render(
      <template><DTimeShortcutPicker @_itsatrap={{this.itsatrap}} /></template>
    );

    assert
      .dom("#tap_tile_start_of_next_business_week .tap-tile-title")
      .hasText("Next Monday");

    assert
      .dom("div#tap_tile_start_of_next_business_week div.tap-tile-date")
      .hasText("Feb 1, 8:00 am");
  });

  test("ignores the keyboard shortcut of a hidden option", async function (assert) {
    const onTimeSelected = sinon.spy();
    const sunday = "2100-01-24T08:00:00";
    this.clock = fakeTime(sunday, this.currentUser.user_option.timezone, true);

    await render(
      <template>
        <DTimeShortcutPicker
          @_itsatrap={{this.itsatrap}}
          @onTimeSelected={{onTimeSelected}}
        />
      </template>
    );

    this.keyboardShortcuts["l w"]();

    assert.true(onTimeSelected.notCalled, "doesn't select 'Later this week'");
  });

  test("the 'Next Month' option points to the first day of the next month", async function (assert) {
    this.clock = fakeTime(
      "2100-01-01T08:00:00",
      this.currentUser.user_option.timezone,
      true
    );

    await render(
      <template><DTimeShortcutPicker @_itsatrap={{this.itsatrap}} /></template>
    );

    assert
      .dom("div#tap_tile_next_month div.tap-tile-date")
      .hasText("Feb 1, 8:00 am");
  });

  test("centres the relative unit caret on its label with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;

    await render(
      <template><DTimeShortcutPicker @_itsatrap={{this.itsatrap}} /></template>
    );
    await click("#tap_tile_custom");

    const unit = dSelect(".custom-relative-wrap .d-select");
    const middle = (element) => {
      const rect = element.getBoundingClientRect();
      return rect.top + rect.height / 2;
    };

    assert.true(
      Math.abs(middle(unit.caretElement()) - middle(unit.labelElement())) < 1,
      "the caret and the unit label share a vertical centre"
    );
  });
});
