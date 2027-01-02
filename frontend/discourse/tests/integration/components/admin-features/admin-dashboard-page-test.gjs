import { trackedObject } from "@ember/reactive/collections";
import {
  click,
  render,
  settled,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminDashboardPage from "discourse/admin/components/admin-dashboard-page";
import AdminFeatureDashboard from "discourse/admin/components/admin-feature-dashboard";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";

const DASHBOARD = {
  sections: [],
  configuration: { sections: [] },
};

const engagement = (categoryIds) => ({
  kpis: [],
  activity_by_category: { category_ids: categoryIds },
});

// The page's data without its sections, which load themselves once in view.
async function renderPage() {
  let page;
  class Page extends AdminDashboardPage {
    constructor() {
      super(...arguments);
      page = this;
    }

    <template></template>
  }
  const params = trackedObject({});
  const update = (changes) => Object.assign(params, changes);

  await render(
    <template>
      <Page
        @endDate={{params.end_date}}
        @onChangeQueryParams={{update}}
        @range={{params.range}}
        @startDate={{params.start_date}}
      />
    </template>
  );
  return page;
}

module("Integration | Component | AdminDashboardPage", function (hooks) {
  setupRenderingTest(hooks);

  test("loads its sections for the range in the URL", async function (assert) {
    const requests = [];
    pretender.get("/admin/dashboard.json", () =>
      response({ sections: [{ id: "reports" }] })
    );
    pretender.get("/admin/dashboard/sections/reports.json", (request) => {
      requests.push(request.queryParams);
      return response({ id: "reports", data: { items: [] } });
    });
    const noop = () => {};

    await render(
      <template>
        <AdminDashboardPage
          @endDate="2026-03-31"
          @onChangeQueryParams={{noop}}
          @range="custom"
          @startDate="2026-03-01"
        />
      </template>
    );

    await waitUntil(() => requests.length);

    assert.deepEqual(requests, [
      { start_date: "2026-03-01", end_date: "2026-03-31" },
    ]);
    assert.dom(".d-page-header").exists();
    assert
      .dom(".db-site-advice")
      .doesNotExist("problems are on Advanced › Problem checks");
  });

  test("picking a period writes it to the URL", async function (assert) {
    pretender.get("/admin/dashboard.json", () => response(DASHBOARD));
    const changes = [];
    const onChange = (params) => changes.push(params);

    await render(
      <template>
        <AdminDashboardPage @onChangeQueryParams={{onChange}} />
      </template>
    );
    await click(".db-date-range__trigger");
    await click(".d-date-range-picker__preset");

    assert.deepEqual(changes, [
      { range: "last_7_days", start_date: null, end_date: null },
    ]);
  });

  // parity: dashboard.load.failed
  test("shows an error when the dashboard fails to load", async function (assert) {
    pretender.get("/admin/dashboard.json", () => response(500, {}));
    const noop = () => {};

    await render(
      <template><AdminDashboardPage @onChangeQueryParams={{noop}} /></template>
    );

    assert.dom(".db-main__error").exists();
  });

  // parity: dashboard.sections.date-range
  test("changing dates refreshes visible sections without reloading the dashboard", async function (assert) {
    let metadataRequests = 0;
    pretender.get("/admin/dashboard.json", () => {
      metadataRequests++;
      return response({
        sections: [{ id: "traffic" }, { id: "search" }],
      });
    });
    const dates = [];
    pretender.get(
      "/admin/dashboard/sections/traffic.json",
      ({ queryParams }) => {
        dates.push(queryParams);
        return response({ id: "traffic", data: { pageviews: dates.length } });
      }
    );

    const page = await renderPage();
    await page.loadSection("traffic");
    const previous = page.loadedSections.sections[0];

    page.setCustomDateRange(new Date(2026, 6, 18), new Date(2026, 6, 24));
    await page.loadSection("search", { isIntersecting: false });
    const refresh = page.loadSection("traffic", { isIntersecting: true });
    assert.false(page.loadingSlider.loading, "only the section is busy");
    assert.strictEqual(
      page.loadedSections.sections[0].startDate,
      previous.startDate,
      "the old data keeps its date context during refresh"
    );
    await refresh;

    assert.strictEqual(metadataRequests, 1, "the layout is reused");
    assert.deepEqual(
      dates[1],
      { start_date: "2026-07-18", end_date: "2026-07-24" },
      "the section receives the new dates"
    );
    assert.strictEqual(
      page.loadedSections.sections[0].data.pageviews,
      2,
      "the new data replaces the previous result"
    );
  });

  test("retrying a failed date refresh keeps the picked categories", async function (assert) {
    pretender.get("/admin/dashboard.json", () =>
      response({ sections: [{ id: "engagement" }] })
    );
    const replies = [
      response({ data: engagement([3]) }),
      response(429, {}),
      response({ data: engagement([]) }),
    ];
    pretender.get("/admin/dashboard/sections/engagement.json", () =>
      replies.shift()
    );
    pretender.get("/admin/reports/activity_by_category.json", () =>
      response({ report: { data: [] } })
    );
    const params = trackedObject({});
    const update = (changes) => Object.assign(params, changes);
    await render(
      <template>
        <AdminDashboardPage
          @endDate={{params.end_date}}
          @onChangeQueryParams={{update}}
          @range={{params.range}}
          @startDate={{params.start_date}}
        />
      </template>
    );
    await waitFor(".db-activity");

    await click(".db-date-range__trigger");
    await click(".d-date-range-picker__preset");
    await waitFor(".db-skeleton [role=alert]");
    assert.dom(".db-activity").isNotVisible("old numbers are hidden");

    await click(".db-skeleton [role=alert] button");

    assert.dom(".db-activity").isVisible();
    assert.strictEqual(
      selectKit(".db-activity .multiple-categories-selector").header().value(),
      "3"
    );
  });

  test("a manual refresh supersedes an in-flight section request", async function (assert) {
    const page = await renderPage();
    page.loadedSections = { sections: [{ id: "reports" }] };
    const pending = Promise.withResolvers();
    const fetchSection = sinon.stub(AdminDashboard, "fetchSection");
    fetchSection.onFirstCall().returns(pending.promise);
    fetchSection.onSecondCall().resolves({ data: { items: [{ key: "new" }] } });

    const firstRequest = page.loadSection("reports");
    await page.refreshSection("reports");
    pending.resolve({ data: { items: [{ key: "obsolete" }] } });
    await firstRequest;

    assert.deepEqual(
      page.loadedSections.sections[0].data.items,
      [{ key: "new" }],
      "the earlier result is discarded"
    );
  });

  test("rapid configuration saves run in order and keep the latest date range", async function (assert) {
    const page = await renderPage();
    page.loadedSections = {
      sections: [{ id: "traffic" }, { id: "search" }],
      configuration: {
        sections: [
          { id: "traffic", visible: false },
          { id: "search", visible: true },
        ],
      },
    };
    const saves = [];
    pretender.put(
      "/admin/dashboard/configuration.json",
      (request) =>
        new Promise((resolve) =>
          saves.push({
            resolve,
            sections: JSON.parse(request.requestBody).sections,
          })
        )
    );

    const fetchSection = sinon
      .stub(AdminDashboard, "fetchSection")
      .resolves({ data: {} });
    page.toggleSection("traffic");
    page.reorderSections(1, 0);
    page.setPeriod("last_7_days");
    await waitUntil(() => saves.length > 0);
    assert.strictEqual(saves.length, 1);
    saves[0].resolve(response({}));
    await waitUntil(() => saves.length === 2);
    assert.true(page.loadedSections.sections[1].configurationPending);
    await page.loadSection("traffic");
    assert.false(fetchSection.called, "waits for the new layout to be saved");
    saves[1].resolve(response({}));
    await settled();

    assert.deepEqual(saves[1].sections, [
      { id: "search", visible: true },
      { id: "traffic", visible: true },
    ]);
    assert.false(page.loadedSections.sections[1].configurationPending);
    await page.loadSection("traffic");
    assert.strictEqual(
      fetchSection.firstCall.args[1].startDate,
      page.loadedSections.startDate,
      "loads the newly visible section for the latest range"
    );
  });
});

module("Integration | Component | AdminFeatureDashboard", function (hooks) {
  setupRenderingTest(hooks);

  test("renders the dashboard without its own page header", async function (assert) {
    pretender.get("/admin/dashboard.json", () => response(DASHBOARD));
    const changes = [];
    const onChange = (params) => changes.push(params);
    const queryParams = {};

    await render(
      <template>
        <AdminFeatureDashboard
          @onChangeQueryParams={{onChange}}
          @queryParams={{queryParams}}
        />
      </template>
    );

    assert.dom(".d-page-header").doesNotExist();
    assert.dom(".d-page-subheader__actions .db-date-range__trigger").exists();
    assert.dom(".db-main").exists();

    await click(".db-date-range__trigger");
    await click(".d-date-range-picker__preset:nth-child(2)");

    assert.deepEqual(
      changes,
      [{ range: null, start_date: null, end_date: null }],
      "the default range stays out of the URL"
    );
  });

  // parity: dashboard.configure.refused
  test("a section is switched back when the change is refused", async function (assert) {
    this.currentUser.admin = true;
    pretender.get("/admin/dashboard.json", () =>
      response({
        sections: [],
        configuration: { sections: [{ id: "search", visible: false }] },
      })
    );
    pretender.put("/admin/dashboard/configuration.json", () =>
      response(422, { errors: ["Not now"] })
    );
    const noop = () => {};

    await render(
      <template>
        <AdminDashboardPage @onChangeQueryParams={{noop}} />
        <DialogHolder />
      </template>
    );
    await click(".db-configure-trigger");
    await click(".db-configure .d-toggle-switch__checkbox");

    assert.dom(".dialog-body").includesText("Not now");
    assert
      .dom(".db-configure .d-toggle-switch__checkbox")
      .hasAria("checked", "false");
  });
});
