import { click, currentURL, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const TAB = "/admin/features/moderation/logs-and-screening/search-logs";
const TYPE = ".admin-feature-tab .d-filter-controls__dropdown";

function searchLogs(needs, requests) {
  needs.pretender((server, helper) => {
    server.get("/admin/logs/search_logs.json", (request) => {
      requests.push(
        `${request.queryParams.period}/${request.queryParams.search_type}`
      );
      return helper.response([
        { term: "ruby", searches: 12, ctr: 50 },
        { term: "ember", searches: 3, ctr: 0 },
      ]);
    });
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance("Admin - Search logs feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  searchLogs(needs, []);

  test("today's search logs page stays", async function (assert) {
    await visit("/admin/logs/search_logs?period=weekly");

    assert.strictEqual(currentURL(), "/admin/logs/search_logs?period=weekly");
    assert.dom(".search-logs-list .admin-list-item").exists({ count: 2 });
    assert.dom(".admin-feature-tab").doesNotExist();
  });
});

acceptance("Admin - Search logs feature, new navigation on", function (needs) {
  const requests = [];

  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  needs.hooks.beforeEach(() => (requests.length = 0));
  searchLogs(needs, requests);

  test("the Search logs tab lists the terms in place, filters in its URL", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom(
        ".admin-feature-tab[data-tab-id='search-logs'] .search-logs-list .admin-list-item"
      )
      .exists({ count: 2 });
    assert.deepEqual(requests, ["yearly/all"]);

    await select(TYPE, "header");

    assert.deepEqual(requests, ["yearly/all", "yearly/header"]);
    assert.strictEqual(currentURL(), `${TAB}?searchType=header`);
  });

  test("a link with today's filters opens the tab filtered", async function (assert) {
    await visit(`${TAB}?period=weekly&searchType=full_page`);

    assert.deepEqual(requests, ["weekly/full_page"]);
    assert.dom(TYPE).hasValue("full_page");
    assert
      .dom(".d-page-header .db-date-range__trigger")
      .hasText(i18n("date_range_picker.presets.last_7_days"));

    await click(".admin-feature-tab .d-filter-controls__reset");
    assert.strictEqual(requests.at(-1), "weekly/all", "the dates stay");
  });

  test("a term opens today's term page", async function (assert) {
    await visit(TAB);
    await click(".search-logs-list .term a");

    assert.true(
      currentURL().startsWith("/admin/logs/search_logs/term?"),
      currentURL()
    );
  });

  test("today's search logs URL opens the tab, keeping the filters", async function (assert) {
    await visit("/admin/logs/search_logs?period=weekly&searchType=header");

    assert.strictEqual(currentURL(), `${TAB}?period=weekly&searchType=header`);
    assert.deepEqual(requests, ["weekly/header"]);
    assert.dom(".admin-feature-tab .search-logs-list").exists();
  });
});

acceptance(
  "Admin - Search logs feature, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    searchLogs(needs, []);

    test("the tab lists the terms in place, and today's URL stays", async function (assert) {
      await visit(TAB);

      assert.dom(".admin-feature-tab .search-logs-list").exists();

      await visit("/admin/logs/search_logs");

      assert.strictEqual(currentURL(), "/admin/logs/search_logs");
      assert.dom(".search-logs-title").exists();
    });
  }
);
