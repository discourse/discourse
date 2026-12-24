import { click, currentURL, fillIn, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const TAB = "/admin/features/developers/mcp-server";

const CLIENT = {
  id: 8,
  name: "Registered client",
  client_id: "registered-client",
  registration_type: "pre_registered",
  trust_state: "approved",
  admin_managed: true,
  blocked: false,
  last_seen_at: null,
  authorization_count: 0,
  redirect_uris: ["https://client.example.com/callback"],
};

function mcpPretender(server, helper) {
  server.get("/admin/features/registry.json", () =>
    helper.response({
      adminFeatures: { redirects: [] },
      adminTabSettings: {},
    })
  );
  server.get("/admin/config/site_settings.json", () =>
    helper.response({ site_settings: [] })
  );
  server.get("/admin/mcp/access.json", () =>
    helper.response({
      initial_scope: "mcp:profile:read",
      available_scopes: ["mcp:content:read", "mcp:profile:read"],
      access_rules: [
        {
          group_id: 42,
          group_name: "writers",
          scopes: ["mcp:profile:read"],
          pre_registered: false,
          deletable: true,
        },
      ],
    })
  );
  server.get("/admin/mcp/clients.json", () =>
    helper.response({ clients: [CLIENT], meta: {} })
  );
  server.get("/admin/mcp/clients/8.json", () =>
    helper.response({ client: CLIENT })
  );
  server.get("/admin/mcp/capabilities.json", () =>
    helper.response({
      primitives: ["read", "write"].map((risk) => ({
        id: `tool:${risk}`,
        field_name: `primitive_${risk}`,
        title: risk,
        provider: "core",
        kind: "tool",
        risk,
        required_scopes: ["mcp:content:read"],
        enabled: true,
        available: true,
        emergency_blocked: false,
      })),
    })
  );
  server.get("/admin/mcp/authorizations.json", () =>
    helper.response({
      authorizations: [
        {
          id: 17,
          username: "sam",
          client_name: "Registered client",
          client_id: "registered-client",
          scopes: ["mcp:profile:read"],
          status: "active",
          last_used_at: null,
        },
      ],
      meta: {},
    })
  );
  server.get("/admin/mcp/activity.json", () =>
    helper.response({
      activity: [
        {
          id: 3,
          created_at: "2026-09-22T10:00:00Z",
          method: "tools/call",
          tool: "discourse_topic_list",
          username: "sam",
          outcome: "success",
          duration_ms: 25,
          request_id: "request-current",
        },
      ],
      metrics: {
        tool_calls: 1,
        failed_tool_calls: 0,
        rate_limits: 0,
        p95_latency_ms: 25,
      },
      meta: {},
    })
  );
}

function crumbs() {
  return [
    ...document.querySelectorAll(
      ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
    ),
  ].map((item) => item.textContent.trim());
}

acceptance("Admin - MCP server pages, new navigation off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ mcp_server_enabled: true });
  needs.pretender(mcpPretender);

  test("today's access and client pages stay at their URLs", async function (assert) {
    await visit("/admin/config/mcp/access");
    await click(".admin-mcp__access-section .btn-primary");
    assert.strictEqual(currentURL(), "/admin/config/mcp/access/new");
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

    await click(".back-button");
    assert.strictEqual(currentURL(), "/admin/config/mcp/access");

    await click(".admin-mcp__edit-access-rule");
    assert.strictEqual(currentURL(), "/admin/config/mcp/access/42/edit");

    await visit("/admin/config/mcp/clients");
    await click(".d-table__overview-link");
    assert.strictEqual(currentURL(), "/admin/config/mcp/clients/8");

    await click(".admin-mcp__edit-client");
    assert.strictEqual(currentURL(), "/admin/config/mcp/clients/8/edit");
  });

  test("today's capabilities, authorizations and activity pages stay", async function (assert) {
    await visit("/admin/config/mcp/capabilities");
    assert.strictEqual(currentURL(), "/admin/config/mcp/capabilities");
    assert.dom(".admin-mcp__primitives-section").exists();

    await visit("/admin/config/mcp/authorizations");
    assert.strictEqual(currentURL(), "/admin/config/mcp/authorizations");
    assert.dom(".admin-mcp__authorizations-table").includesText("sam");

    await visit("/admin/config/mcp/activity");
    assert.strictEqual(currentURL(), "/admin/config/mcp/activity");
    assert
      .dom(".admin-mcp__activity-table")
      .includesText("discourse_topic_list");
  });

  test("the pages under the tabs are not found", async function (assert) {
    await visit(`${TAB}/access/new`);
    assert.dom(".admin-mcp__access-form").doesNotExist();

    await visit(`${TAB}/oauth-clients/8`);
    assert.dom(".admin-mcp__edit-client").doesNotExist();
  });
});

acceptance("Admin - MCP server pages, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true, mcp_server_enabled: true });
  needs.pretender(mcpPretender);

  test("the Access tab lists access in place; add and edit open under it", async function (assert) {
    await visit(`${TAB}/access`);
    assert.dom(".admin-mcp__access-section").exists("the list is in the tab");
    assert.dom(".admin-mcp__edit-access-rule").exists();

    await click(".d-page-header .btn-primary");
    assert.strictEqual(currentURL(), `${TAB}/access/new`);
    assert.dom(".admin-mcp__access-form").exists();
    assert.deepEqual(crumbs(), ["Admin", "Developer", "MCP server", "Access"]);

    await click(".back-button");
    assert.strictEqual(currentURL(), `${TAB}/access`, "back is the tab");

    await click(".admin-mcp__edit-access-rule");
    assert.strictEqual(currentURL(), `${TAB}/access/42/edit`);
    assert.dom(".admin-mcp__access-form").exists();
  });

  test("the OAuth clients tab lists clients in place; a client opens under it", async function (assert) {
    await visit(`${TAB}/oauth-clients`);
    assert
      .dom(".d-table__overview-link")
      .hasAttribute("href", `${TAB}/oauth-clients/8`);

    await click(".d-table__overview-link");
    assert.strictEqual(currentURL(), `${TAB}/oauth-clients/8`);
    assert.deepEqual(crumbs(), [
      "Admin",
      "Developer",
      "MCP server",
      "OAuth clients",
    ]);
    assert.dom(".d-breadcrumbs").exists({ count: 1 });

    await click(".admin-mcp__edit-client");
    assert.strictEqual(currentURL(), `${TAB}/oauth-clients/8/edit`);
    assert.dom(".admin-mcp__edit-client-form").exists();

    await click(".back-button");
    assert.strictEqual(currentURL(), `${TAB}/oauth-clients/8`);

    await click(".back-button");
    assert.strictEqual(currentURL(), `${TAB}/oauth-clients`, "back is the tab");
  });

  test("the Capabilities, Authorizations and Activity tabs show today's pages in place", async function (assert) {
    await visit(`${TAB}/capabilities`);
    assert.strictEqual(currentURL(), `${TAB}/capabilities`);
    assert.dom(".admin-mcp .admin-mcp__primitives-section").exists();

    await visit(`${TAB}/authorizations`);
    assert.strictEqual(currentURL(), `${TAB}/authorizations`);
    assert
      .dom(".admin-mcp .admin-mcp__authorizations-table")
      .includesText("sam");

    await visit(`${TAB}/activity`);
    assert.strictEqual(currentURL(), `${TAB}/activity`);
    assert
      .dom(".admin-mcp .admin-mcp__activity-table")
      .includesText("discourse_topic_list");
  });

  test("the lists have the shared filter row, with a reset", async function (assert) {
    await visit(`${TAB}/capabilities`);
    assert.dom(".admin-mcp__primitive-filters").doesNotExist();
    await select(".admin-mcp__filter-impact", "write");
    assert.dom(".admin-mcp__primitive").exists({ count: 1 });
    await click(".d-filter-controls__reset");
    assert.dom(".admin-mcp__primitive").exists({ count: 2 });

    await visit(`${TAB}/oauth-clients`);
    await fillIn(".d-filter-controls__input", "nothing");
    await click(".d-filter-controls__reset");
    assert.dom(".d-filter-controls__input").hasValue("");

    await visit(`${TAB}/activity`);
    assert.dom(".d-page-header .db-date-range__trigger").exists();
    assert.dom(".admin-mcp__activity-filters").doesNotExist();
    await select(".d-filter-controls__dropdown", "error");
    await click(".d-filter-controls__reset");
    assert.dom(".d-filter-controls__dropdown").hasValue("all");
  });

  test("empty lists only mention a filter when there is one", async function (assert) {
    pretender.get("/admin/mcp/authorizations.json", () =>
      response({ authorizations: [], meta: {} })
    );
    pretender.get("/admin/mcp/activity.json", () =>
      response({ activity: [], metrics: {}, meta: {} })
    );

    await visit(`${TAB}/authorizations`);
    assert
      .dom(".admin-mcp")
      .includesText(i18n("admin.config.mcp.authorizations.none"));
    await fillIn(".d-filter-controls__input", "nothing");
    assert
      .dom(".admin-mcp")
      .includesText(i18n("admin.config.mcp.authorizations.empty"));

    await visit(`${TAB}/activity`);
    assert
      .dom(".admin-mcp__activity-table")
      .includesText(i18n("admin.config.mcp.activity.none"));
    await select(".d-filter-controls__dropdown", "error");
    assert
      .dom(".admin-mcp__activity-table")
      .includesText(i18n("admin.config.mcp.activity.empty"));
  });

  test("new client opens under the tab", async function (assert) {
    await visit(`${TAB}/oauth-clients`);
    await click(".d-page-header .btn-primary");
    assert.strictEqual(currentURL(), `${TAB}/oauth-clients/new`);
    assert.dom(".admin-mcp__client-presets").exists();
  });

  test("today's URLs open the tabs and the pages under them", async function (assert) {
    await visit("/admin/config/mcp/access");
    assert.strictEqual(currentURL(), `${TAB}/access`);

    await visit("/admin/config/mcp/access/42/edit");
    assert.strictEqual(currentURL(), `${TAB}/access/42/edit`);

    await visit("/admin/config/mcp/clients");
    assert.strictEqual(currentURL(), `${TAB}/oauth-clients`);

    await visit("/admin/config/mcp/clients/8/edit");
    assert.strictEqual(currentURL(), `${TAB}/oauth-clients/8/edit`);

    await visit("/admin/config/mcp/capabilities");
    assert.strictEqual(currentURL(), `${TAB}/capabilities`);

    await visit("/admin/config/mcp/authorizations");
    assert.strictEqual(currentURL(), `${TAB}/authorizations`);

    await visit("/admin/config/mcp/activity");
    assert.strictEqual(currentURL(), `${TAB}/activity`);
  });
});
