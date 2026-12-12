import EmberObject from "@ember/object";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import UserDateOfBirthInput from "discourse/plugins/discourse-cakeday/discourse/connectors/user-custom-preferences/user-date-of-birth-input";

module("Integration | Component | UserDateOfBirthInput", function (hooks) {
  setupRenderingTest(hooks);

  test("shows the birthdate and records changes", async function (assert) {
    this.siteSettings.cakeday_birthday_enabled = true;
    const model = EmberObject.create({ birthdate: "1904-03-05" });

    await render(
      <template><UserDateOfBirthInput @model={{model}} /></template>
    );

    const month = selectKit(".controls .combo-box:first-child");
    const day = selectKit(".controls .combo-box:last-child");
    assert.strictEqual(month.header().value(), "3", "shows the month");
    assert.strictEqual(day.header().value(), "5", "shows the day");

    await day.expand();
    await day.selectRowByValue("17");

    assert.strictEqual(
      model.date_of_birth,
      "1904-3-17",
      "records the new birthdate"
    );

    await month.expand();
    await month.selectRowByValue(11);

    assert.strictEqual(model.date_of_birth, "1904-11-17");
  });

  test("the new select controls record and clear the birthdate", async function (assert) {
    this.siteSettings.cakeday_birthday_enabled = true;
    this.siteSettings.enable_new_select_controls = true;
    const model = EmberObject.create({ birthdate: "1904-03-05" });

    await render(
      <template><UserDateOfBirthInput @model={{model}} /></template>
    );

    const month = dSelect(".date-of-birth-month");
    const day = dSelect(".date-of-birth-day");
    assert.dom(".combo-box").doesNotExist("replaces the old selects");
    assert.dSelect(".date-of-birth-month").hasLabel("March");
    assert.dSelect(".date-of-birth-day").hasLabel("5");
    assert
      .dom(".date-of-birth-month [role='combobox']")
      .hasAria("label", i18n("user.date_of_birth.month"));
    assert
      .dom(".date-of-birth-day [role='combobox']")
      .hasAria("label", i18n("user.date_of_birth.day"));

    await day.select("17");
    assert.strictEqual(model.date_of_birth, "1904-3-17", "records the day");

    await month.select(11);
    assert.strictEqual(model.date_of_birth, "1904-11-17", "records the month");

    await day.clear();
    assert.strictEqual(
      model.date_of_birth,
      "",
      "holds no date while a part is missing"
    );
  });

  test("offers only the days of the picked month", async function (assert) {
    this.siteSettings.cakeday_birthday_enabled = true;
    const model = EmberObject.create({ birthdate: "1904-01-31" });

    await render(
      <template><UserDateOfBirthInput @model={{model}} /></template>
    );

    const month = selectKit(".controls .combo-box:first-child");
    const day = selectKit(".controls .combo-box:last-child");

    await month.expand();
    await month.selectRowByValue(6);
    assert.strictEqual(model.date_of_birth, "", "June has no 31st");
    assert.strictEqual(day.header().value(), null, "so no day is held");

    await day.expand();
    assert.strictEqual(day.rows().length, 30);
    await day.selectRowByValue("30");
    assert.strictEqual(model.date_of_birth, "1904-6-30");

    await month.expand();
    await month.selectRowByValue(2);
    await day.expand();
    assert.strictEqual(day.rows().length, 29, "February has its leap day");
  });

  test("the new select controls offer only the days of the picked month", async function (assert) {
    this.siteSettings.cakeday_birthday_enabled = true;
    this.siteSettings.enable_new_select_controls = true;
    const model = EmberObject.create({ birthdate: "1904-01-31" });

    await render(
      <template><UserDateOfBirthInput @model={{model}} /></template>
    );

    const month = dSelect(".date-of-birth-month");
    const day = dSelect(".date-of-birth-day");

    await month.select(6);
    assert.strictEqual(model.date_of_birth, "", "June has no 31st");
    assert.dSelect(".date-of-birth-day").hasNoSelection("so no day is held");

    await day.select("30");
    assert.strictEqual(model.date_of_birth, "1904-6-30");

    await month.select(2);
    await day.search("3");
    assert
      .dSelect(".date-of-birth-day")
      .hasOptions(["3", "13", "23"], "February has no 30th or 31st");
    await day.search("29");
    await day.select("29");
    assert.strictEqual(model.date_of_birth, "1904-2-29", "the leap day");

    await month.clear();
    await day.search("31");
    assert
      .dSelect(".date-of-birth-day")
      .hasOptions(["31"], "every day without a month");
  });
});
