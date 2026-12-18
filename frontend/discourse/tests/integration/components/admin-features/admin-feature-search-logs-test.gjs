import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureSearchLogs from "discourse/admin/components/admin-feature-search-logs";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";

module("Integration | Component | AdminFeatureSearchLogs", function (hooks) {
  setupRenderingTest(hooks);

  test("lists search terms and reloads for a search type", async function (assert) {
    pretender.get("/admin/logs/search_logs.json", (request) => {
      assert.step(request.queryParams.search_type);
      return response([{ term: "ruby", searches: 3, ctr: 50 }]);
    });

    await render(<template><AdminFeatureSearchLogs /></template>);
    assert.dom(".search-logs-list td.term").hasText("ruby");

    await selectKit(".search-logs-filter").expand();
    await selectKit(".search-logs-filter").selectRowByValue("header");
    assert.verifySteps(["all", "header"]);
  });

  test("reads the period and search type from the URL and writes changes", async function (assert) {
    pretender.get("/admin/logs/search_logs.json", (request) => {
      assert.step(
        `${request.queryParams.period}/${request.queryParams.search_type}`
      );
      return response([]);
    });
    const queryParams = { period: "weekly", searchType: "header" };
    const changed = [];
    const onChange = (params) => changed.push(params);

    await render(
      <template>
        <AdminFeatureSearchLogs
          @onChangeQueryParams={{onChange}}
          @queryParams={{queryParams}}
        />
      </template>
    );
    await selectKit(".search-logs-filter").expand();
    await selectKit(".search-logs-filter").selectRowByValue("all");

    assert.verifySteps(["weekly/header", "weekly/all"]);
    assert.deepEqual(changed, [{ searchType: null }]);
  });
});
