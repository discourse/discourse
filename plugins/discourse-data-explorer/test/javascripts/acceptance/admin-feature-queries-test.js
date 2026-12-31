import { findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function stubQueries(server, helper) {
  server.get("/admin/plugins/discourse-data-explorer.json", () =>
    helper.response({
      id: "discourse-data-explorer",
      name: "discourse-data-explorer",
      enabled: true,
      has_settings: true,
      humanized_name: "Data Explorer",
      is_discourse_owned: true,
      admin_route: {
        label: "explorer.title",
        location: "discourse-data-explorer",
        use_new_show_route: true,
      },
    })
  );
  server.get("/admin/plugins/discourse-data-explorer/queries/tags.json", () =>
    helper.response([])
  );
  server.get("/admin/plugins/discourse-data-explorer/schema.json", () =>
    helper.response({})
  );
  server.get("/admin/plugins/discourse-data-explorer/groups.json", () =>
    helper.response([])
  );
  server.get("/api/data-explorer/queries", () =>
    helper.response({
      data: [
        {
          type: "queries",
          id: "1",
          attributes: { name: "Initial query", description: "", tags: [] },
          relationships: { user: { data: null }, groups: { data: [] } },
        },
      ],
    })
  );
  server.get("/admin/features/registry.json", () =>
    helper.response({
      adminFeatures: { redirects: [] },
      adminTabSettings: {},
    })
  );
}

// As config/admin_features.yml places it.
function addDataExplorerFeature() {
  addAdminFeature({
    section: "analytics",
    item: {
      id: "data-explorer",
      name: "Data explorer",
      icon: "chart-line",
      plugin: "discourse-data-explorer",
    },
    tabs: [
      {
        id: "queries",
        name: "Queries",
        route: "adminPlugins.show.explorer",
        routeModels: ["discourse-data-explorer"],
        href: "/admin/plugins/discourse-data-explorer/queries",
        plugin: "discourse-data-explorer",
      },
      { id: "settings", name: "Settings", settings: ["data_explorer_enabled"] },
    ],
  });
}

acceptance("Data explorer queries, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ data_explorer_enabled: true, admin_new_navigation: true });
  needs.pretender(stubQueries);

  test("the Queries tab's page sits in the feature's tab layout", async function (assert) {
    addDataExplorerFeature();

    await visit("/admin/plugins/discourse-data-explorer/queries");

    assert
      .dom(
        ".admin-feature-item[data-feature-id='data-explorer'] .admin-feature-item__tab[data-tab-id='queries'] a"
      )
      .hasClass("active", "the feature's tabs sit above the page");
    assert
      .dom(
        ".admin-feature-item > .admin-feature-tab > .admin-feature-tab__page-embed.--own-page .recent-queries"
      )
      .exists("the tab's own page is embedded like core tabs' pages");
  });

  test("the Queries tab's page is titled by its tab and feature", async function (assert) {
    addDataExplorerFeature();

    await visit("/admin/plugins/discourse-data-explorer/queries");

    assert.true(
      document.title.startsWith("Queries - Data explorer - Admin - "),
      document.title
    );
    assert.strictEqual(
      this.owner.lookup("service:document-title").pageTitle,
      "Data explorer",
      "the phone's header names the feature"
    );
  });

  test("a page naming the tab itself names it once in its breadcrumbs", async function (assert) {
    addDataExplorerFeature();

    await visit("/admin/plugins/discourse-data-explorer/queries/new");

    assert.deepEqual(
      findAll(".d-breadcrumbs__link")
        .slice(-2)
        .map((crumb) => crumb.textContent.trim()),
      ["Data explorer", "Queries"]
    );
  });
});

acceptance("Data explorer queries, new navigation off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ data_explorer_enabled: true });
  needs.pretender(stubQueries);

  test("the Queries page keeps today's layout", async function (assert) {
    addDataExplorerFeature();

    await visit("/admin/plugins/discourse-data-explorer/queries");

    assert.dom(".recent-queries").exists();
    assert.dom(".admin-feature-item").doesNotExist();
    assert.dom(".admin-feature-tab__page-embed").doesNotExist();
    assert.true(
      document.title.includes("Data Explorer - Plugins - Admin - "),
      document.title
    );
  });
});
