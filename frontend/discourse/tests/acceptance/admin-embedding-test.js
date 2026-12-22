import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin | Embedding | Crawlers", function (needs) {
  let saved;

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => (saved = null));
  needs.pretender((server, helper) => {
    const embedding = {
      id: "default",
      allowed_embed_selectors: "article",
      embeddable_host_ids: [],
    };
    server.get("/admin/customize/embedding", () =>
      helper.response({ embedding, embeddable_hosts: [] })
    );
    server.put("/admin/customize/embedding", (request) => {
      saved = helper.parsePostData(request.requestBody).embedding;
      return helper.response({ embedding });
    });
  });

  // parity: embedding.crawlers.description
  test("explains what the crawler settings are for", async function (assert) {
    await visit("/admin/customize/embedding/crawlers");

    assert
      .dom(".d-page-subheader__description")
      .hasText(i18n("admin.embedding.crawlers_description"));
  });

  // parity: embedding.crawlers
  test("edits the crawler settings", async function (assert) {
    await visit("/admin/customize/embedding/crawlers");

    assert.form().field("allowed_embed_selectors").hasValue("article");

    await formKit().field("blocked_embed_selectors").fillIn(".ad-unit");
    await formKit().submit();

    assert.strictEqual(saved.type, "crawlers");
    assert.strictEqual(saved.blocked_embed_selectors, ".ad-unit");
  });
});

acceptance("Admin | Embedding | New host", function (needs) {
  let created;

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => (created = null));
  needs.pretender((server, helper) => {
    server.get("/admin/customize/embedding", () =>
      helper.response({
        embedding: { id: "default", embeddable_host_ids: [] },
        embeddable_hosts: [],
        __rest_serializer: "1",
      })
    );
    server.post("/admin/embeddable_hosts", (request) => {
      created = helper.parsePostData(request.requestBody).embeddable_host;
      return helper.response({
        embeddable_host: {
          id: 1,
          host: created.host,
          category_id: 1,
          tags: [],
        },
      });
    });
  });

  test("adds the new host to the hosts list", async function (assert) {
    await visit("/admin/customize/embedding/new");
    await formKit().field("host").fillIn("example.com");
    await formKit().submit();

    assert.strictEqual(created.host, "example.com");
    assert.strictEqual(currentURL(), "/admin/customize/embedding");
    assert
      .dom(".admin-embedding .d-table__body .d-table__row")
      .exists({ count: 1 }, "without reloading the embedding");
    assert
      .dom(".admin-embedding .d-table__body .d-table__cell.--overview")
      .hasText("example.com");
  });
});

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
