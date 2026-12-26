import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - Edit pages opened by their URL", function (needs) {
  needs.user({ admin: true });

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
    server.get("/admin/config/user_fields/4", () =>
      helper.response({
        user_field: { id: 4, name: "Pronouns", field_type: "text" },
      })
    );
    server.get("/admin/permalinks.json", () => helper.response([]));
    server.get("/admin/permalinks/5", () =>
      helper.response({
        permalink: { id: 5, url: "old-page", topic_id: 280 },
      })
    );
    server.get("/admin/customize/embedding", () =>
      helper.response({
        embedding: { id: "default", embeddable_host_ids: [6] },
        embeddable_hosts: [{ id: 6, host: "blog.example.com" }],
        __rest_serializer: "1",
      })
    );
  });

  // parity: webhooks.edit.by-url
  test("webhook", async function (assert) {
    await visit("/admin/api/web_hooks/3/edit");
    assert.dom("[name=payload_url]").hasValue("https://example.com/hook");
  });

  // parity: user-fields.edit.by-url
  test("user field", async function (assert) {
    await visit("/admin/config/user-fields/4/edit");
    assert.dom("[name=name]").hasValue("Pronouns");
  });

  // parity: permalinks.edit.by-url
  test("permalink", async function (assert) {
    await visit("/admin/config/permalinks/5");
    assert.dom("[name=url]").hasValue("old-page");
  });

  // parity: embedding.hosts.edit.by-url
  test("embedding host", async function (assert) {
    await visit("/admin/customize/embedding/6");
    assert.dom("[name=host]").hasValue("blog.example.com");
  });
});
