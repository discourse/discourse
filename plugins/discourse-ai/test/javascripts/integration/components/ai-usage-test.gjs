import Service from "@ember/service";
import { click, render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import AiUsage from "discourse/plugins/discourse-ai/discourse/components/ai-usage";

module("Integration | Component | AiUsage", function (hooks) {
  setupRenderingTest(hooks);

  test("shows all users in a single table", async function (assert) {
    await renderUsage(24);

    assert
      .dom(".ai-usage__users-table")
      .exists({ count: 1 }, "renders one users table");
    assert
      .dom(".ai-usage__users-row")
      .exists({ count: 24 }, "renders every user");
  });

  test("splits larger user lists across two tables", async function (assert) {
    await renderUsage(25);

    assert
      .dom(".ai-usage__users-table")
      .exists({ count: 2 }, "renders two users tables");
    assert
      .dom(".ai-usage__users-row")
      .exists({ count: 25 }, "renders every user");
  });

  test("filters by feature and model with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.owner.unregister("service:router");
    this.owner.register(
      "service:router",
      class extends Service {
        transitionTo() {}
      }
    );
    const asked = [];
    const everything = Promise.withResolvers();
    pretender.get(
      "/admin/plugins/discourse-ai/ai-usage-report.json",
      ({ queryParams: { feature, model } }) => {
        asked.push([feature, model]);
        return feature || model
          ? response({ summary: {}, users: [] })
          : everything.promise;
      }
    );
    const report = { features: [], models: [], summary: {}, users: [] };
    const queryParams = { feature: "summarize", model: "3" };
    const feature = ".ai-usage__feature-selector";
    const model = ".ai-usage__model-selector";

    const rendered = render(
      <template>
        <AiUsage @model={{report}} @queryParams={{queryParams}} />
      </template>
    );
    await waitFor(`${model} [role='combobox']`);

    assert.dSelect(feature).hasLabel("summarize");
    assert
      .dom(`${model} [role='combobox']`)
      .hasValue("", "waits for the model's name");

    everything.resolve(
      response({
        ...report,
        features: [
          { feature_name: "summarize" },
          { feature_name: "translate" },
        ],
        models: [
          { id: 3, llm: "First model" },
          { id: 4, llm: "Second model" },
        ],
      })
    );
    await rendered;

    assert.dom(`${feature} [role='combobox']`).hasAria("label", "Feature");
    assert.dom(`${model} [role='combobox']`).hasAria("label", "Model");
    assert.dSelect(model).hasLabel("First model");

    await dSelect(feature).select("translate");
    await dSelect(model).select("4");

    assert.deepEqual(asked.at(-1), ["translate", "4"]);

    await dSelect(feature).open();
    await click("[role='option'].--none");

    assert.deepEqual(asked.at(-1), [undefined, "4"]);
  });
});

async function renderUsage(userCount) {
  const model = {
    features: [],
    models: [],
    summary: {},
    users: Array.from({ length: userCount }, (_, index) => ({
      avatar_template: "/letter_avatar_proxy/v4/letter/u/45deac/{size}.png",
      username: `user-${index}`,
      usage_count: 1,
      total_tokens: 1,
      total_spending: 0,
    })),
  };
  const queryParams = {};

  pretender.get("/admin/plugins/discourse-ai/ai-usage-report.json", () =>
    response(model)
  );

  await render(
    <template>
      <AiUsage @model={{model}} @queryParams={{queryParams}} />
    </template>
  );
}
