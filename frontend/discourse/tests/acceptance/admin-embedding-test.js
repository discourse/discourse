import { visit } from "@ember/test-helpers";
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
