import { click, currentURL, visit, waitUntil } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const TAB = "/admin/features/analytics/dashboard/highlights";
const EMBED = ".admin-feature-tab__page-embed";
const PINNED =
  ".sidebar-section[data-section-name='admin-root'] [data-link-name='admin_dashboard']";

function dashboard(needs) {
  let requests;

  needs.hooks.beforeEach(() => {
    requests = [];
  });
  needs.pretender((server, helper) => {
    server.get("/admin/dashboard.json", () =>
      helper.response({
        sections: [{ id: "reports" }],
        configuration: { sections: [{ id: "reports", visible: true }] },
        problems: [],
      })
    );
    server.get("/admin/dashboard/sections/reports.json", (request) => {
      requests.push(request.queryParams);
      return helper.response({ id: "reports", data: { items: [] } });
    });
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });

  return () => requests;
}

acceptance("Admin - Dashboard feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  dashboard(needs);

  test("the dashboard stays at /admin, and the tab is not found", async function (assert) {
    await visit("/admin?range=last_7_days");

    assert.strictEqual(currentURL(), "/admin?range=last_7_days");
    assert.dom(".db-main").exists();
    assert.dom(".db-actions").doesNotExist("its header has the date range");

    await visit(TAB);

    assert.dom(".page-not-found").exists();
    assert.dom(".db-main").doesNotExist();
  });
});

acceptance("Admin - Dashboard feature, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  const requests = dashboard(needs);

  test("the Dashboard tab shows the dashboard in place", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(`${EMBED} .db-main`).exists();
    assert
      .dom(`${EMBED} .db-actions .db-date-range__trigger`)
      .hasText(i18n("date_range_picker.presets.last_30_days"));
    assert
      .dom(`${EMBED} .d-page-header`)
      .doesNotExist("the feature's header is the page's");
    assert.dom(".admin-feature-tab__legacy").doesNotExist();
    assert
      .dom(PINNED)
      .hasClass("active", "the pinned Dashboard link is lit")
      .hasAttribute("href", "/admin/dashboard");
  });

  test("the date range is in the tab's URL", async function (assert) {
    await visit(
      `${TAB}?range=custom&start_date=2026-03-01&end_date=2026-03-31`
    );

    await waitUntil(() => requests().length === 1, {
      timeoutMessage: "loads the range in the URL",
    });
    assert.deepEqual(requests().at(-1), {
      start_date: "2026-03-01",
      end_date: "2026-03-31",
    });
    assert.dom(`${EMBED} .db-date-range__trigger`).includesText("Mar 1");

    await click(".db-date-range__trigger");
    await click(".d-date-range-picker__preset");

    assert.strictEqual(currentURL(), `${TAB}?range=last_7_days`);
    await waitUntil(() => requests().length === 2, {
      timeoutMessage: "loads the new range",
    });

    await click(".db-date-range__trigger");
    await click(".d-date-range-picker__preset:nth-child(2)");

    assert.strictEqual(currentURL(), TAB, "the default range stays out");
  });

  test("/admin/dashboard opens the tab, with its date range", async function (assert) {
    await visit("/admin/dashboard?range=last_year");

    assert.strictEqual(currentURL(), `${TAB}?range=last_year`);
    assert
      .dom(`${EMBED} .db-date-range__trigger`)
      .hasText(i18n("date_range_picker.presets.last_year"));
  });
});

acceptance(
  "Admin - Dashboard feature, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    dashboard(needs);

    test("moderators keep /admin/dashboard, and can open the tab", async function (assert) {
      await visit("/admin/dashboard");

      assert.strictEqual(currentURL(), "/admin/dashboard");
      assert.dom(".db-main").exists();
      assert.dom(PINNED).hasClass("active");

      await visit(TAB);

      assert.dom(`${EMBED} .db-main`).exists();
      assert.dom(PINNED).hasClass("active");
    });
  }
);
