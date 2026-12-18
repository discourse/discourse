import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureEmbedding from "discourse/admin/components/admin-feature-embedding";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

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

  test("edits today's crawler settings in the Crawlers tab", async function (assert) {
    await render(
      <template><AdminFeatureEmbedding @page="crawlers" /></template>
    );
    await waitFor(".admin-embedding form");

    assert.form().field("allowed_embed_selectors").hasValue("article");
    assert.dom(".admin-embedding__header-add-host").doesNotExist();
  });
});
