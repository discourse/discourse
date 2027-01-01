import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import PreloadStore from "discourse/lib/preload-store";
import adminSearchFixtures from "discourse/tests/fixtures/admin-search-fixtures";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Discourse AI | Admin search keywords", function (needs) {
  needs.user({ admin: true });
  needs.settings({ discourse_ai_enabled: true });

  needs.hooks.beforeEach(() => {
    PreloadStore.store("visiblePlugins", [
      {
        name: "discourse-ai",
        enabled: true,
        admin_route: {
          location: "discourse-ai",
          label: "discourse_ai.title",
          full_location: "adminPlugins.show",
          use_new_show_route: true,
        },
      },
    ]);
  });

  needs.pretender((server, helper) => {
    server.get("/admin/search/all.json", () =>
      helper.response(cloneJSON(adminSearchFixtures["/admin/search/all.json"]))
    );
  });

  // parity: search.plugin-page-keywords
  test("the Tools page is found by its MCP words", async function (assert) {
    await visit("/admin");
    const dataSource = this.container.lookup(
      "service:admin-search-data-source"
    );
    await dataSource.buildMap();

    for (const word of ["mcp", "mcp server", "model context protocol"]) {
      const urls = dataSource.search(word).map((result) => result.url);
      assert.true(
        urls.some((url) =>
          url.endsWith("/admin/plugins/discourse-ai/ai-tools")
        ),
        `"${word}" finds Tools`
      );
    }
  });
});
