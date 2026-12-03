import { click, currentURL, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Search Logs", function (needs) {
  needs.user();

  test("show search logs", async function (assert) {
    await visit("/admin/logs/search_logs");

    assert.dom("table.search-logs-list.grid").exists("has the div class");

    assert
      .dom(".search-logs-list .admin-list-item .col")
      .exists("has a list of search logs");

    await click(".term a");

    assert.dom(".search-logs-filter").exists("shows the search log term page");
  });
});

acceptance(
  "Admin - Search Logs with the new select controls",
  function (needs) {
    const TYPE = ".search-logs-filter";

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
      test(`on the ${page} page, the search type is a static select that filters the logs`, async function (assert) {
        await visit(url);

        assert.dom(TYPE).hasAttribute("role", "combobox");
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
      });

      test(`on the ${page} page, the period is picked with the period select`, async function (assert) {
        const PERIOD = ".admin-title .d-select-period";
        await visit(url);

        assert.dom(".admin-title .select-kit").doesNotExist();
        assert.dSelect(PERIOD).hasValue("yearly");

        await dSelect(PERIOD).select("monthly");
        assert.true(currentURL().includes("period=monthly"));
        assert.dSelect(PERIOD).hasValue("monthly");
      });
    }
  }
);
