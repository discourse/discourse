import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";
import {
  clearRender,
  click,
  fillIn,
  findAll,
  render,
  select,
  settled,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import I18n, { i18n } from "discourse-i18n";
import { usageRoute } from "discourse/plugins/discourse-ai/discourse/components/ai-llm-usages";
import AiModelsList, {
  modelTypes,
} from "discourse/plugins/discourse-ai/discourse/components/ai-models-list";

class AdminPluginNavManagerStub extends Service {
  currentPlugin = { name: "discourse-ai" };
}

module("Integration | Component | AiModelsList", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  hooks.beforeEach(function () {
    this.owner.unregister("service:admin-plugin-nav-manager");
    this.owner.register(
      "service:admin-plugin-nav-manager",
      AdminPluginNavManagerStub
    );
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [] })
    );
  });

  test("maps supported usages to their admin routes", function (assert) {
    const featureRoute = "adminPlugins.show.discourse-ai-features.edit";

    for (const type of [
      "ai_bot",
      "ai_helper",
      "ai_image_caption",
      "ai_summarization",
      "ai_embeddings_semantic_search",
    ]) {
      assert.deepEqual(
        usageRoute({ type, id: 7 }),
        { route: featureRoute, models: [7] },
        `maps ${type} to the feature editor`
      );
    }

    assert.deepEqual(usageRoute({ type: "ai_spam", id: 8 }), {
      route: "adminPlugins.show.discourse-ai-spam",
    });
    assert.deepEqual(usageRoute({ type: "ai_agent", id: 2 }), {
      route: "adminPlugins.show.discourse-ai-agents.edit",
      models: [2],
    });
    assert.deepEqual(usageRoute({ type: "automation", id: 3 }), {
      route: "adminPlugins.show.automation.edit",
      models: ["automation", 3],
    });
    assert.deepEqual(usageRoute({ type: "vision_delegate", id: 4 }), {
      route: "adminPlugins.show.discourse-ai-llms.edit",
      models: [4],
    });
    assert.deepEqual(usageRoute({ type: "ai_spam" }), {
      route: "adminPlugins.show.discourse-ai-spam",
    });
    assert.strictEqual(usageRoute({ type: "ai_bot" }), null);
    assert.strictEqual(usageRoute({ type: "ai_agent" }), null);
    assert.strictEqual(usageRoute({ type: "future_usage", id: 5 }), null);
    assert.strictEqual(usageRoute(null), null);
  });

  test("links known usages and leaves unknown targets as whole plain text labels", async function (assert) {
    this.llms = {
      content: [
        {
          id: 1,
          name: "test-model",
          display_name: "Test model",
          provider: "fake",
          used_by: [
            { type: "ai_agent", id: 2, name: "Research agent" },
            { type: "ai_bot", id: 7 },
            { type: "ai_spam", id: 8 },
            { type: "future_usage", id: 9, name: "Future integration" },
            { type: "automation", name: "Missing target" },
          ],
        },
      ],
      resultSetMeta: { presets: [] },
    };
    this.embeddings = { content: [], resultSetMeta: { presets: [] } };

    await render(
      <template>
        <AiModelsList @embeddings={{this.embeddings}} @llms={{this.llms}} />
      </template>
    );

    const usages = findAll(".ai-llm-list-editor__usages li");
    assert.strictEqual(usages.length, 5, "renders every usage");
    assert.strictEqual(
      usages[0].querySelector("a")?.textContent.trim(),
      "Agent (Research agent)",
      "keeps the complete agent label inside its link"
    );
    assert.strictEqual(
      usages[1].querySelector("a")?.textContent.trim(),
      "AI bot",
      "links a built-in feature"
    );
    assert.strictEqual(
      usages[2].querySelector("a")?.textContent.trim(),
      "Spam",
      "links spam to its dedicated destination"
    );
    assert.strictEqual(
      usages[3].querySelector("a"),
      null,
      "does not guess a route for an unknown usage"
    );
    assert.strictEqual(
      usages[3].textContent.trim(),
      "Future integration",
      "keeps an unknown usage readable"
    );
    assert.strictEqual(
      usages[4].querySelector("a"),
      null,
      "does not link a target with a missing ID"
    );
    assert.strictEqual(
      usages[4].textContent.trim(),
      "Automation (Missing target)",
      "keeps the malformed target label intact"
    );
  });

  test("matches configured models to descriptions by preset ID and exact model name", async function (assert) {
    sinon.replace(
      I18n.translations[I18n.locale].js.discourse_ai.llms,
      "model_description",
      {
        "google-vendor-model-1-0-preview": "Preview model description",
      }
    );
    const provider = "gemini_interactions";
    const name = "vendor/model-1.0:preview";
    const llms = {
      content: [
        { id: 1, provider, name, display_name: "My model" },
        {
          id: 2,
          provider,
          name: "vendor-model-1-0-preview",
          display_name: "Custom model",
        },
      ],
      resultSetMeta: {
        presets: [{ id: "google", provider, models: [{ name }] }],
      },
    };
    const embeddings = { content: [] };

    await render(
      <template>
        <AiModelsList @embeddings={{embeddings}} @llms={{llms}} />
      </template>
    );

    assert
      .dom(`[data-model-id='${name}'] .ai-models-list__description`)
      .hasText("Preview model description");
    assert
      .dom(
        "[data-model-id='vendor-model-1-0-preview'] .ai-models-list__description"
      )
      .doesNotExist(
        "a similar custom ID does not inherit the preset description"
      );
  });

  // parity: plugin-ai.models.list.filter
  test("lists every model type and filters by type", async function (assert) {
    this.llms = {
      content: [
        {
          id: 1,
          name: "test-model",
          display_name: "Test model",
          provider: "fake",
        },
      ],
      resultSetMeta: { presets: [] },
    };
    this.embeddings = {
      content: [{ id: 2, display_name: "Test embedding", provider: "open_ai" }],
      resultSetMeta: { presets: [] },
    };
    this.decisionModels = {
      content: [
        { id: 3, display_name: "Test decision", provider: "system_one" },
        {
          id: -1,
          display_name: "Seeded decision",
          provider: "CDCK",
          seeded: true,
        },
      ],
      resultSetMeta: { presets: [] },
    };
    const type = tracked(null);

    await render(
      <template>
        <AiModelsList
          @decisionModels={{this.decisionModels}}
          @embeddings={{this.embeddings}}
          @llms={{this.llms}}
          @type={{type.value}}
        />
      </template>
    );

    assert.dom(".ai-models-list__row[data-model-type='llm']").exists();
    assert.dom(".ai-models-list__row[data-model-type='embedding']").exists();
    assert
      .dom(".ai-models-list__row[data-model-type='decision']")
      .exists({ count: 2 });
    assert
      .dom("[data-model-id='-1'] .ai-models-list__edit-button")
      .doesNotExist("seeded decision models are read-only");
    assert
      .dom("[data-model-id='-1'] .btn.disabled")
      .exists("seeded decision models show a disabled edit button");
    assert
      .dom("[data-model-id='-1']")
      .includesText("CDCK", "seeded decision models show the hosted provider");
    assert
      .dom(
        ".ai-models-list__row[data-model-type='embedding'] .ai-models-list__type"
      )
      .includesText("Embedding");

    type.value = "embedding";
    await settled();

    assert.dom(".ai-models-list__row").exists({ count: 1 });
    assert.dom(".ai-models-list__row[data-model-type='embedding']").exists();
  });

  test("offers decision models when none are passed", async function (assert) {
    this.llms = { content: [], resultSetMeta: { presets: [] } };
    this.embeddings = {
      content: [{ id: 2, display_name: "Test embedding", provider: "open_ai" }],
      resultSetMeta: { presets: [] },
    };

    await render(
      <template>
        <AiModelsList @embeddings={{this.embeddings}} @llms={{this.llms}} />
      </template>
    );

    assert
      .dom(".d-filter-controls__dropdown option[value='decision']")
      .exists("offers the decision type even without models");
  });

  test("hides the default LLM setting only when filtered to another model type", async function (assert) {
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [
          {
            setting: "ai_default_llm_model",
            value: "1",
            default: "",
            type: "enum",
            valid_values: [{ name: "Test model", value: 1 }],
          },
        ],
      })
    );

    this.llms = {
      content: [
        {
          id: 1,
          name: "test-model",
          display_name: "Test model",
          provider: "fake",
        },
      ],
      resultSetMeta: { presets: [] },
    };
    this.embeddings = { content: [], resultSetMeta: { presets: [] } };
    const type = tracked(null);

    await render(
      <template>
        <AiModelsList
          @embeddings={{this.embeddings}}
          @llms={{this.llms}}
          @type={{type.value}}
        />
      </template>
    );

    assert.dom(".ai-configure-default-llm").exists("shown for all model types");

    type.value = "embedding";
    await settled();

    assert.dom(".ai-configure-default-llm").doesNotExist();

    type.value = "llm";
    await settled();

    assert.dom(".ai-configure-default-llm").exists();
  });
  test("model types are unconditional", function (assert) {
    assert.deepEqual(
      modelTypes(),
      ["llm", "embedding", "decision"],
      "all types are discoverable without workflow availability"
    );
  });

  // parity: plugin-ai.models.list.empty
  test("offers model creation when every list is empty and workflows are disabled", async function (assert) {
    this.siteSettings.enable_discourse_workflows = false;
    const empty = { content: [], resultSetMeta: { presets: [] } };
    await render(
      <template>
        <AiModelsList
          @decisionModels={{empty}}
          @embeddings={{empty}}
          @llms={{empty}}
        />
      </template>
    );
    assert
      .dom(".ai-models-list__new-button")
      .hasText(i18n("discourse_ai.models.new"), "keeps the header button");
    assert
      .dom(".ai-models-list__empty-new-button")
      .hasText(
        i18n("discourse_ai.models.new"),
        "offers creation from the empty state"
      );
    assert
      .dom(".ai-configure-default-llm")
      .doesNotExist("hides the default LLM setting with no LLMs to pick");
  });

  test("the new admin's buttons say Add", async function (assert) {
    this.siteSettings.admin_new_navigation = true;
    const empty = { content: [], resultSetMeta: { presets: [] } };
    await render(
      <template>
        <AiModelsList
          @decisionModels={{empty}}
          @embeddings={{empty}}
          @llms={{empty}}
        />
      </template>
    );

    assert
      .dom(".ai-models-list__empty-new-button")
      .hasText(i18n("discourse_ai.models.add"));
  });

  module("finding a model", function (findHooks) {
    findHooks.beforeEach(async function () {
      const llms = {
        content: [
          { id: 1, name: "a", display_name: "Fast chat", provider: "open_ai" },
          { id: 2, name: "b", display_name: "Deep chat", provider: "google" },
        ],
        resultSetMeta: { presets: [] },
      };
      const embeddings = {
        content: [{ id: 3, display_name: "Vectors", provider: "google" }],
      };
      const type = tracked(null);
      // The page's URL holds the type, so it comes back as an argument.
      this.type = type;
      this.owner.lookup("service:router").transitionTo = ({ queryParams }) =>
        (type.value = queryParams.type);

      this.renderModels = () =>
        render(
          <template>
            <AiModelsList
              @embeddings={{embeddings}}
              @llms={{llms}}
              @type={{type.value}}
            />
          </template>
        );
      await this.renderModels();
    });

    const listedModels = () =>
      findAll(".ai-models-list__name").map((name) => name.textContent.trim());

    // parity: plugin-ai.models.list.search
    test("searches models by name and provider", async function (assert) {
      await fillIn(".admin-filter__input", "CHAT");
      assert.deepEqual(listedModels(), ["Fast chat", "Deep chat"]);

      await fillIn(".admin-filter__input", "google");
      assert.deepEqual(listedModels(), ["Deep chat", "Vectors"]);
    });

    // parity: plugin-ai.models.list.filter-url
    test("keeps the chosen type in the URL", async function (assert) {
      await select(".d-filter-controls__dropdown", "embedding");
      assert.strictEqual(this.type.value, "embedding");
      assert.deepEqual(listedModels(), ["Vectors"]);

      await select(".d-filter-controls__dropdown", "all");
      assert.strictEqual(this.type.value, null);
      assert.deepEqual(listedModels(), ["Fast chat", "Deep chat", "Vectors"]);
    });

    // parity: plugin-ai.models.list.reset
    test("resets the search and the type when nothing matches", async function (assert) {
      await select(".d-filter-controls__dropdown", "embedding");
      await fillIn(".admin-filter__input", "chat");
      assert.dom(".ai-models-list__no-results").exists();

      await click(".ai-models-list__no-results .btn");

      assert.dom(".admin-filter__input").hasValue("");
      assert.dom(".d-filter-controls__dropdown").hasValue("all");
      assert.deepEqual(listedModels(), ["Fast chat", "Deep chat", "Vectors"]);
    });

    test("has one filter row in the new navigation", async function (assert) {
      this.siteSettings.admin_new_navigation = true;
      await clearRender();
      await this.renderModels();

      await fillIn(".d-filter-controls__input", "chat");
      assert.deepEqual(listedModels(), ["Fast chat", "Deep chat"]);
      assert.dom(".admin-filter__input").doesNotExist();

      await select(".d-filter-controls__dropdown", "embedding");
      assert.deepEqual(listedModels(), []);

      await click(".d-filter-controls__no-results .btn");

      assert.dom(".d-filter-controls__input").hasValue("");
      assert.strictEqual(this.type.value, null);
      assert.deepEqual(listedModels(), ["Fast chat", "Deep chat", "Vectors"]);
    });
  });
});
