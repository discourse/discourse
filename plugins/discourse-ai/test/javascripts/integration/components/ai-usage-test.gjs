import Service from "@ember/service";
import { click, fillIn, findAll, render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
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

  // parity: plugin-ai.usage.filter.custom-dates
  test("loads custom dates once they're applied", async function (assert) {
    sinon.stub(this.owner.lookup("service:router"), "transitionTo");
    const requests = await renderUsage(
      1,
      {},
      {
        period: "custom",
        start_date: "2026-01-05",
        end_date: "2026-01-31",
      }
    );
    requests.length = 0;

    await fillIn(
      ".ai-usage__custom-date-pickers .to .date-picker",
      "2026-01-20"
    );
    assert.deepEqual(requests, [], "waits for the button");

    await click(".ai-usage__custom-date-pickers > .btn");

    assert.strictEqual(requests.length, 1);
    assert.strictEqual(requests[0].start_date, "2026-01-05");
    assert.strictEqual(requests[0].end_date, "2026-01-20");
    assert.strictEqual(requests[0].timezone, "Australia/Brisbane");
  });

  test("one date button has the periods and the calendar in the new navigation", async function (assert) {
    this.siteSettings.admin_new_navigation = true;
    sinon.stub(this.owner.lookup("service:router"), "transitionTo");
    const requests = await renderUsage(1);
    assert.dom(".ai-usage__period-buttons").doesNotExist();
    assert
      .dom(".db-date-range__trigger")
      .hasText(i18n("date_range_picker.presets.last_30_days"));

    requests.length = 0;
    await click(".db-date-range__trigger");
    await click(".d-date-range-picker__preset");
    assert
      .dom(".db-date-range__trigger")
      .hasText(i18n("discourse_ai.usage.periods.last_day"));

    const today = `.d-date-range-picker__day[aria-label="${moment().format("LL")}"]:not(.--muted)`;
    await click(".db-date-range__trigger");
    await click(today);
    await click(today);
    await click(".d-date-range-picker__apply");

    assert.strictEqual(requests.length, 2);
    assert.strictEqual(requests[1].start_date, moment().format("YYYY-MM-DD"));
    assert.strictEqual(requests[1].end_date, moment().format("YYYY-MM-DD"));
  });

  // parity: plugin-ai.usage.features.included-cost
  test("counts only the usage a plan doesn't include as a feature's cost", async function (assert) {
    const included = {
      llm: "Hosted",
      credit_allocation: {},
      total_spending: 5,
    };
    const paid = { llm: "Paid", total_spending: 2 };
    const feature = (feature_name) => ({
      feature_name,
      usage_count: 1,
      total_tokens: 1,
      total_spending: 7,
    });
    await renderUsage(1, {
      features: [feature("summarize"), feature("spam"), feature("bot")],
      feature_models: {
        summarize: [included],
        spam: [paid],
        bot: [included, paid],
      },
    });

    assert.deepEqual(
      findAll(".ai-usage__features-row td:last-child").map((cost) =>
        cost.textContent.trim()
      ),
      [i18n("discourse_ai.usage.included_in_plan"), "$7.00", "$2.00"]
    );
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
    await waitFor(model);

    assert.dSelect(feature).hasLabel("summarize");
    assert.dSelect(model).hasLabel("", "waits for the model's name");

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

    assert.dom(dSelect(feature).combobox()).hasAria("label", "Feature");
    assert.dom(dSelect(model).combobox()).hasAria("label", "Model");
    assert.dSelect(model).hasLabel("First model");

    await dSelect(feature).select("translate");
    await dSelect(model).select("4");

    assert.deepEqual(asked.at(-1), ["translate", "4"]);

    await dSelect(feature).selectNone();

    assert.deepEqual(asked.at(-1), [undefined, "4"]);
  });
});

async function renderUsage(userCount, report = {}, queryParams = {}) {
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
    ...report,
  };
  const requests = [];

  pretender.get(
    "/admin/plugins/discourse-ai/ai-usage-report.json",
    (request) => {
      requests.push(request.queryParams);
      return response(model);
    }
  );

  await render(
    <template>
      <AiUsage @model={{model}} @queryParams={{queryParams}} />
    </template>
  );

  return requests;
}
