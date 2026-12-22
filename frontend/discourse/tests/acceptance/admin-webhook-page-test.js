import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Webhook page", function (needs) {
  let refused;

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => (refused = false));
  needs.pretender((server, helper) => {
    server.get("/admin/api/web_hooks", () =>
      helper.response({
        web_hooks: [],
        extras: {
          grouped_event_types: {},
          default_event_types: [],
          content_types: [{ id: 1, name: "application/json" }],
          delivery_statuses: [],
        },
      })
    );
    server.get("/admin/api/web_hooks/3", () =>
      helper.response({
        web_hook: {
          id: 3,
          payload_url: "https://example.com/hook",
          content_type: 1,
          web_hook_event_types: [],
        },
      })
    );
    server.get("/admin/api/web_hook_events/3", () =>
      helper.response({ web_hook_events: [] })
    );
    server.delete("/admin/api/web_hooks/3", () =>
      refused
        ? helper.response(422, { errors: ["Still in use"] })
        : helper.response({ success: "OK" })
    );
  });

  // parity: webhooks.show.edit
  test("opens the edit form", async function (assert) {
    await visit("/admin/features/webhooks/settings/3");
    await click(".admin-webhooks__edit-button");

    assert.strictEqual(
      currentURL(),
      "/admin/features/webhooks/settings/3/edit"
    );
  });

  // parity: webhooks.show.delete.confirm
  test("deletes after a confirmation and goes back to the list", async function (assert) {
    await visit("/admin/features/webhooks/settings/3");
    await click(".admin-webhooks__delete-button");
    assert
      .dom(".dialog-body")
      .includesText(i18n("admin.web_hooks.delete_confirm"));

    await click(".dialog-footer .btn-danger");
    assert.strictEqual(currentURL(), "/admin/features/webhooks/settings");
  });

  // parity: webhooks.show.delete.refused
  test("a refused delete says why and stays", async function (assert) {
    refused = true;
    await visit("/admin/features/webhooks/settings/3");
    await click(".admin-webhooks__delete-button");
    await click(".dialog-footer .btn-danger");

    assert.dom(".dialog-body").includesText("Still in use");
    assert.strictEqual(currentURL(), "/admin/features/webhooks/settings/3");
  });
});
