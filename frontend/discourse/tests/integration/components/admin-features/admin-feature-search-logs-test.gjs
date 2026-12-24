import { click, render, select } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureSearchLogs from "discourse/admin/components/admin-feature-search-logs";
import { TabQueryParams } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const TYPE = ".d-filter-controls__dropdown";

module("Integration | Component | AdminFeatureSearchLogs", function (hooks) {
  setupRenderingTest(hooks);

  test("lists search terms and reloads for a search type", async function (assert) {
    pretender.get("/admin/logs/search_logs.json", (request) => {
      assert.step(request.queryParams.search_type);
      return response([{ term: "ruby", searches: 3, ctr: 50 }]);
    });

    await render(<template><AdminFeatureSearchLogs /></template>);
    assert.dom(".search-logs-list td.term").hasText("ruby");

    await select(TYPE, "header");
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
    await select(TYPE, "all");

    assert.verifySteps(["weekly/header", "weekly/all"]);
    assert.deepEqual(changed, [{ searchType: null }]);
  });

  test("asks for the dates picked", async function (assert) {
    pretender.get("/admin/logs/search_logs.json", ({ queryParams }) => {
      assert.step(
        [
          queryParams.period,
          queryParams.start_date,
          queryParams.end_date,
        ].join()
      );
      return response([{ term: "ruby", searches: 3, ctr: 50 }]);
    });
    const params = new TabQueryParams({
      startDate: "2026-01-05",
      endDate: "2026-01-07",
    });

    await render(
      <template>
        <AdminFeatureSearchLogs
          @onChangeQueryParams={{params.change}}
          @queryParams={{params.values}}
        />
      </template>
    );
    await click(".db-date-range__trigger");
    await click(
      '.d-date-range-picker__day[aria-label="January 6, 2026"]:not(.--muted)'
    );
    await click(
      '.d-date-range-picker__day[aria-label="January 8, 2026"]:not(.--muted)'
    );
    await click(".d-date-range-picker__apply");
    assert.deepEqual(params.values, {
      period: null,
      startDate: "2026-01-06",
      endDate: "2026-01-08",
    });

    await click(".db-date-range__trigger");
    await click(".d-date-range-picker__preset:first-child");
    assert.deepEqual(params.values, {
      period: "all",
      startDate: null,
      endDate: null,
    });
    assert.verifySteps([
      ",2026-01-05,2026-01-07",
      ",2026-01-06,2026-01-08",
      "all,,",
    ]);
  });

  test("says so when a filter's logs can't load, and tries it again", async function (assert) {
    let failing = false;
    pretender.get("/admin/logs/search_logs.json", ({ queryParams }) => {
      assert.step(queryParams.search_type);
      return failing
        ? response(500, {})
        : response([{ term: "ember", searches: 5, ctr: 20 }]);
    });
    await render(<template><AdminFeatureSearchLogs /></template>);
    assert.dom(".search-logs-list td.term").hasText("ember");

    failing = true;
    await select(TYPE, "header");
    assert.dom(".admin-load-error").exists();
    assert.dom(".search-logs-list").doesNotExist();

    failing = false;
    await click(".admin-load-error .btn-primary");
    assert.dom(".search-logs-list td.term").hasText("ember");
    assert.verifySteps(["all", "header", "header"]);
  });
});
