import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import EmbeddingCrawlers from "discourse/admin/components/admin-config-areas/embedding-crawlers";
import EmbeddingHosts from "discourse/admin/components/admin-config-areas/embedding-hosts";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";

module(
  "Integration | Component | AdminConfigAreas | Embedding",
  function (hooks) {
    setupRenderingTest(hooks);

    test("hosts offers to add the first host", async function (assert) {
      const embedding = { embeddable_hosts: [] };

      await render(
        <template><EmbeddingHosts @embedding={{embedding}} /></template>
      );

      assert.dom(".admin-embedding__add-host").exists();
      assert.dom(".d-table").doesNotExist();
    });

    test("crawlers saves the selectors", async function (assert) {
      const embedding = {
        allowed_embed_selectors: "article",
        update: async (data) =>
          assert.step(`${data.type}: ${data.allowed_embed_selectors}`),
      };

      await render(
        <template><EmbeddingCrawlers @embedding={{embedding}} /></template>
      );
      await formKit().field("allowed_embed_selectors").fillIn("article, .post");
      await formKit().submit();

      assert.verifySteps(["crawlers: article, .post"]);
    });
  }
);
