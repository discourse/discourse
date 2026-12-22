import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminDashboardPage from "discourse/admin/components/admin-dashboard-page";
import AdminFeatureDashboard from "discourse/admin/components/admin-feature-dashboard";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const DASHBOARD = {
  sections: [],
  configuration: { sections: [] },
};

module("Integration | Component | AdminDashboardPage", function (hooks) {
  setupRenderingTest(hooks);

  test("loads the dashboard for the range in the URL", async function (assert) {
    const requests = [];
    pretender.get("/admin/dashboard.json", (request) => {
      requests.push(request.queryParams);
      return response(DASHBOARD);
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

    assert.deepEqual(requests, [
      { start_date: "2026-03-01", end_date: "2026-03-31" },
    ]);
    assert.dom(".d-page-header").exists();
    assert
      .dom(".db-site-advice")
      .doesNotExist("problems are on Advanced › Problem checks");
  });

  test("picking a period writes it to the URL and reloads", async function (assert) {
    let requests = 0;
    pretender.get("/admin/dashboard.json", () => {
      requests++;
      return response(DASHBOARD);
    });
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
    assert.strictEqual(requests, 2);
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
    assert.dom(".db-actions .db-date-range__trigger").exists();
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
