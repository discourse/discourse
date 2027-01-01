import { trackedObject } from "@ember/reactive/collections";
import { click, render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminDashboardPage from "discourse/admin/components/admin-dashboard-page";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import PreloadStore from "discourse/lib/preload-store";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";

let renderedPage;

class Page extends AdminDashboardPage {
  constructor() {
    super(...arguments);
    renderedPage = this;
  }
}

// The page's data without its sections, which load themselves once in view.
class PageWithoutSections extends Page {
  <template></template>
}

async function renderPage(PageComponent = PageWithoutSections) {
  const params = trackedObject({});
  const update = (changes) => Object.assign(params, changes);

  await render(
    <template>
      <PageComponent
        @endDate={{params.end_date}}
        @onChangeQueryParams={{update}}
        @range={{params.range}}
        @startDate={{params.start_date}}
      />
    </template>
  );
  return renderedPage;
}

module("Integration | Component | AdminDashboardPage", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(() =>
    pretender.get("/admin/dashboard.json", () =>
      response({ sections: [], problems: [] })
    )
  );

  test("uses the preloaded layout immediately and fetches fresh metadata on return", async function (assert) {
    PreloadStore.store("adminDashboard", {
      sections: [{ id: "traffic" }],
      problems: [],
    });
    pretender.get("/admin/dashboard.json", () =>
      response({ sections: [{ id: "reports" }], problems: [] })
    );

    const page = await renderPage();
    assert.strictEqual(
      page.loadedSections.sections[0].id,
      "traffic",
      "the first render has the saved layout"
    );
    await page.fetchSections();
    assert.strictEqual(
      page.loadedSections.sections[0].id,
      "reports",
      "later visits use the current layout"
    );
  });

  // parity: dashboard.sections.date-range
  test("changing dates refreshes visible sections without reloading the dashboard", async function (assert) {
    let metadataRequests = 0;
    pretender.get("/admin/dashboard.json", () => {
      metadataRequests++;
      return response({
        sections: [{ id: "traffic" }, { id: "search" }],
        problems: [],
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

  // parity: dashboard.sections.retry.filter
  test("retrying a failed date refresh preserves the local category filter", async function (assert) {
    pretender.get("/admin/dashboard.json", () =>
      response({ sections: [{ id: "engagement" }], problems: [] })
    );
    const engagement = (categoryIds) => ({
      data: { kpis: [], activity_by_category: { category_ids: categoryIds } },
    });
    const replies = [
      response(engagement([3])),
      response(429, {}),
      response(engagement([])),
    ];
    pretender.get("/admin/dashboard/sections/engagement.json", () =>
      replies.shift()
    );
    pretender.get("/admin/reports/activity_by_category.json", () =>
      response({ report: { data: [] } })
    );
    const page = await renderPage(Page);
    await page.loadSection("engagement");
    await waitUntil(() => page.loadedSections.sections[0].loaded);

    page.setPeriod("last_7_days");
    await page.loadSection("engagement");
    await waitUntil(() => page.loadedSections.sections[0].error);
    await settled();

    assert.dom(".db-activity").isNotVisible("stale data is hidden");

    await click(".db-skeleton [role=alert] button");

    assert.dom(".db-activity").isVisible("the section recovers");
    assert.strictEqual(
      selectKit(".db-activity .multiple-categories-selector").header().value(),
      "3",
      "the selected category survives the refresh"
    );
  });
});
