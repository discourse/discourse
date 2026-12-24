import { click, currentURL, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

const TYPE = ".search-logs-filters .d-filter-controls__dropdown";
const DATES = ".db-date-range__trigger";

acceptance("Admin - Search Logs", function (needs) {
  needs.user();

  test("show search logs", async function (assert) {
    await visit("/admin/logs/search_logs");

    assert
      .dom(".search-logs-list.d-table .admin-list-item .d-table__cell")
      .exists("has a list of search logs");

    await click(".term a");

    assert.dom(TYPE).exists("shows the search log term page");
  });

  // parity: logs.search-logs.human-only
  test("offers searches by people once crawlers are told apart", async function (assert) {
    this.siteSettings.improved_crawler_detection = true;
    await visit("/admin/logs/search_logs");

    assert.dom(`${TYPE} option[value=human_only]`).exists();
  });
});

acceptance(
  "Admin - Search Logs with the new select controls",
  function (needs) {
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
      test(`on the ${page} page, the search type is a select and the dates a button, and both filter the logs`, async function (assert) {
        await visit(url);

        assert.dom(TYPE).doesNotHaveClass("--typeahead");
        assert
          .dom(TYPE)
          .hasAttribute(
            "aria-label",
            i18n("admin.logs.search_logs.types.all_search_types")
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

        await click(".d-filter-controls__reset");
        assert.false(currentURL().includes("searchType="));

        assert.dom(DATES).hasText(i18n("date_range_picker.presets.last_year"));
        await click(DATES);
        await click(".d-date-range-picker__preset:nth-child(4)");
        assert.true(currentURL().includes("period=monthly"));

        await visit(
          `${url}${url.includes("?") ? "&" : "?"}startDate=2026-01-05&endDate=2026-01-07`
        );
        assert.dom(DATES).hasText("Jan 5, 2026 – Jan 7, 2026");
      });
    }
  }
);
