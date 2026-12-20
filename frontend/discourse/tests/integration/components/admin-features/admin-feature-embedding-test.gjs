import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureEmbedding from "discourse/admin/components/admin-feature-embedding";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminFeatureEmbedding", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/customize/embedding", () =>
      response({
        __rest_serializer: "1",
        embedding: {
          id: "default",
          base_url: "http://localhost",
          allowed_embed_selectors: "article",
          embeddable_host_ids: [1],
        },
        embeddable_hosts: [{ id: 1, host: "blog.example.com", category_id: 1 }],
      })
    );
  });

  test("lists today's embeddable hosts in the Hosts tab", async function (assert) {
    await render(<template><AdminFeatureEmbedding @page="hosts" /></template>);
    await waitFor(".admin-embedding .d-table__body");

    assert
      .dom(".admin-embedding .d-table__body .d-table__row")
      .exists({ count: 1 })
      .includesText("blog.example.com");
    assert.dom(".admin-embedding__header-add-host").exists("can add a host");
  });

  test("an empty Hosts tab shows its add action once", async function (assert) {
    pretender.get("/admin/customize/embedding", () =>
      response({
        __rest_serializer: "1",
        embedding: { id: "default", embeddable_host_ids: [] },
        embeddable_hosts: [],
      })
    );

    await render(<template><AdminFeatureEmbedding @page="hosts" /></template>);
    await waitFor(".admin-embedding__add-host");

    assert.dom(".d-page-subheader").doesNotExist();
  });

  // parity: embedding.crawlers.description
  test("edits today's crawler settings in the Crawlers tab", async function (assert) {
    await render(
      <template><AdminFeatureEmbedding @page="crawlers" /></template>
    );
    await waitFor(".admin-embedding form");

    assert.form().field("allowed_embed_selectors").hasValue("article");
    assert
      .dom(".admin-embedding .admin-config-area-card__title")
      .hasText("Content extraction", "its fields sit in a card");
    assert
      .dom(".admin-embedding .admin-config-area-card__description")
      .hasText(
        i18n("admin.embedding.crawlers_description"),
        "the card explains the crawler settings as today's page does"
      );
    assert.dom(".admin-embedding__header-add-host").doesNotExist();
  });

  // parity: embedding.crawlers
  test("saves today's crawler settings from the Crawlers tab", async function (assert) {
    let saved;
    pretender.put("/admin/customize/embedding", (request) => {
      saved = parsePostData(request.requestBody).embedding;
      return response({ embedding: { id: "default" } });
    });

    await render(
      <template><AdminFeatureEmbedding @page="crawlers" /></template>
    );
    await waitFor(".admin-embedding form");
    await formKit().field("blocked_embed_selectors").fillIn(".ad-unit");
    await formKit().submit();

    assert.strictEqual(saved.type, "crawlers");
    assert.strictEqual(saved.blocked_embed_selectors, ".ad-unit");
  });
});
