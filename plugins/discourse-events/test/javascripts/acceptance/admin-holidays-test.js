import { click, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

/** Stubs the plugin's admin page and Canada's holidays. */
function holidaysPretender(server, helper) {
  server.get("/admin/plugins/discourse-events.json", () => {
    return helper.response({
      id: "discourse-events",
      name: "discourse-events",
      enabled: true,
      has_settings: true,
      humanized_name: "Events",
      is_discourse_owned: true,
      admin_route: {
        label: "discourse_events.title",
        location: "discourse-events",
        use_new_show_route: true,
      },
    });
  });

  server.get("/admin/discourse-calendar/holiday-regions/ca/holidays", () => {
    return helper.response({
      holidays: [
        { date: "2022-01-01", name: "New Year's Day" },
        { date: "2022-04-15", name: "Good Friday" },
      ],
    });
  });
}

acceptance("Admin - Events - Holidays", function (needs) {
  needs.user();
  needs.settings({
    discourse_events_enabled: true,
    available_locales: [{ name: "English", value: "en" }],
  });

  needs.pretender((server, helper) => {
    holidaysPretender(server, helper);

    server.post("/admin/discourse-calendar/holidays/disable", () => {
      return helper.response({ success: "OK" });
    });

    server.delete("/admin/discourse-calendar/holidays/enable", () => {
      return helper.response({ success: "OK" });
    });
  });

  // parity: plugin-events.holidays.viewing-holidays-selected-region
  test("viewing holidays for a selected region", async (assert) => {
    const regions = selectKit(".region-input");

    await visit("/admin/plugins/discourse-events");

    assert
      .dom(".admin-plugin-config-page__top-nav-item")
      .exists({ count: 2 }, "it renders Settings and Holidays tabs");
    assert
      .dom(".admin-plugin-config-page__top-nav-item.active")
      .hasTextContaining("Holidays", "it lands on the Holidays tab by default");
    await regions.expand();
    await regions.selectRowByValue("ca");
    await settled();

    assert
      .dom(".admin-holidays-list")
      .includesText("New Year's Day", "it displays holiday names");
    assert
      .dom(".admin-holidays-list")
      .includesText("Good Friday", "it displays holiday names");

    assert
      .dom(".admin-holidays-list")
      .includesText("2022-01-01", "it displays holiday dates");
    assert
      .dom(".admin-holidays-list")
      .includesText("2022-04-15", "it displays holiday dates");
  });

  // parity: plugin-events.holidays.disabling-enabling-holiday
  test("disabling and enabling a holiday", async (assert) => {
    const regions = selectKit(".region-input");

    await visit("/admin/plugins/discourse-events");
    await regions.expand();
    await regions.selectRowByValue("ca");
    await settled();

    await click("table tbody tr button");
    assert
      .dom("table tbody tr")
      .hasClass(
        "--disabled",
        "after clicking the disable button, it adds a .--disabled CSS class"
      );

    await click("table tr.--disabled button");
    assert
      .dom("table tbody tr")
      .doesNotHaveClass(
        "--disabled",
        "after clicking the enable button, it removes the .--disabled CSS class"
      );
  });
});

acceptance("Admin - Events - Holidays | new select controls", function (needs) {
  needs.user();
  needs.settings({
    discourse_events_enabled: true,
    enable_new_select_controls: true,
  });
  needs.pretender(holidaysPretender);

  test("picks a region, without a None option, and lists its holidays", async function (assert) {
    await visit("/admin/plugins/discourse-events");
    const regions = dSelect(".region-input");

    assert
      .dSelect(regions)
      .hasAccessibleName(i18n("discourse_events.region.title"));

    await regions.open();

    assert.strictEqual(
      regions.options()[0].value,
      "ar",
      "the first region, not None"
    );

    await regions.select("ca");

    assert.dom(".admin-holidays-list").includesText("New Year's Day");
  });
});
