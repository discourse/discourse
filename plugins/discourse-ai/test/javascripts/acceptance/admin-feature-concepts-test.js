import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const CONCEPTS = "/admin/plugins/discourse-ai/ai-concepts";

acceptance("AI concepts, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ discourse_ai_enabled: true, admin_new_navigation: true });
  needs.pretender((server, helper) => {
    server.get("/admin/plugins/discourse-ai.json", () =>
      helper.response({
        id: "discourse-ai",
        name: "discourse-ai",
        enabled: true,
        has_settings: true,
        humanized_name: "AI",
        admin_route: {
          label: "discourse_ai.title",
          location: "discourse-ai",
          use_new_show_route: true,
        },
      })
    );
    server.get(`${CONCEPTS}.json`, () =>
      helper.response({ ai_concepts: [], meta: {} })
    );
    server.get(`${CONCEPTS}/2.json`, () => [404, {}, ""]);
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });

  test("a deleted concept's page leaves the app working", async function (assert) {
    addAdminFeature({
      section: "ai",
      item: {
        id: "concepts",
        name: "Concepts",
        icon: "robot",
        plugin: "discourse-ai",
      },
      tabs: [
        {
          id: "concepts",
          name: "Concepts",
          route: "adminPlugins.show.discourse-ai-concepts",
          routeModels: ["discourse-ai"],
          href: CONCEPTS,
          plugin: "discourse-ai",
        },
      ],
    });

    await visit(CONCEPTS);
    await visit(`${CONCEPTS}/2/edit`);

    assert.dom(".page-not-found").exists();

    await visit(CONCEPTS);

    assert.dom(".page-not-found").doesNotExist();
    assert.dom("[data-feature-id='concepts'] .ai-concepts-list").exists();
  });
});
