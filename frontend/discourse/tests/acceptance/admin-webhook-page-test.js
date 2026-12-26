import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const LISTED = {
  web_hooks: [
    {
      id: 3,
      payload_url: "https://example.com/hook",
      content_type: 1,
      web_hook_event_types: [],
      last_delivery_status: 1,
    },
  ],
  extras: {
    grouped_event_types: {},
    default_event_types: [],
    content_types: [{ id: 1, name: "application/json" }],
    delivery_statuses: [{ id: 1, name: "inactive" }],
  },
};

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

  // parity: webhooks.list.events
  test("the list opens a webhook's events from its menu", async function (assert) {
    pretender.get("/admin/api/web_hooks", () => response(LISTED));
    await visit("/admin/api/web_hooks");
    await click("[data-identifier=webhook-menu]");
    await click(".admin-web-hook__show");

    assert.strictEqual(currentURL(), "/admin/features/webhooks/settings/3");
  });

  async function deleteFromList() {
    pretender.get("/admin/api/web_hooks", () => response(LISTED));
    await visit("/admin/api/web_hooks");
    await click("[data-identifier=webhook-menu]");
    await click(".admin-web-hook__delete");
    await click(".dialog-footer .btn-danger");
  }

  // parity: webhooks.list.delete
  test("deletes a webhook from the list", async function (assert) {
    await deleteFromList();

    assert.dom(".admin-web_hooks__items .key-url").doesNotExist();
  });

  // parity: webhooks.list.delete.refused
  test("a webhook that can't be deleted stays in the list", async function (assert) {
    refused = true;
    await deleteFromList();

    assert.dom(".dialog-body").includesText("Still in use");
    assert.dom(".admin-web_hooks__items .key-url").exists({ count: 1 });
  });
});
