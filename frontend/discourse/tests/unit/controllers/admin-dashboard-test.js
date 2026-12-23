import { settled, waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import PreloadStore from "discourse/lib/preload-store";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Unit | Controller | admin-dashboard", function (hooks) {
  setupTest(hooks);

  hooks.afterEach(function () {
    sinon.restore();
  });

  test("uses the preloaded layout immediately and fetches fresh metadata on return", async function (assert) {
    const controller = this.owner.lookup("controller:admin/dashboard");
    PreloadStore.store("adminDashboard", {
      sections: [{ id: "traffic" }],
      problems: [],
    });
    pretender.get("/admin/dashboard.json", () =>
      response({ sections: [{ id: "reports" }], problems: [] })
    );

    const initialLoad = controller.fetchSections();
    assert.strictEqual(
      controller.loadedSections.sections[0].id,
      "traffic",
      "the first render has the saved layout"
    );
    await initialLoad;
    await controller.fetchSections();
    assert.strictEqual(
      controller.loadedSections.sections[0].id,
      "reports",
      "later visits use the current layout"
    );
  });

  // parity: dashboard.sections.date-range
  test("changing dates refreshes visible sections without reloading the dashboard", async function (assert) {
    const controller = this.owner.lookup("controller:admin/dashboard");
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

    await controller.fetchSections();
    await controller.loadSection("traffic");
    const previous = controller.loadedSections.sections[0];

    controller.setCustomDateRange(new Date(2026, 6, 18), new Date(2026, 6, 24));
    await controller.loadSection("search", { isIntersecting: false });
    const refresh = controller.loadSection("traffic", { isIntersecting: true });
    assert.false(controller.loadingSlider.loading, "only the section is busy");
    assert.strictEqual(
      controller.loadedSections.sections[0].startDate,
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
      controller.loadedSections.sections[0].data.pageviews,
      2,
      "the new data replaces the previous result"
    );
  });

  test("a manual refresh supersedes an in-flight section request", async function (assert) {
    const controller = this.owner.lookup("controller:admin/dashboard");
    controller.loadedSections = { sections: [{ id: "reports" }] };
    const pending = Promise.withResolvers();
    const fetchSection = sinon.stub(AdminDashboard, "fetchSection");
    fetchSection.onFirstCall().returns(pending.promise);
    fetchSection.onSecondCall().resolves({ data: { items: [{ key: "new" }] } });

    const firstRequest = controller.loadSection("reports");
    await controller.refreshSection("reports");
    pending.resolve({ data: { items: [{ key: "obsolete" }] } });
    await firstRequest;

    assert.deepEqual(
      controller.loadedSections.sections[0].data.items,
      [{ key: "new" }],
      "the earlier result is discarded"
    );
  });

  test("rapid configuration saves run in order and keep the latest date range", async function (assert) {
    const controller = this.owner.lookup("controller:admin/dashboard");
    controller.loadedSections = {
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
    controller.toggleSection("traffic");
    controller.reorderSections(1, 0);
    controller.setPeriod("last_7_days");
    await waitUntil(() => saves.length > 0);
    assert.strictEqual(saves.length, 1);
    saves[0].resolve(response({}));
    await waitUntil(() => saves.length === 2);
    assert.true(controller.loadedSections.sections[1].configurationPending);
    await controller.loadSection("traffic");
    assert.false(fetchSection.called, "waits for the new layout to be saved");
    saves[1].resolve(response({}));
    await settled();

    assert.deepEqual(saves[1].sections, [
      { id: "search", visible: true },
      { id: "traffic", visible: true },
    ]);
    assert.false(controller.loadedSections.sections[1].configurationPending);
    await controller.loadSection("traffic");
    assert.strictEqual(
      fetchSection.firstCall.args[1].startDate,
      controller.loadedSections.startDate,
      "loads the newly visible section for the latest range"
    );
  });
});
