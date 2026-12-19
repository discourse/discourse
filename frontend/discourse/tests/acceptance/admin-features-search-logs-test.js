import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

const TAB = "/admin/features/moderation/logs-and-screening/search-logs";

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
        adminFeatures: { features: [], tabs: [], redirects: [] },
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

    await selectKit(".search-logs-filter").expand();
    await selectKit(".search-logs-filter").selectRowByValue("header");

    assert.deepEqual(requests, ["yearly/all", "yearly/header"]);
    assert.strictEqual(currentURL(), `${TAB}?searchType=header`);
  });

  test("a link with today's filters opens the tab filtered", async function (assert) {
    await visit(`${TAB}?period=weekly&searchType=full_page`);

    assert.deepEqual(requests, ["weekly/full_page"]);
    assert.strictEqual(
      selectKit(".search-logs-filter").header().value(),
      "full_page"
    );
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
    });
  }
);
