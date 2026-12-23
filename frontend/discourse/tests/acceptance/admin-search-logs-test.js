import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

acceptance("Admin - Search Logs", function (needs) {
  needs.user();

  // parity: logs.search-logs.list
  test("show search logs", async function (assert) {
    await visit("/admin/logs/search_logs");

    assert.dom("table.search-logs-list.grid").exists("has the div class");

    assert
      .dom(".search-logs-list .admin-list-item .col")
      .exists("has a list of search logs");

    await click(".term a");

    assert.dom(".search-logs-filter").exists("shows the search log term page");
  });

  // parity: logs.search-logs.filters-in-url
  test("keeps the period and search type in the URL", async function (assert) {
    pretender.get("/admin/logs/search_logs.json", (request) => {
      assert.step(
        `${request.queryParams.period}/${request.queryParams.search_type}`
      );
      return response([]);
    });

    await visit("/admin/logs/search_logs?period=weekly&searchType=header");
    assert.verifySteps(["weekly/header"]);

    await selectKit(".search-logs-filter").expand();
    await selectKit(".search-logs-filter").selectRowByValue("full_page");

    assert.verifySteps(["weekly/full_page"]);
    assert.strictEqual(
      currentURL(),
      "/admin/logs/search_logs?period=weekly&searchType=full_page"
    );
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
