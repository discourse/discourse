import { click, fillIn, render, triggerEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminReport, {
  updateReportFilters,
} from "discourse/admin/components/admin-report";
import { registerAdminReportRelatedItemsRenderer } from "discourse/admin/lib/admin-report-related-items";
import reportsBulkFixtures from "discourse/tests/fixtures/reports-bulk";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminReport", function (hooks) {
  setupRenderingTest(hooks);

  test("clearing a group filter removes it", function (assert) {
    assert.deepEqual(
      updateReportFilters({ group: 88 }, "group", null),
      {},
      "omits the group filter"
    );
  });

  test("default", async function (assert) {
    await render(
      <template><AdminReport @dataSourceName="signups" /></template>
    );

    assert.dom(".admin-report.signups").exists();
    assert.dom(".admin-report-table").exists("defaults to table mode");
    assert
      .dom(".d-page-subheader .d-page-subheader__title")
      .hasText("Signups", "has a title");

    await triggerEvent(".fk-d-tooltip__trigger", "pointermove");
    assert
      .dom(".fk-d-tooltip__content")
      .includesText(
        "New account registrations for this period",
        "shows the description in a tooltip"
      );

    assert
      .dom(".admin-report-table thead tr th:first-child .sort-btn")
      .hasText("Day", "has col headers");

    assert
      .dom(".admin-report-table thead tr th:nth-child(2) .sort-btn")
      .hasText("Count", "has col headers");

    assert
      .dom(".admin-report-table tbody tr:nth-child(1) td:nth-child(1)")
      .hasText("June 16, 2018", "has rows");

    assert
      .dom(".admin-report-table tbody tr:nth-child(1) td:nth-child(2)")
      .hasText("12", "has rows");

    assert.dom(".total-row").exists("has totals");

    await click(".admin-report-table-header.y .sort-btn");

    assert
      .dom(".admin-report-table tbody tr:nth-child(1) td:nth-child(2)")
      .hasText("7", "can sort rows");
  });

  test("onDataLoaded", async function (assert) {
    let loadedReport;
    const onDataLoaded = (report) => (loadedReport = report);

    await render(
      <template>
        <AdminReport @dataSourceName="signups" @onDataLoaded={{onDataLoaded}} />
      </template>
    );

    assert.strictEqual(
      loadedReport?.type,
      "signups",
      "calls onDataLoaded with the fetched report once it's loaded"
    );
  });

  test("options", async function (assert) {
    this.options = {
      table: {
        perPage: 4,
        total: false,
      },
    };

    await render(
      <template>
        <AdminReport
          @dataSourceName="signups"
          @reportOptions={{this.options}}
        />
      </template>
    );

    assert.dom(".pagination").exists("paginates the results");
    assert
      .dom(".pagination button")
      .exists({ count: 3 }, "creates the correct number of pages");

    assert.dom(".totals-sample-table").doesNotExist("hides totals");
  });

  // parity: reports.show.table-pages
  test("shows the rows of the page picked", async function (assert) {
    const options = { table: { perPage: 4 } };
    const firstDay =
      ".admin-report-table tbody tr:nth-child(1) td:nth-child(1)";

    await render(
      <template>
        <AdminReport @dataSourceName="signups" @reportOptions={{options}} />
      </template>
    );
    assert.dom(firstDay).hasText("June 16, 2018");

    await click(".pagination button:nth-child(2)");
    assert.dom(firstDay).hasText("June 20, 2018");
    assert.dom(".pagination .is-current").hasText("2");
  });

  const SIGNUPS = {
    ...reportsBulkFixtures["/admin/reports/bulk"].reports[0],
    prev_data: null,
  };
  const SERIES = [{ label: "New", color: "#aabbcc", data: SIGNUPS.data }];

  for (const [mode, data] of [
    ["radar", SERIES],
    ["stacked_line_chart", SERIES],
    ["counters", SIGNUPS.data],
    ["inline_table", [{ key: "admins", x: "Admins", y: 3, url: "/u" }]],
  ]) {
    // parity: reports.show.other-modes
    test(`shows a plugin's report in ${mode} mode`, async function (assert) {
      pretender.get("/admin/reports/bulk", () =>
        response({ reports: [{ ...SIGNUPS, modes: [mode], data }] })
      );

      await render(
        <template><AdminReport @dataSourceName="signups" /></template>
      );

      assert.dom(`.admin-report-${mode.replaceAll("_", "-")}`).exists();
    });
  }

  // parity: reports.show.mode-chart-table
  test("switch modes", async function (assert) {
    let requestParams;

    pretender.get("/admin/reports/bulk", (request) => {
      requestParams = request.queryParams;
      return response(reportsBulkFixtures["/admin/reports/bulk"]);
    });

    await render(
      <template>
        <AdminReport
          @dataSourceName="signups"
          @showFilteringUI={{true}}
          @showRelatedItems={{true}}
        />
      </template>
    );

    await click(".mode-btn.chart");

    assert.dom(".admin-report-table").doesNotExist("removes the table");
    assert.dom(".admin-report-chart").exists("shows the chart");
    assert.dom(".admin-report-related-items").exists("shows the related users");
    assert
      .dom(".admin-report-related-items__user-link")
      .hasAttribute("href", "/u/dana_whitfield", "links to the user profile");
    assert
      .dom(".admin-report-related-items__limit")
      .hasText(
        "Showing the newest 1 of 3.",
        "discloses that the list is limited"
      );
    assert.strictEqual(
      requestParams["reports[signups][include_related_items]"],
      "true",
      "requests the related-item payload"
    );
  });

  test("does not render related items unless requested", async function (assert) {
    await render(
      <template>
        <AdminReport @dataSourceName="signups" @showFilteringUI={{true}} />
      </template>
    );

    await click(".mode-btn.chart");

    assert
      .dom(".admin-report-related-items")
      .doesNotExist("keeps dashboard-style reports compact");
  });

  test("keeps table values plain when a renderer omits its optional summary component", async function (assert) {
    registerAdminReportRelatedItemsRenderer("signups", {
      relatedItemsComponent: Object,
    });

    await render(
      <template>
        <AdminReport @dataSourceName="signups" @showRelatedItems={{true}} />
      </template>
    );

    assert
      .dom(".admin-report-table-summary")
      .doesNotExist("does not use the core user-summary fallback");
    assert
      .dom(".admin-report-table tbody tr:first-child td:nth-child(2)")
      .hasText("12", "retains the report value");
  });

  // parity: reports.show.error.timeout
  test("timeout", async function (assert) {
    await render(
      <template><AdminReport @dataSourceName="signups_timeout" /></template>
    );

    assert.dom(".alert-error.timeout").exists("displays a timeout error");
  });

  // parity: reports.show.no-data
  test("no data", async function (assert) {
    await render(<template><AdminReport @dataSourceName="posts" /></template>);

    assert.dom(".no-data").exists("displays a no data alert");
  });

  // parity: reports.show.error.exception
  test("exception", async function (assert) {
    await render(
      <template><AdminReport @dataSourceName="signups_exception" /></template>
    );

    assert.dom(".alert-error.exception").exists("displays an error");
  });

  // parity: reports.show.error.rate-limited
  test("rate limited", async function (assert) {
    pretender.get("/admin/reports/bulk", () =>
      response(429, {
        errors: [
          "You’ve performed this action too many times. Please wait 10 seconds before trying again.",
        ],
        error_type: "rate_limit",
        extras: { wait_seconds: 10 },
      })
    );

    await render(
      <template>
        <AdminReport @dataSourceName="signups_rate_limited" />
      </template>
    );

    assert
      .dom(".alert-error.rate-limited")
      .exists("displays a rate limited error");
  });

  test("post edits", async function (assert) {
    await render(
      <template><AdminReport @dataSourceName="post_edits" /></template>
    );

    assert
      .dom(".admin-report.post-edits")
      .exists("displays the post edits report");
  });

  // parity: reports.show.error.not-found
  test("not found", async function (assert) {
    await render(
      <template><AdminReport @dataSourceName="not_found" /></template>
    );

    assert.dom(".alert-error.not-found").exists("displays a not found error");
  });

  module("grouping date range updates", function () {
    // parity: reports.show.grouping-date-range
    test("changing grouping to weekly updates date range to 3 months", async function (assert) {
      const refreshArgs = [];
      const refreshCallback = (options) => {
        refreshArgs.push(options);
      };
      await render(
        <template>
          <AdminReport
            @dataSourceName="signups"
            @onRefresh={{refreshCallback}}
            @showFilteringUI={{true}}
          />
        </template>
      );

      await click(".mode-btn.chart");

      refreshArgs.length = 0;
      await click(".chart-grouping.weekly");

      assert.strictEqual(refreshArgs.length, 1, "refresh is called once");
      assert.strictEqual(refreshArgs[0].chartGrouping, "weekly");

      const expectedStart = moment().subtract(3, "months").startOf("day");
      assert.strictEqual(
        refreshArgs[0].startDate.format("YYYY-MM-DD"),
        expectedStart.format("YYYY-MM-DD")
      );
    });

    test("changing grouping to monthly updates date range to 12 months", async function (assert) {
      const refreshArgs = [];
      const refreshCallback = (options) => {
        refreshArgs.push(options);
      };
      await render(
        <template>
          <AdminReport
            @dataSourceName="signups"
            @onRefresh={{refreshCallback}}
            @showFilteringUI={{true}}
          />
        </template>
      );

      await click(".mode-btn.chart");

      refreshArgs.length = 0;
      await click(".chart-grouping.monthly");

      assert.strictEqual(refreshArgs.length, 1, "refresh is called once");
      assert.strictEqual(refreshArgs[0].chartGrouping, "monthly");

      const expectedStart = moment().subtract(12, "months").startOf("day");
      assert.strictEqual(
        refreshArgs[0].startDate.format("YYYY-MM-DD"),
        expectedStart.format("YYYY-MM-DD")
      );
    });

    test("changing grouping to daily updates date range to 1 month", async function (assert) {
      const refreshArgs = [];
      const refreshCallback = (options) => {
        refreshArgs.push(options);
      };
      await render(
        <template>
          <AdminReport
            @dataSourceName="signups"
            @onRefresh={{refreshCallback}}
            @showFilteringUI={{true}}
          />
        </template>
      );

      await click(".mode-btn.chart");
      await click(".chart-grouping.monthly");

      refreshArgs.length = 0;
      await click(".chart-grouping.daily");

      assert.strictEqual(refreshArgs.length, 1, "refresh is called once");
      assert.strictEqual(refreshArgs[0].chartGrouping, "daily");

      const expectedStart = moment().subtract(1, "month").startOf("day");
      assert.strictEqual(
        refreshArgs[0].startDate.format("YYYY-MM-DD"),
        expectedStart.format("YYYY-MM-DD")
      );
    });

    test("after manually changing dates, changing grouping does not override the date range", async function (assert) {
      const refreshArgs = [];
      const refreshCallback = (options) => {
        refreshArgs.push(options);
      };
      await render(
        <template>
          <AdminReport
            @dataSourceName="signups"
            @onRefresh={{refreshCallback}}
            @showFilteringUI={{true}}
          />
        </template>
      );

      await click(".mode-btn.chart");

      await fillIn(".from.d-date-time-input .date-picker", "2025-01-01");

      refreshArgs.length = 0;
      await click(".chart-grouping.monthly");

      assert.strictEqual(refreshArgs.length, 1, "refresh is called once");
      assert.strictEqual(refreshArgs[0].chartGrouping, "monthly");

      assert.strictEqual(
        refreshArgs[0].startDate.format("YYYY-MM-DD"),
        "2025-01-01",
        "does not override the custom start date"
      );
    });
  });
});
