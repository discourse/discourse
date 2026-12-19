import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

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
      adminFeatures: { features: [], tabs: [], redirects: [] },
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

    await click(".admin-mcp__access-section .btn-primary");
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

  test("new client opens under the tab", async function (assert) {
    await visit(`${TAB}/oauth-clients`);
    await click(".admin-mcp .d-page-subheader .btn-primary");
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
  });
});
