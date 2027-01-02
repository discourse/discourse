import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin | Embedding | Hosts", function (needs) {
  needs.user({ admin: true });
  needs.settings({ embed_full_app: false });
  needs.pretender((server, helper) => {
    server.get("/admin/customize/embedding", () =>
      helper.response({
        embedding: { id: "default", embeddable_host_ids: [6] },
        embeddable_hosts: [{ id: 6, host: "blog.example.com", category_id: 1 }],
        __rest_serializer: "1",
      })
    );
    server.put("/admin/site_settings/embed_full_app", () =>
      helper.response(422, { errors: ["Not allowed"] })
    );
  });

  // parity: embedding.full-app.refused
  test("the full app switch goes back when the change is refused", async function (assert) {
    const toggle =
      ".admin-embedding-index__full-app-toggle .d-toggle-switch__checkbox";

    await visit("/admin/customize/embedding");
    await click(toggle);

    assert.dom(".dialog-body").includesText("Not allowed");
    assert.dom(toggle).hasAria("checked", "false");
  });
});
