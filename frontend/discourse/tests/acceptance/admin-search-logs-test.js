import { click, currentURL, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("Admin - Search Logs", function (needs) {
  needs.user();

  test("show search logs", async function (assert) {
    await visit("/admin/logs/search_logs");

    assert
      .dom(".search-logs-list.d-table .admin-list-item .d-table__cell")
      .exists("has a list of search logs");

    await click(".term a");

    assert.dom(".search-logs-filter").exists("shows the search log term page");
  });

  // parity: logs.search-logs.human-only
  test("offers searches by people once crawlers are told apart", async function (assert) {
    this.siteSettings.improved_crawler_detection = true;
    await visit("/admin/logs/search_logs");
    const filter = selectKit(".search-logs-filter");
    await filter.expand();

    assert.true(filter.rowByValue("human_only").exists());
  });
});

acceptance(
  "Admin - Search Logs with the new select controls",
  function (needs) {
    const TYPE = ".search-logs-filter";
    const PERIOD = ".admin-title .d-select-period";

    needs.user();
    needs.settings({
      enable_new_select_controls: true,
      improved_crawler_detection: false,
    });

    for (const [page, url, extra] of [
      ["list", "/admin/logs/search_logs", []],
      [
        "term",
        "/admin/logs/search_logs/term?term=ruby",
        ["click_through_only"],
      ],
    ]) {
      test(`on the ${page} page, the search type and the period are selects that filter the logs`, async function (assert) {
        await visit(url);

        assert.dom(TYPE).doesNotHaveClass("--typeahead");
        assert
          .dom(TYPE)
          .hasAttribute(
            "aria-label",
            i18n("admin.logs.search_logs.search_type")
          );
        assert.dSelect(TYPE).hasValue("all");

        await dSelect(TYPE).open();
        assert
          .dSelect(TYPE)
          .hasOptions([
            "all",
            "non_staff_only",
            "header",
            "full_page",
            ...extra,
          ]);
        await dSelect(TYPE).close();

        await dSelect(TYPE).select("header");
        assert.true(currentURL().includes("searchType=header"));

        await triggerKeyEvent(TYPE, "keydown", "Backspace");
        await triggerKeyEvent(TYPE, "keydown", "Delete");
        assert.dSelect(TYPE).hasValue("header", "keys keep it");

        assert.dSelect(PERIOD).hasValue("yearly");

        await dSelect(PERIOD).select("monthly");
        assert.true(currentURL().includes("period=monthly"));
      });
    }
  }
);
