import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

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
