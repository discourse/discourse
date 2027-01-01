import {
  click,
  currentURL,
  fillIn,
  find,
  findAll,
  select,
  visit,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import form from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import stubIntersectionObserver from "discourse/tests/helpers/stub-intersection-observer";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  disableLoadMoreObserver,
  enableLoadMoreObserver,
} from "discourse/ui-kit/d-load-more";
import { i18n } from "discourse-i18n";

const refreshedClientName = "Updated client";
const invalidRedirectUri = "https://";
const refused = () => response(422, { errors: ["Not allowed"] });

acceptance("Admin - MCP", function (needs) {
  let savedAccessRule;
  let emergencyBlockRequests;
  let refreshClientRequests;
  let setupComplete;
  let activityMetrics;
  let activityRecords;
  let activityRequests;
  let authorizationRequests;
  let clientRequests;
  let savedPrimitiveIds;
  let editableClient;
  let clientName;
  let authorizationClientName;

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => {
    savedAccessRule = null;
    emergencyBlockRequests = [];
    refreshClientRequests = [];
    setupComplete = true;
    clientName = "Example client";
    authorizationClientName = "Example assistant";
    activityMetrics = {
      tool_calls: 2,
      failed_tool_calls: 1,
      rate_limits: 0,
      p95_latency_ms: 25,
    };
    activityRecords = [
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
    ];
    activityRequests = [];
    authorizationRequests = [];
    clientRequests = [];
    savedPrimitiveIds = null;
    editableClient = {
      id: 8,
      name: "Registered client",
      client_id: "registered-client",
      registration_type: "pre_registered",
      trust_state: "approved",
      admin_managed: true,
      redirect_uris: ["https://client.example.com/callback?audience=one,two"],
    };
  });

  needs.pretender((server, helper) => {
    server.post("/admin/mcp/clients.json", (request) => {
      const data = new URLSearchParams(request.requestBody);
      editableClient = {
        ...editableClient,
        name: data.get("client[name]"),
        client_id: data.get("client[client_id]"),
        redirect_uris: data.getAll("client[redirect_uris][]"),
      };
      return helper.response({ client: editableClient });
    });
    server.get("/admin/mcp/clients/8.json", () =>
      helper.response({ client: editableClient })
    );
    server.put("/admin/mcp/clients/8.json", (request) => {
      const data = new URLSearchParams(request.requestBody);
      if (data.getAll("client[redirect_uris][]").includes(invalidRedirectUri)) {
        return helper.response(422, { errors: ["Redirect URIs is invalid"] });
      }
      editableClient = {
        ...editableClient,
        admin_managed: true,
        ...(data.has("client[name]") && { name: data.get("client[name]") }),
        ...(data.has("client[redirect_uris][]") && {
          redirect_uris: data.getAll("client[redirect_uris][]"),
        }),
      };
      return helper.response({ client: editableClient });
    });
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
    server.get("/admin/mcp/overview.json", () =>
      helper.response({
        enabled: false,
        endpoint: "https://forum.example.com/mcp",
        protocol_version: "2026-07-28",
        server_version: "test",
        status: "disabled",
        catalog: { tools: 0, resources: 0, prompts: 0, schema_bytes: 0 },
        metrics: {
          approved_oauth_clients: 0,
          authorizations: 0,
          tokens: 0,
          errors: 0,
        },
        setup_checklist: [
          { label: "Enable server", complete: setupComplete },
          { label: "Register client", complete: true },
        ],
        warnings: [],
      })
    );
    const capabilitiesResponse = () =>
      helper.response({
        initial_scope: "mcp:profile:read",
        available_scopes: [
          "chat:read",
          "mcp:content:read",
          "mcp:content:write",
          "mcp:profile:read",
          "voting:write",
        ],
        access_rules: [
          {
            group_id: 1,
            group_name: "admins",
            scopes: [
              "chat:read",
              "mcp:content:read",
              "mcp:content:write",
              "mcp:profile:read",
              "voting:write",
            ],
            pre_registered: true,
            deletable: false,
          },
          {
            group_id: 42,
            group_name: "writers",
            scopes: [
              "mcp:content:read",
              "mcp:content:write",
              "mcp:profile:read",
            ],
            pre_registered: false,
            deletable: true,
          },
        ],
        primitives: [
          {
            id: "tool:discourse_search",
            field_name: "primitive_search",
            title: "Search Discourse",
            description: "Search visible topics and posts.",
            provider: "core",
            kind: "tool",
            risk: "read",
            required_scopes: ["mcp:content:read"],
            enabled: true,
            available: true,
            emergency_blocked: false,
          },
          {
            id: "tool:discourse_topic_create",
            field_name: "primitive_create_topic",
            title: "Create topic",
            description: "Create a topic.",
            provider: "core",
            kind: "tool",
            risk: "write",
            required_scopes: ["mcp:content:write"],
            enabled: false,
            available: true,
            emergency_blocked: false,
          },
          {
            id: "resource_template:chat.channel",
            field_name: "primitive_chat_channel",
            title: "Chat channel",
            description: "A visible chat channel.",
            provider: "chat",
            kind: "resource_template",
            risk: "read",
            required_scopes: ["chat:read"],
            enabled: false,
            available: true,
            emergency_blocked: false,
          },
          {
            id: "tool:discourse_topic_vote",
            field_name: "primitive_topic_vote",
            title: "Set topic vote",
            description: "Votes in a topic poll.",
            provider: "voting",
            kind: "tool",
            risk: "write",
            required_scopes: ["voting:write"],
            enabled: false,
            available: true,
            emergency_blocked: false,
          },
        ],
      });
    server.get("/admin/mcp/access.json", capabilitiesResponse);
    server.get("/admin/mcp/capabilities.json", capabilitiesResponse);
    server.put("/admin/mcp/capabilities.json", (request) => {
      const body = new URLSearchParams(request.requestBody);
      savedPrimitiveIds = body.getAll("primitive_ids[]");
      return helper.response({ success: true });
    });
    server.get("/admin/mcp/authorizations.json", (request) => {
      authorizationRequests.push(request.queryParams);
      if (request.queryParams.filter === "former") {
        return helper.response({
          authorizations: [
            {
              id: 18,
              username: "alex",
              client_name: "Former assistant",
              client_id: "former-client",
              scopes: ["mcp:content:read"],
              status: "revoked",
              last_used_at: null,
            },
          ],
          meta: {},
        });
      }
      if (request.queryParams.cursor) {
        return helper.response({
          authorizations: [
            {
              id: 18,
              username: "alex",
              client_name: "Former assistant",
              client_id: "former-client",
              scopes: ["mcp:content:read"],
              status: "revoked",
              last_used_at: null,
            },
          ],
          meta: {},
        });
      }
      return helper.response({
        authorizations: [
          {
            id: 19,
            username: "sam",
            client_name: authorizationClientName,
            client_id: "example-client",
            scopes: ["mcp:content:read"],
            status: "access_removed",
            last_used_at: null,
          },
        ],
        meta: { next_cursor: 19 },
      });
    });
    server.get("/admin/mcp/clients.json", (request) => {
      clientRequests.push(request.queryParams);
      if (request.queryParams.filter === "older") {
        return helper.response({
          clients: [
            {
              id: 6,
              client_id: "older-client",
              name: "Older client",
              registration_type: "pre_registered",
              trust_state: "approved",
              blocked: false,
              last_seen_at: null,
              authorization_count: 0,
            },
          ],
          meta: {},
        });
      }
      if (request.queryParams.cursor) {
        return helper.response({
          clients: [
            {
              id: 6,
              client_id: "older-client",
              name: "Older client",
              registration_type: "pre_registered",
              trust_state: "approved",
              blocked: false,
              last_seen_at: null,
              authorization_count: 0,
            },
          ],
          meta: {},
        });
      }
      return helper.response({
        clients: [
          {
            id: 7,
            client_id: "https://client.example.com/oauth/client.json",
            name: clientName,
            registration_type: "cimd",
            trust_state: "approved",
            blocked: false,
            last_seen_at: null,
            authorization_count: 1,
          },
          {
            id: 8,
            client_id: "blocked-client",
            name: "Blocked client",
            registration_type: "pre_registered",
            trust_state: "blocked",
            blocked: true,
            last_seen_at: null,
            authorization_count: 0,
          },
        ],
        meta: { next_cursor: 7 },
      });
    });
    server.post("/admin/mcp/clients/7/refresh.json", () => {
      refreshClientRequests.push(7);
      return helper.response({
        client: {
          id: 7,
          client_id: "https://client.example.com/oauth/client.json",
          name: refreshedClientName,
          registration_type: "cimd",
          trust_state: "approved",
          blocked: false,
          last_seen_at: null,
          authorization_count: 1,
        },
      });
    });
    server.get("/admin/mcp/activity.json", (request) => {
      activityRequests.push(request.queryParams);

      if (request.queryParams.filter !== "search") {
        return helper.response({
          activity: activityRecords,
          metrics: activityMetrics,
          meta: {},
        });
      }

      if (request.queryParams.cursor) {
        return helper.response({
          activity: [
            {
              id: 1,
              created_at: "2026-08-28T10:00:00Z",
              method: "tools/call",
              tool: "discourse_search_older",
              username: "sam",
              outcome: "error",
              duration_ms: 20,
              request_id: "request-older",
            },
          ],
          meta: {},
        });
      }

      return helper.response({
        activity: [
          {
            id: 2,
            created_at: "2026-08-28T11:00:00Z",
            method: "tools/call",
            tool: "discourse_search_newer",
            username: "sam",
            outcome: "error",
            duration_ms: 25,
            request_id: "request-newer",
          },
        ],
        metrics: activityMetrics,
        meta: { next_cursor: 2 },
      });
    });
    server.put("/admin/mcp/access/:group_id.json", (request) => {
      const body = new URLSearchParams(request.requestBody);
      savedAccessRule = {
        groupId: request.url.split("/").at(-1).split(".")[0],
        scopes: body.getAll("scopes[]"),
      };
      return helper.response({
        access_rules: [
          {
            group_id: 1,
            group_name: "admins",
            scopes: [
              "chat:read",
              "mcp:content:read",
              "mcp:content:write",
              "mcp:profile:read",
              "voting:write",
            ],
            pre_registered: true,
            deletable: false,
          },
          {
            group_id: 42,
            group_name: "writers",
            scopes: body.getAll("scopes[]"),
            pre_registered: false,
            deletable: true,
          },
        ],
      });
    });
    server.put("/admin/mcp/capabilities/emergency-block.json", (request) => {
      const body = new URLSearchParams(request.requestBody);
      emergencyBlockRequests.push({
        primitiveId: body.get("primitive_id"),
        blocked: body.get("blocked") === "true",
      });
      return helper.response({ success: true });
    });
  });

  // parity: mcp.settings.navigate-away
  test("can navigate away from the settings tab", async function (assert) {
    await visit("/admin/config/mcp/settings");

    assert.strictEqual(
      currentURL(),
      "/admin/config/mcp/settings",
      "the settings route renders"
    );

    await click(".admin-mcp-tabs__overview a");

    assert.strictEqual(
      currentURL(),
      "/admin/config/mcp",
      "the overview route is entered"
    );
    assert
      .dom("h2")
      .hasText(
        i18n("admin.config.mcp.overview.title"),
        "the overview content renders"
      );
    assert
      .dom(".admin-mcp__usage")
      .includesText(
        i18n("admin.config.mcp.overview.approved_oauth_clients"),
        "the overview names approved OAuth clients"
      );
    assert
      .dom(".admin-mcp__setup")
      .doesNotExist("the completed setup checklist is hidden");
  });

  // parity: mcp.index.setup-checklist
  test("shows the setup checklist while setup is incomplete", async function (assert) {
    setupComplete = false;

    await visit("/admin/config/mcp");

    assert
      .dom(".admin-mcp__setup")
      .exists("the incomplete setup checklist is visible");
  });

  // parity: mcp.index.overview.facts
  // parity: mcp.index.overview.status
  test("the overview shows the endpoint, status, catalog and activity", async function (assert) {
    await visit("/admin/config/mcp");

    assert
      .dom(".admin-mcp__endpoint code")
      .hasText("https://forum.example.com/mcp");
    assert
      .dom(".admin-mcp__endpoint .btn")
      .exists("the endpoint can be copied");
    assert
      .dom(".admin-mcp__endpoint-card .admin-mcp__summary-list")
      .includesText("2026-07-28")
      .includesText(i18n("admin.config.mcp.values.server_status.disabled"));
    assert
      .dom(".admin-mcp__overview-grid")
      .includesText(i18n("admin.config.mcp.overview.tools"))
      .includesText(i18n("admin.config.mcp.overview.schema_size"))
      .includesText(i18n("admin.config.mcp.overview.errors"));
  });

  // parity: mcp.clients.edit
  test("corrects a registered OAuth client", async function (assert) {
    const redirectUris = [
      ...editableClient.redirect_uris,
      "https://client.example.com/callback/one,two",
    ];
    await visit("/admin/config/mcp/clients/8");
    await click(".admin-mcp__edit-client");
    assert.strictEqual(
      currentURL(),
      "/admin/config/mcp/clients/8/edit",
      "editing has its own URL"
    );
    assert
      .dom('[name="redirect_uris"]')
      .hasValue(
        editableClient.redirect_uris[0],
        "the current redirect is editable"
      );
    assert
      .dom('[name="client_id"]')
      .doesNotExist("the client identity is fixed");

    await form(".admin-mcp__edit-client-form")
      .field("name")
      .fillIn("Corrected client");
    await form(".admin-mcp__edit-client-form")
      .field("redirect_uris")
      .fillIn(redirectUris.join("\n"));
    await form(".admin-mcp__edit-client-form").submit();
    assert.strictEqual(
      currentURL(),
      "/admin/config/mcp/clients/8",
      "saving returns to client details"
    );

    assert
      .dom(".admin-mcp__edit-client-form")
      .doesNotExist("saving returns to the details");
    assert
      .dom(".admin-mcp__uri-list")
      .includesText(redirectUris[1], "the saved redirects are displayed");
    assert.strictEqual(
      editableClient.name,
      "Corrected client",
      "the name is saved"
    );
    assert.deepEqual(
      editableClient.redirect_uris,
      redirectUris,
      "both redirects are saved"
    );
    await click(".admin-mcp__edit-client");
    await form(".admin-mcp__edit-client-form")
      .field("name")
      .fillIn("Discard me");
    await click(".admin-mcp__cancel-client-edit");
    assert.dom(".dialog-body").exists("unsaved changes require confirmation");
    await click(".dialog-footer .btn-primary");
    assert.strictEqual(
      currentURL(),
      "/admin/config/mcp/clients/8",
      "cancel returns to client details"
    );
    assert.strictEqual(
      editableClient.name,
      "Corrected client",
      "cancel discards changes"
    );
  });

  // parity: mcp.clients.edit.name-only
  test("a name-only edit preserves redirects refreshed while the editor is open", async function (assert) {
    editableClient.registration_type = "cimd";
    editableClient.admin_managed = false;
    await visit("/admin/config/mcp/clients/8/edit");
    editableClient.redirect_uris = ["https://client.example.com/refreshed"];

    const clientForm = form(".admin-mcp__edit-client-form");
    await clientForm.field("name").fillIn("Renamed client");
    await clientForm.submit();

    assert
      .dom(".admin-mcp__uri-list")
      .includesText(
        "https://client.example.com/refreshed",
        "the refreshed redirects are retained"
      );
    assert.strictEqual(
      editableClient.name,
      "Renamed client",
      "the name is saved"
    );
    assert
      .dom(".admin-mcp__detail-list")
      .includesText(
        i18n("admin.config.mcp.clients.manual"),
        "the registration is now admin-managed"
      );
  });

  // parity: mcp.clients.edit.rejected
  test("a rejected client edit still warns before discarding changes", async function (assert) {
    await visit("/admin/config/mcp/clients/8/edit");
    const clientForm = form(".admin-mcp__edit-client-form");
    await clientForm.field("name").fillIn("Unsaved name");
    await clientForm.field("redirect_uris").fillIn(invalidRedirectUri);
    await clientForm.submit();
    assert
      .dom(".dialog-body")
      .includesText("Redirect URIs is invalid", "the error is shown");
    await click(".dialog-footer .btn-primary");
    await click(".admin-mcp__cancel-client-edit");
    assert
      .dom(".dialog-body")
      .exists("discarding the rejected changes requires confirmation");
    assert.strictEqual(
      currentURL(),
      "/admin/config/mcp/clients/8/edit",
      "the editor stays open"
    );
  });

  // parity: mcp.clients.edit.direct
  test("loads the OAuth client editor directly", async function (assert) {
    await visit("/admin/config/mcp/clients/8/edit");
    assert
      .dom(".admin-mcp__edit-client-form")
      .exists("the edit form loads directly");
    assert
      .dom(".d-page-header")
      .doesNotExist("the normal page header is hidden");
    assert
      .dom(".d-page-subheader")
      .doesNotExist("the details subheader is hidden");
    assert
      .dom('[name="name"]')
      .hasValue(editableClient.name, "the current name is loaded");
  });

  // parity: mcp.clients.create
  test("creates an OAuth client with commas in redirect URIs", async function (assert) {
    const redirectUris = [
      "https://client.example.com/callback/one,two",
      "https://client.example.com/callback?audience=one,two",
    ];
    await visit("/admin/config/mcp/clients/new");
    await click('[data-client-preset-id="custom"] button');
    const clientForm = form(".admin-mcp__client-form form");
    await clientForm.field("name").fillIn("Comma client");
    await clientForm.field("client_id").fillIn("comma-client");
    await clientForm
      .field("redirect_uris")
      .fillIn(`  ${redirectUris[0]}  \n\n${redirectUris[1]}\n`);
    await clientForm.submit();

    assert.deepEqual(
      editableClient.redirect_uris,
      redirectUris,
      "commas are preserved and blank lines are ignored"
    );
    assert
      .dom(".admin-mcp__uri-list li")
      .exists({ count: 2 }, "both redirects are displayed");
  });

  // parity: mcp.clients.metadata-edit
  test("metadata clients can open the editor and save redirect URIs", async function (assert) {
    const redirectUri = "https://client.example.com/new";
    editableClient.registration_type = "cimd";
    editableClient.admin_managed = false;
    await visit("/admin/config/mcp/clients/8");
    await click(".admin-mcp__edit-client");
    assert.dom(".admin-mcp__edit-client-form").exists();
    const clientForm = form(".admin-mcp__edit-client-form");
    await clientForm.field("redirect_uris").fillIn(redirectUri);
    await clientForm.submit();
    assert.strictEqual(currentURL(), "/admin/config/mcp/clients/8");
    assert
      .dom(".admin-mcp__uri-list")
      .includesText("https://client.example.com/new");
  });

  // parity: mcp.clients.dcr-copy
  test("displays dynamic registration copy for unmanaged DCR clients", async function (assert) {
    editableClient.registration_type = "dcr";
    editableClient.admin_managed = false;

    await visit("/admin/config/mcp/clients/8");

    assert
      .dom(".admin-mcp__detail-list")
      .includesText(
        i18n("admin.config.mcp.clients.dynamic"),
        "detail page shows dynamic registration management label"
      );

    await click(".admin-mcp__edit-client");

    assert
      .dom(".admin-config-area-card__content p")
      .includesText(
        i18n("admin.config.mcp.clients.dynamic_description"),
        "edit page explains switching a dynamically registered client to admin management"
      );
  });

  // parity: mcp.clients.prefill
  test("prefills known OAuth client applications", async function (assert) {
    await visit("/admin/config/mcp/clients/new");

    assert
      .dom(".admin-mcp__client-presets")
      .exists("the application choices are shown first");
    assert
      .dom("[data-client-preset-id]")
      .exists(
        { count: 6 },
        "the known applications and custom option are shown"
      );
    assert
      .dom(".admin-mcp__client-form")
      .doesNotExist("the form is hidden until an application is selected");

    await click('[data-client-preset-id="codex"] button');

    assert
      .dom(".admin-mcp__client-presets")
      .doesNotExist("the application choices are hidden while editing");
    assert
      .dom(".admin-mcp__client-form")
      .includesText(
        i18n("admin.config.mcp.clients.preset_help.codex"),
        "the selected application instructions are shown"
      );
    assert.dom('[name="name"]').hasValue("Codex", "Codex has a name");
    assert.dom('[name="client_id"]').hasValue("codex", "Codex has a client ID");
    assert
      .dom('[name="redirect_uris"]')
      .hasValue(
        "http://127.0.0.1/callback",
        "Codex has its portless loopback callback"
      );

    await click(".admin-mcp__change-client-preset");
    await click('[data-client-preset-id="chatgpt"] button');

    assert
      .dom(".admin-mcp__client-form")
      .includesText(
        i18n("admin.config.mcp.clients.preset_help.chatgpt"),
        "the ChatGPT instructions explain when registration is needed"
      );
    assert
      .dom('[name="client_id"]')
      .hasValue(
        "https://chatgpt.com/oauth/client.json",
        "ChatGPT has its stable metadata client ID"
      );
    assert
      .dom('[name="redirect_uris"]')
      .hasValue(
        "https://chatgpt.com/connector_platform_oauth_redirect",
        "ChatGPT has its stable hosted callback"
      );

    await click(".admin-mcp__change-client-preset");
    await click('[data-client-preset-id="claude_code"] button');

    assert
      .dom('[name="redirect_uris"]')
      .hasValue(
        "http://localhost:8080/callback",
        "Claude Code has a fixed callback port"
      );
    assert
      .dom(".admin-mcp__client-form")
      .includesText(
        i18n("admin.config.mcp.clients.preset_help.claude_code"),
        "the application instructions explain how to use the fixed port"
      );

    await click(".admin-mcp__change-client-preset");
    await click('[data-client-preset-id="mcp_inspector"] button');

    assert
      .dom('[name="redirect_uris"]')
      .hasValue(
        "http://localhost:6274/oauth/callback\nhttp://127.0.0.1:6276/oauth/callback",
        "MCP Inspector allows its web and command-line callbacks"
      );

    await click(".admin-mcp__change-client-preset");
    await click('[data-client-preset-id="visual_studio_code"] button');

    assert
      .dom('[name="redirect_uris"]')
      .hasValue(
        "http://127.0.0.1:33418\nhttps://vscode.dev/redirect",
        "Visual Studio Code allows its loopback and hosted callbacks"
      );

    await click(".admin-mcp__change-client-preset");
    await click('[data-client-preset-id="custom"] button');

    assert.dom('[name="name"]').hasValue("", "a custom client starts empty");
    assert
      .dom('[name="client_id"]')
      .hasValue("", "a custom client ID starts empty");
  });

  // parity: mcp.access.add-group
  test("adds group access on a dedicated page", async function (assert) {
    await visit("/admin/config/mcp/access");
    await click(".admin-mcp__access-section .btn-primary");

    assert.strictEqual(
      currentURL(),
      "/admin/config/mcp/access/new",
      "the add action opens a dedicated route"
    );
    assert
      .dom(".admin-mcp__form-card")
      .includesText(
        i18n("admin.config.mcp.access.new_title"),
        "the add page follows the OAuth client form pattern"
      );
    assert
      .dom(".admin-mcp__access-form")
      .exists("the group access form is shown on the dedicated page");
    assert
      .dom(".admin-mcp__scope-select .d-multi-select-trigger__selected-item")
      .hasText("mcp:profile:read", "the initial scope is selected");
  });

  // parity: mcp.access.edit-scopes
  test("edits the eligible scopes for one group", async function (assert) {
    await visit("/admin/config/mcp/access");

    assert.strictEqual(
      currentURL(),
      "/admin/config/mcp/access",
      "the access route loads directly"
    );
    assert
      .dom(".admin-mcp-tabs__access")
      .hasText(
        i18n("admin.config.mcp.tabs.access"),
        "the access tab is selected"
      );
    assert
      .dom(".admin-mcp__access-section > .d-page-subheader h2")
      .hasText(
        i18n("admin.config.mcp.access.title"),
        "the page has one access heading"
      );
    await click('[data-group-id="42"] .admin-mcp__edit-access-rule');

    assert.strictEqual(
      currentURL(),
      "/admin/config/mcp/access/42/edit",
      "the edit action opens a dedicated route"
    );

    assert
      .dom(".admin-mcp__scope-select")
      .exists("eligible scopes use a multi-select control");
    assert
      .dom(".admin-mcp__scope-select .d-multi-select-trigger__selected-item")
      .exists({ count: 3 }, "the group's saved scopes are selected");

    const initialScope = findAll(
      ".admin-mcp__scope-select .d-multi-select-trigger__selected-item"
    ).find((scope) => scope.textContent.includes("mcp:profile:read"));
    await click(initialScope);
    assert
      .dom(".admin-mcp__scope-select .d-multi-select-trigger__selected-item")
      .exists({ count: 3 }, "the initial scope cannot be removed");

    await click(".admin-mcp__scope-select");

    const chatScopeResult = findAll(".d-multi-select__result").find((result) =>
      result.textContent.includes("chat:read")
    );

    assert
      .dom(chatScopeResult)
      .includesText("chat:read", "the server-provided scope is available");
    assert
      .dom(chatScopeResult)
      .includesText(
        i18n("admin.config.mcp.access.scope_primitives", { count: 1 }),
        "the option explains its primitive usage"
      );

    await click(chatScopeResult);
    await click(".admin-mcp__access-form .btn-primary");

    assert.strictEqual(
      savedAccessRule.groupId,
      "42",
      "the edited group is saved"
    );
    assert.deepEqual(
      savedAccessRule.scopes.sort(),
      [
        "chat:read",
        "mcp:content:read",
        "mcp:content:write",
        "mcp:profile:read",
      ],
      "selected scope identifiers are saved directly"
    );
  });

  // parity: mcp.access.list
  test("shows access as one row per group", async function (assert) {
    await visit("/admin/config/mcp/access");

    assert
      .dom(".admin-mcp__access-table")
      .exists("group access is presented as a table");
    assert
      .dom(".admin-mcp__access-table thead th")
      .exists({ count: 4 }, "edit and delete have separate columns");
    assert
      .dom(".admin-mcp__access-table thead th:first-child")
      .hasText(
        i18n("admin.config.mcp.access.groups"),
        "the first column is Groups"
      );
    assert
      .dom(".admin-mcp__access-table thead th:nth-child(3) .sr-only")
      .hasText(
        i18n("admin.config.mcp.access.edit"),
        "the untitled edit column remains accessible"
      );
    assert
      .dom(".admin-mcp__access-table thead th:nth-child(4) .sr-only")
      .hasText(
        i18n("admin.config.mcp.access.delete"),
        "the untitled delete column remains accessible"
      );
    assert
      .dom(".admin-mcp__access-table tbody tr")
      .exists(
        { count: 2 },
        "the pre-registered Admins row and saved group row render"
      );
    assert
      .dom(".admin-mcp__access-table tbody tr:first-child")
      .includesText("admins", "the pre-registered Admins row is shown");
    assert
      .dom(
        ".admin-mcp__access-table tbody tr:first-child td:nth-child(3) .admin-mcp__edit-access-rule"
      )
      .exists("the Admins scopes can be edited");
    assert
      .dom(
        ".admin-mcp__access-table tbody tr:first-child td:nth-child(4) .admin-mcp__delete-access-rule"
      )
      .doesNotExist("the pre-registered Admins row cannot be removed");
    assert
      .dom(".admin-mcp__access-table tbody tr:last-child")
      .includesText("writers", "the persisted group row is shown");
    assert
      .dom(
        ".admin-mcp__access-table tbody tr:last-child td:nth-child(4) .admin-mcp__delete-access-rule"
      )
      .exists("deletable groups keep the separate delete column");
  });

  // parity: mcp.authorizations.list
  test("labels user grants as authorizations", async function (assert) {
    await visit("/admin/config/mcp/authorizations");

    assert
      .dom(".admin-mcp-tabs__authorizations")
      .hasText(
        i18n("admin.config.mcp.tabs.authorizations"),
        "the tab names the OAuth records"
      );
    assert
      .dom(".admin-mcp h2")
      .hasText(
        i18n("admin.config.mcp.authorizations.title"),
        "the page heading matches the tab"
      );
    assert
      .dom(".admin-mcp__authorizations-table th:nth-child(3)")
      .hasText(
        i18n("admin.config.mcp.authorizations.scopes"),
        "the table uses the OAuth scope term"
      );
    assert
      .dom(".admin-mcp__authorizations-table tbody td:nth-child(3) code")
      .exists("scope identifiers use monospace text");
    assert
      .dom('.admin-mcp__status[data-state="access_removed"]')
      .hasText(
        i18n("admin.config.mcp.values.authorization_status.access_removed"),
        "the current access restriction is shown"
      );
  });

  // parity: mcp.clients.actions
  test("shows client actions in the expected order and refreshes metadata", async function (assert) {
    await visit("/admin/config/mcp/clients");

    assert
      .dom(".d-page-subheader__learn-more a")
      .hasAttribute(
        "href",
        "https://meta.discourse.org/t/connecting-your-apps-to-discourse-mcp-server/411637#p-2033870-connecting-apps-via-oauth-2",
        "the OAuth clients documentation is linked"
      );
    assert
      .dom(".admin-mcp__table th:last-child .sr-only")
      .hasText(
        i18n("admin.config.mcp.clients.actions"),
        "the untitled action column remains accessible"
      );
    assert
      .dom(
        ".admin-mcp__table tbody tr:first-child .d-table__cell-actions button:first-child"
      )
      .hasText(
        i18n("admin.config.mcp.actions.refresh_metadata"),
        "refresh metadata is the first action"
      )
      .hasClass("--primary", "refresh metadata uses the tertiary action color");
    assert
      .dom(
        ".admin-mcp__table tbody tr:first-child .d-table__cell-actions button:last-child"
      )
      .hasText(
        i18n("admin.config.mcp.clients.block"),
        "block is the last action"
      )
      .hasClass("btn-danger", "block uses the danger style");
    assert
      .dom(
        ".admin-mcp__table tbody tr:last-child .admin-mcp__toggle-client-block"
      )
      .hasText(
        i18n("admin.config.mcp.clients.unblock"),
        "blocked clients show Unblock"
      )
      .hasClass("btn-default", "unblock uses the neutral default style");

    await click(".admin-mcp__refresh-client");

    assert.deepEqual(refreshClientRequests, [7], "metadata is refreshed");
    assert
      .dom(".admin-mcp__table tbody .d-table__overview-name")
      .hasText(refreshedClientName, "the refreshed metadata updates the row");
  });

  test("escapes HTML in client names in block and revoke confirmations", async function (assert) {
    clientName = '<b class="injected">Example & client</b>';
    authorizationClientName = '<b class="injected">Example & assistant</b>';

    await visit("/admin/config/mcp/clients");
    await click(
      ".admin-mcp__table tbody tr:first-child .admin-mcp__toggle-client-block"
    );

    assert
      .dom(".dialog-body .injected")
      .doesNotExist("HTML in the client name is not rendered when blocking");
    assert.dom(".dialog-body").includesText(
      i18n("admin.config.mcp.confirm_block_client", {
        name: clientName,
      }),
      "the literal client name is shown in the block confirmation"
    );

    await click(".dialog-footer .btn-default");
    await visit("/admin/config/mcp/authorizations");
    await click(
      ".admin-mcp__authorizations-table tbody tr:first-child .btn-danger"
    );

    assert
      .dom(".dialog-body .injected")
      .doesNotExist(
        "HTML in the client name is not rendered when revoking an authorization"
      );
    assert.dom(".dialog-body").includesText(
      i18n("admin.config.mcp.confirm_revoke_authorization", {
        name: authorizationClientName,
      }),
      "the literal client name is shown in the revoke confirmation"
    );
  });

  // parity: mcp.clients.filter
  // parity: mcp.authorizations.filter
  test("filters clients and authorizations on the server", async function (assert) {
    await visit("/admin/config/mcp/clients");
    await fillIn(".admin-mcp__table-filter input", "older");
    await waitUntil(() =>
      clientRequests.some((request) => request.filter === "older")
    );

    assert
      .dom(".admin-mcp__table tbody tr")
      .exists({ count: 1 }, "the server-filtered client replaces the table");
    assert
      .dom(".admin-mcp__table")
      .includesText("Older client", "the matching client is shown");

    await visit("/admin/config/mcp/authorizations");
    await fillIn(".admin-mcp__table-filter input", "former");
    await waitUntil(() =>
      authorizationRequests.some((request) => request.filter === "former")
    );

    assert
      .dom(".admin-mcp__authorizations-table tbody tr")
      .exists(
        { count: 1 },
        "the server-filtered authorization replaces the table"
      );
    assert
      .dom(".admin-mcp__authorizations-table")
      .includesText("Former assistant", "the matching authorization is shown");
  });

  // parity: mcp.clients.load-more
  // parity: mcp.authorizations.load-more
  test("loads older clients and authorizations", async function (assert) {
    enableLoadMoreObserver();
    const observations = stubIntersectionObserver();

    try {
      await visit("/admin/config/mcp/clients");
      await observations
        .find(({ element }) => element.closest(".admin-mcp__load-more"))
        .trigger();
      await waitUntil(() =>
        clientRequests.some((request) => request.cursor === "7")
      );

      assert
        .dom(".admin-mcp__table tbody tr")
        .exists({ count: 3 }, "the older client is appended");

      await visit("/admin/config/mcp/authorizations");
      await observations
        .findLast(({ element }) => element.closest(".admin-mcp__load-more"))
        .trigger();
      await waitUntil(() =>
        authorizationRequests.some((request) => request.cursor === "19")
      );

      assert
        .dom(".admin-mcp__authorizations-table tbody tr")
        .exists({ count: 2 }, "the older authorization is appended");
    } finally {
      disableLoadMoreObserver();
    }
  });

  // parity: mcp.activity.list
  test("labels audited calls as tool calls", async function (assert) {
    await visit("/admin/config/mcp/activity");

    assert
      .dom(".admin-mcp__activity-outcome select option:first-child")
      .hasText(
        i18n("admin.config.mcp.values.activity_outcome.all"),
        "the unfiltered option names the outcome filter"
      );
    assert
      .dom(".db-date-range__trigger")
      .hasText(
        i18n("date_range_picker.presets.last_7_days"),
        "the default range is the last seven days"
      );
    assert
      .dom(".admin-mcp__activity-metrics")
      .includesText(
        i18n("admin.config.mcp.activity.tool_calls"),
        "the metric describes the audited method"
      );
    assert
      .dom(".admin-mcp__activity-metrics")
      .includesText(
        i18n("admin.config.mcp.activity.failed_tool_calls"),
        "failed tool calls have a specific label"
      );
    assert
      .dom(".admin-mcp__activity-failed-tool-calls")
      .hasText(
        activityMetrics.failed_tool_calls.toString(),
        "the failed tool call metric is shown"
      );
  });

  // parity: mcp.activity.empty-latency
  test("shows an empty latency value when there are no samples", async function (assert) {
    activityMetrics.p95_latency_ms = null;

    await visit("/admin/config/mcp/activity");

    assert
      .dom(".admin-mcp__activity-p95-latency")
      .hasText(
        i18n("admin.config.mcp.activity.no_latency"),
        "the page does not describe missing latency as zero"
      );
  });

  // parity: mcp.activity.no-metrics
  test("hides metrics when there is no activity", async function (assert) {
    activityRecords = [];

    await visit("/admin/config/mcp/activity");

    assert
      .dom(".admin-mcp__activity-metrics")
      .doesNotExist("the metrics are hidden when the activity list is empty");
    assert
      .dom(".admin-mcp__activity-table")
      .includesText(
        i18n("admin.config.mcp.activity.empty"),
        "the empty state is shown"
      );
  });

  // parity: mcp.activity.filter
  test("filters on the server and automatically loads the next filtered page", async function (assert) {
    enableLoadMoreObserver();
    const observations = stubIntersectionObserver();

    try {
      await visit("/admin/config/mcp/activity");
      await fillIn(".admin-mcp__activity-filters input", "search");
      await waitUntil(() =>
        activityRequests.some((request) => request.filter === "search")
      );
      await select(".admin-mcp__activity-outcome select", "error");
      await waitUntil(() =>
        activityRequests.some(
          (request) =>
            request.filter === "search" && request.outcome === "error"
        )
      );
      await click(".db-date-range__trigger");
      await click(
        findAll(".d-date-range-picker__preset").find(
          (element) =>
            element.textContent.trim() ===
            i18n("date_range_picker.presets.last_30_days")
        )
      );

      const startDate = moment()
        .startOf("day")
        .subtract(29, "days")
        .format("YYYY-MM-DD");
      const endDate = moment().format("YYYY-MM-DD");
      await waitUntil(() =>
        activityRequests.some(
          (request) =>
            request.filter === "search" &&
            request.outcome === "error" &&
            request.start_date === startDate &&
            request.end_date === endDate
        )
      );

      assert
        .dom(".admin-mcp__activity-table tbody tr")
        .exists({ count: 1 }, "the filtered first page replaces the table");
      assert
        .dom(".admin-mcp__activity-table")
        .includesText("discourse_search_newer", "the server result is shown");
      assert
        .dom(".admin-mcp__load-more")
        .exists("automatic loading is enabled while a cursor is present");

      await observations
        .find(({ element }) => element.closest(".admin-mcp__load-more"))
        .trigger();

      await waitUntil(() =>
        activityRequests.some((request) => request.cursor === "2")
      );

      assert.deepEqual(
        activityRequests.at(-1),
        {
          cursor: "2",
          filter: "search",
          outcome: "error",
          start_date: startDate,
          end_date: endDate,
        },
        "the cursor request preserves every active filter"
      );
      assert
        .dom(".admin-mcp__activity-table tbody tr")
        .exists({ count: 2 }, "the next filtered page is appended");
      assert
        .dom(".admin-mcp__activity-table")
        .includesText("discourse_search_older", "the older result is loaded");
      assert
        .dom(".admin-mcp__activity-metrics")
        .includesText("25 ms", "the initial metrics remain visible");
    } finally {
      disableLoadMoreObserver();
    }
  });

  // parity: mcp.activity.date-range
  test("filters activity with a custom date range", async function (assert) {
    await visit("/admin/config/mcp/activity");
    await click(".db-date-range__trigger");
    await fillIn(
      `.d-date-range-picker__input[aria-label='${i18n("date_range_picker.start_date")}']`,
      "2026/09/01"
    );
    await fillIn(
      `.d-date-range-picker__input[aria-label='${i18n("date_range_picker.end_date")}']`,
      "2026/09/10"
    );
    await click(".d-date-range-picker__apply");
    await waitUntil(() =>
      activityRequests.some(
        (request) =>
          request.start_date === "2026-09-01" &&
          request.end_date === "2026-09-10"
      )
    );

    assert
      .dom(".db-date-range__trigger")
      .includesText(
        moment("2026-09-01").format("ll"),
        "the trigger shows the custom date range"
      );
  });

  // parity: mcp.capabilities.block
  test("blocks and unblocks a primitive immediately", async function (assert) {
    const primitiveSelector =
      '.admin-mcp__primitive[data-primitive-id="tool:discourse_search"]';

    await visit("/admin/config/mcp/capabilities");
    await click('[name="primitive_create_topic"]');
    await click(`${primitiveSelector} .admin-mcp__primitive-actions button`);

    assert.dom(".dialog-body").includesText(
      i18n("admin.config.mcp.confirm_emergency_block", {
        name: "Search Discourse",
      }),
      "the action explains what will be blocked"
    );

    await click(".dialog-footer .btn-primary");

    assert.deepEqual(
      emergencyBlockRequests,
      [{ primitiveId: "tool:discourse_search", blocked: true }],
      "the primitive identifier is sent in the request body"
    );
    assert
      .dom(primitiveSelector)
      .includesText(
        i18n("admin.config.mcp.primitives.emergency_blocked"),
        "the blocked state is visible"
      );
    assert
      .dom(`${primitiveSelector} input[type="checkbox"]`)
      .isDisabled("the blocked primitive cannot be enabled");
    assert
      .dom(`${primitiveSelector} .admin-mcp__primitive-actions button`)
      .hasAttribute(
        "title",
        i18n("admin.config.mcp.actions.unblock_primitive"),
        "the action changes to unblock"
      );

    await click(`${primitiveSelector} .admin-mcp__primitive-actions button`);

    assert.deepEqual(
      emergencyBlockRequests,
      [
        { primitiveId: "tool:discourse_search", blocked: true },
        { primitiveId: "tool:discourse_search", blocked: false },
      ],
      "the block can be removed without another confirmation"
    );
    assert
      .dom(primitiveSelector)
      .doesNotIncludeText(
        i18n("admin.config.mcp.primitives.emergency_blocked"),
        "the blocked state is removed"
      );

    await click(
      ".admin-mcp__primitive-selection-form .form-kit__actions .btn-primary"
    );

    assert.deepEqual(
      savedPrimitiveIds,
      ["tool:discourse_search", "tool:discourse_topic_create"],
      "unsaved changes made before blocking are saved"
    );
  });

  // parity: mcp.capabilities.grouped
  test("groups primitives by scope, provider, and type", async function (assert) {
    await visit("/admin/config/mcp/capabilities");

    assert
      .dom(".admin-mcp-tabs__capabilities")
      .hasText(
        i18n("admin.config.mcp.tabs.capabilities"),
        "the capabilities tab uses the MCP term"
      );
    assert
      .dom(".admin-mcp h2")
      .hasText(
        i18n("admin.config.mcp.capabilities.title"),
        "the page heading uses the MCP term"
      );
    assert
      .dom(
        ".admin-mcp > .d-page-subheader:first-child .d-page-subheader__description"
      )
      .hasText(
        i18n("admin.config.mcp.capabilities.description"),
        "the page explains how primitives relate to capabilities"
      );
    assert
      .dom(".admin-mcp__primitive-filters.form-kit")
      .exists("the primitive filters use FormKit");
    assert
      .dom(".admin-mcp__primitives-description")
      .hasText(
        i18n("admin.config.mcp.primitives.picker_description"),
        "the primitive default state remains explained"
      );
    assert
      .dom(".admin-mcp__primitive-browser")
      .exists("the primitive browser renders below the section heading");
    assert
      .dom(".admin-mcp__primitive")
      .exists({ count: 4 }, "all primitives initially render");
    assert
      .dom('[name="primitiveGroupBy"]')
      .hasValue("scope", "primitives are grouped by scope by default");
    assert
      .dom(
        ".admin-mcp__primitive-panel-header > .admin-mcp__results-count + .admin-mcp__primitive-group-actions"
      )
      .exists("the visible primitive actions follow the result count");

    assert
      .dom('.admin-mcp__primitive-group[data-primitive-group-id="all"]')
      .includesText(
        i18n("admin.config.mcp.primitives.group_count", {
          enabled: 1,
          total: 4,
        }),
        "the group shows enabled and total counts"
      );

    await click(
      '.admin-mcp__primitive-group[data-primitive-group-id="mcp:content:write"]'
    );

    assert
      .dom(".admin-mcp__primitive")
      .exists({ count: 1 }, "selecting a scope shows its primitives");
    assert
      .dom(".admin-mcp__primitive")
      .includesText(
        "Create topic",
        "the primitive requiring that scope remains"
      );

    await select('[name="primitiveGroupBy"]', "provider");
    await click('.admin-mcp__primitive-group[data-primitive-group-id="chat"]');

    assert
      .dom(".admin-mcp__primitive")
      .exists({ count: 1 }, "selecting a provider shows its primitives");
    assert
      .dom(".admin-mcp__primitive")
      .includesText("Chat channel", "the provider primitive remains");

    await select('[name="primitiveGroupBy"]', "kind");
    await click(
      '.admin-mcp__primitive-group[data-primitive-group-id="resource_template"]'
    );

    assert
      .dom(".admin-mcp__primitive")
      .exists({ count: 1 }, "selecting a type shows its primitives");
    assert
      .dom(".admin-mcp__primitive")
      .includesText("Chat channel", "the resource template remains");

    await fillIn('[name="primitiveFilter"]', "vote");

    assert
      .dom(".admin-mcp__primitive")
      .exists({ count: 1 }, "search uses the full primitive set");
    assert
      .dom(".admin-mcp__primitive")
      .includesText("Set topic vote", "the matching primitive is visible");
    assert
      .dom('.admin-mcp__primitive-group[data-primitive-group-id="all"]')
      .hasClass("is-selected", "search returns to all primitives");

    await fillIn('[name="primitiveFilter"]', "");

    assert
      .dom(".admin-mcp__primitive")
      .exists({ count: 4 }, "clearing search restores the full primitive set");

    await fillIn('[name="primitiveFilter"]', "chat");

    assert
      .dom(".admin-mcp__primitive")
      .exists({ count: 1 }, "replacing the search term refilters the full set");
    assert
      .dom(".admin-mcp__primitive")
      .includesText("Chat channel", "the replacement match is visible");
  });

  // parity: mcp.capabilities.filter-impact
  // parity: mcp.capabilities.filter-state
  test("filters primitives by impact and by state", async function (assert) {
    const impact = ".admin-mcp__filter-impact select";
    const state = `select[aria-label="${i18n("admin.config.mcp.primitives.state")}"]`;
    const shows = (shown, hidden) =>
      assert
        .dom(".admin-mcp__primitive-list")
        .includesText(shown)
        .doesNotIncludeText(hidden);
    await visit("/admin/config/mcp/capabilities");

    await select(impact, "write");
    shows("Create topic", "Search Discourse");
    await select(impact, "all");

    await select(state, "enabled");
    shows("Search Discourse", "Create topic");
    await select(state, "disabled");
    shows("Create topic", "Search Discourse");
  });

  // parity: mcp.capabilities.unsaved-save
  test("floats the save action while primitive changes are unsaved", async function (assert) {
    await visit("/admin/config/mcp/capabilities");

    assert
      .dom(
        ".admin-mcp__primitive-selection-form .form-kit__actions.is-floating"
      )
      .doesNotExist("the save action is not floating before anything changes");

    await click('[name="primitive_create_topic"]');

    assert
      .dom(
        ".admin-mcp__primitive-selection-form .form-kit__actions.is-floating"
      )
      .exists("the save action floats when a primitive changes");

    await click(
      ".admin-mcp__primitive-selection-form .form-kit__actions .btn-primary"
    );

    assert.deepEqual(
      savedPrimitiveIds,
      ["tool:discourse_search", "tool:discourse_topic_create"],
      "the selected primitives are saved"
    );
    assert
      .dom(
        ".admin-mcp__primitive-selection-form .form-kit__actions.is-floating"
      )
      .doesNotExist("the save action returns to the page after saving");

    await click('[name="primitive_create_topic"]');

    assert
      .dom(
        ".admin-mcp__primitive-selection-form .form-kit__actions.is-floating"
      )
      .exists("later changes are compared with the newly saved value");

    await click('[name="primitive_create_topic"]');

    assert
      .dom(
        ".admin-mcp__primitive-selection-form .form-kit__actions.is-floating"
      )
      .doesNotExist("restoring the newly saved value clears the change");
  });

  // parity: mcp.capabilities.enable-visible
  test("enables or disables only the primitives in view", async function (assert) {
    const button = (number) =>
      `.admin-mcp__primitive-group-actions .btn:nth-child(${number})`;
    const save =
      ".admin-mcp__primitive-selection-form .form-kit__actions .btn-primary";

    await visit("/admin/config/mcp/capabilities");
    await fillIn('[name="primitiveFilter"]', "vote");
    const { primitiveId } = find(".admin-mcp__primitive").dataset;
    await click(button(1));
    await click(save);
    assert.deepEqual(
      savedPrimitiveIds,
      ["tool:discourse_search", primitiveId],
      "the ones filtered out keep their state"
    );

    await click(button(2));
    await click(save);
    assert.deepEqual(savedPrimitiveIds, ["tool:discourse_search"]);
  });

  // parity: mcp.capabilities.unsaved-cleared
  test("clears a primitive change when its saved value is restored", async function (assert) {
    await visit("/admin/config/mcp/capabilities");

    await click('[name="primitive_create_topic"]');
    await click('[name="primitive_create_topic"]');

    assert
      .dom(
        ".admin-mcp__primitive-selection-form .form-kit__actions.is-floating"
      )
      .doesNotExist(
        "the save action stops floating after the change is undone"
      );

    await click(".admin-mcp-tabs__access a");

    assert.strictEqual(
      currentURL(),
      "/admin/config/mcp/access",
      "restoring the saved value allows navigation without a dirty-form warning"
    );
  });

  // parity: mcp.access.edit-scopes.new-select-controls
  test("edits the eligible scopes for one group with the new controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/admin/config/mcp/access/42/edit");

    const scopes = dSelect(".admin-mcp__access-form .admin-mcp__scope-select");
    assert
      .dSelect(scopes)
      .hasChips(
        ["mcp:content:read", "mcp:content:write", "mcp:profile:read"],
        "the group's saved scopes are held"
      );
    assert
      .dSelect(scopes)
      .hasLockedValue("mcp:profile:read", "the initial scope can't be removed");

    await scopes.open();
    assert
      .dom(scopes.optionDescriptionElement("chat:read"))
      .hasText(
        i18n("admin.config.mcp.access.scope_primitives", { count: 1 }),
        "the option explains its primitive usage"
      );

    await scopes.select("chat:read");
    await click(".admin-mcp__access-form .btn-primary");

    assert.strictEqual(
      savedAccessRule.groupId,
      "42",
      "the edited group is saved"
    );
    assert.deepEqual(
      savedAccessRule.scopes.sort(),
      [
        "chat:read",
        "mcp:content:read",
        "mcp:content:write",
        "mcp:profile:read",
      ],
      "selected scope identifiers are saved directly"
    );
  });

  test("adds group access for a picked group with the new controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/admin/config/mcp/access/new");

    const groups = dSelect(".admin-mcp__access-form .d-select-group");
    await groups.open();
    assert
      .dSelect(groups)
      .hasNoOption(1, "a group that already has access isn't offered");
    assert.dSelect(groups).hasOption(2);
    await groups.selectByName("Moderators");
    await click(".admin-mcp__access-form .btn-primary");

    assert.strictEqual(savedAccessRule.groupId, "2");
  });

  // parity: mcp.access.delete.confirm
  test("removes a group's access after a confirmation", async function (assert) {
    pretender.delete("/admin/mcp/access/42.json", () => response({}));

    await visit("/admin/config/mcp/access");
    await click(".admin-mcp__delete-access-rule");
    assert
      .dom(".dialog-body")
      .hasText(
        i18n("admin.config.mcp.access.confirm_delete", { group: "writers" })
      );

    await click(".dialog-footer .btn-primary");
    assert.dom(".admin-mcp__access-table").doesNotIncludeText("writers");
  });

  // parity: mcp.clients.block.confirm
  test("blocking a client asks first, unblocking doesn't", async function (assert) {
    pretender.put("/admin/mcp/clients/7/block.json", ({ requestBody }) => {
      assert.step(requestBody);
      return response({});
    });
    const button =
      ".admin-mcp__table tbody tr:first-child .admin-mcp__toggle-client-block";

    await visit("/admin/config/mcp/clients");
    await click(button);
    assert.dom(".dialog-body").exists();
    assert.verifySteps([]);

    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["blocked=true"]);
    assert.dom(button).hasText(i18n("admin.config.mcp.clients.unblock"));

    await click(button);
    assert.verifySteps(["blocked=false"]);
    assert.dom(button).hasText(i18n("admin.config.mcp.clients.block"));
  });

  // parity: mcp.authorizations.revoke.confirm
  test("revokes an authorization after a confirmation", async function (assert) {
    pretender.delete("/admin/mcp/authorizations/:id", () => {
      assert.step("revoked");
      return response({});
    });

    await visit("/admin/config/mcp/authorizations");
    await click(".admin-mcp__authorizations-table .btn-danger");
    assert.dom(".dialog-body").exists();
    assert.verifySteps([]);

    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["revoked"]);
    assert
      .dom(".admin-mcp__authorizations-table tbody tr:first-child")
      .includesText(
        i18n("admin.config.mcp.values.authorization_status.revoked")
      );
  });

  // parity: mcp.access.save.refused
  test("a refused access rule stays on its form", async function (assert) {
    pretender.put("/admin/mcp/access/42.json", () => refused());

    await visit("/admin/config/mcp/access/42/edit");
    await click(".admin-mcp__access-form .btn-primary");

    assert.dom(".dialog-body").includesText("Not allowed");
    assert.strictEqual(currentURL(), "/admin/config/mcp/access/42/edit");
  });

  // parity: mcp.access.delete.refused
  test("a group keeps the access that couldn't be removed", async function (assert) {
    pretender.delete("/admin/mcp/access/42.json", () => refused());

    await visit("/admin/config/mcp/access");
    await click(".admin-mcp__delete-access-rule");
    await click(".dialog-footer .btn-primary");

    assert.dom(".dialog-body").includesText("Not allowed");
    assert.dom(".admin-mcp__access-table").includesText("writers");
  });

  // parity: mcp.capabilities.save.refused
  test("refused primitive changes stay unsaved", async function (assert) {
    pretender.put("/admin/mcp/capabilities.json", () => refused());
    const actions = ".admin-mcp__primitive-selection-form .form-kit__actions";

    await visit("/admin/config/mcp/capabilities");
    await click('[name="primitive_create_topic"]');
    await click(`${actions} .btn-primary`);

    assert.dom(".dialog-body").includesText("Not allowed");
    assert.dom('[name="primitive_create_topic"]').isChecked();
    assert.dom(`${actions}.is-floating`).exists();
  });

  // parity: mcp.clients.create.refused
  test("a refused client stays on its form", async function (assert) {
    pretender.post("/admin/mcp/clients.json", () => refused());

    await visit("/admin/config/mcp/clients/new");
    await click('[data-client-preset-id="custom"] button');
    const clientForm = form(".admin-mcp__client-form form");
    await clientForm.field("name").fillIn("My client");
    await clientForm.field("client_id").fillIn("my-client");
    await clientForm
      .field("redirect_uris")
      .fillIn(editableClient.redirect_uris[0]);
    await clientForm.submit();

    assert.dom(".dialog-body").includesText("Not allowed");
    assert.strictEqual(currentURL(), "/admin/config/mcp/clients/new");
    assert.dom('[name="name"]').hasValue("My client");
  });

  // parity: mcp.clients.refresh.refused
  test("a client keeps its metadata when refreshing fails", async function (assert) {
    pretender.post("/admin/mcp/clients/7/refresh.json", () => refused());
    const name = ".admin-mcp__table tbody .d-table__overview-name";

    await visit("/admin/config/mcp/clients");
    const before = find(name).textContent.trim();
    await click(".admin-mcp__refresh-client");

    assert.dom(".dialog-body").includesText("Not allowed");
    assert.dom(name).hasText(before);
  });

  // parity: mcp.authorizations.revoke.refused
  test("an authorization that couldn't be revoked keeps its status", async function (assert) {
    pretender.delete("/admin/mcp/authorizations/:id", () => refused());

    await visit("/admin/config/mcp/authorizations");
    await click(".admin-mcp__authorizations-table .btn-danger");
    await click(".dialog-footer .btn-primary");

    assert.dom(".dialog-body").includesText("Not allowed");
    assert
      .dom(".admin-mcp__authorizations-table tbody tr:first-child")
      .doesNotIncludeText(
        i18n("admin.config.mcp.values.authorization_status.revoked")
      );
  });

  // parity: mcp.records.load.refused
  for (const [page, table] of [
    ["clients", ".admin-mcp__table"],
    ["authorizations", ".admin-mcp__authorizations-table"],
  ]) {
    test(`${page} stay listed when a search fails`, async function (assert) {
      await visit(`/admin/config/mcp/${page}`);
      const listed = findAll(`${table} tbody tr`).length;
      pretender.get(`/admin/mcp/${page}.json`, () => refused());
      await fillIn(".admin-mcp__table-filter input", "older");

      assert.dom(".dialog-body").includesText("Not allowed");
      assert.dom(`${table} tbody tr`).exists({ count: listed });
    });
  }

  // parity: mcp.overview.copy-endpoint
  test("copies the endpoint", async function (assert) {
    const writeText = sinon.stub(navigator.clipboard, "writeText").resolves();
    await visit("/admin/config/mcp");
    await click(".admin-mcp__endpoint .btn");

    assert.strictEqual(
      writeText.firstCall.args[0].trim(),
      find(".admin-mcp__endpoint code").textContent
    );
  });
});
