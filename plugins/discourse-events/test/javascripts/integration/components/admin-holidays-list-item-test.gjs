import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AdminHolidaysListItem from "discourse/plugins/discourse-events/discourse/components/admin-holidays-list-item";

module("Integration | Component | AdminHolidaysListItem", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-events.holidays.item.holiday-disabled-displays-enable-button
  test("when a holiday is disabled, it displays an enable button and adds a disabled CSS class", async function (assert) {
    this.holiday = {
      date: "2022-01-01",
      name: "New Year's Day",
      disabled: true,
    };
    this.region_code = "sg";

    await render(
      <template>
        <AdminHolidaysListItem
          @holiday={{this.holiday}}
          @isHolidayDisabled={{this.holiday.disabled}}
          @region_code={{this.region_code}}
        />
      </template>
    );

    assert.dom("button").hasText("Enable", "it displays an enable button");
    assert.dom("tr").hasClass("--disabled", "it adds a '--disabled' CSS class");
  });

  // parity: plugin-events.holidays.item.holiday-enabled-displays-disable-button
  test("when a holiday is enabled, it displays a disable button and does not add a disabled CSS class", async function (assert) {
    this.holiday = {
      date: "2022-01-01",
      name: "New Year's Day",
      disabled: false,
    };
    this.region_code = "au";

    await render(
      <template>
        <AdminHolidaysListItem
          @holiday={{this.holiday}}
          @isHolidayDisabled={{this.holiday.disabled}}
          @region_code={{this.region_code}}
        />
      </template>
    );

    assert.dom("button").hasText("Disable", "it displays a disable button");
    assert
      .dom("tr")
      .doesNotHaveClass(
        "--disabled",
        "it does not add a '--disabled' CSS class"
      );
  });
});
