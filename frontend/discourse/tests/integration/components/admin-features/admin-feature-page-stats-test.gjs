import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeaturePageStats from "discourse/admin/components/admin-feature-page-stats";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const URL = "/admin/feature-summaries/workflows.json";

module("Integration | Component | AdminFeaturePageStats", function (hooks) {
  setupRenderingTest(hooks);

  test("shows the page's numbers, linked where they have a page", async function (assert) {
    pretender.get(URL, () =>
      response({
        numbers: [
          {
            heading: "Last 7 days",
            items: [
              { label: "Executions", value: 0, url: "/admin/executions" },
              { label: "Failure rate", value: "2.3%", formatted: "2.3%" },
            ],
          },
        ],
      })
    );

    await render(
      <template><AdminFeaturePageStats @page="workflows" /></template>
    );

    assert.dom(".admin-feature-page-stats h2").hasText("Last 7 days");
    assert.dom(".d-stat-tile").exists({ count: 2 });
    assert
      .dom("a.d-stat-tile__value")
      .hasText("0")
      .hasAttribute("href", "/admin/executions");
    assert.dom(".d-stat-tile:last-child").includesText("2.3%");
  });

  test("shows nothing when the numbers can't load", async function (assert) {
    pretender.get(URL, () => response(500, {}));

    await render(
      <template><AdminFeaturePageStats @page="workflows" /></template>
    );

    assert.dom(".admin-feature-page-stats").doesNotExist();
  });
});
