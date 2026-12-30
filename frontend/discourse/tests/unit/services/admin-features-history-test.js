import { module, test } from "qunit";
import sinon from "sinon";
import { resetReportTitles } from "discourse/admin/lib/admin-ia-page";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const key = "admin.new_navigation.registry.tabs.logo.mobile.name";

module("Unit | Service | admin-features-history", function (hooks) {
  setupRenderingTest(hooks);
  hooks.beforeEach(() => resetReportTitles());
  hooks.afterEach(() => resetReportTitles());

  hooks.beforeEach(function () {
    this.currentUser.setProperties({ staff: true, admin: true });
    this.history = this.owner.lookup("service:admin-features-history");
    const currentURL = sinon.stub(
      this.owner.lookup("service:router"),
      "currentURL"
    );
    this.recordReport = () => {
      pretender.get("/admin/reports", () =>
        response({ reports: [{ type: "signups", title: "Signups" }] })
      );
      currentURL.get(() => "/admin/features/reports/reports/signups");
      return this.history.record({
        name: "adminReport",
        attributes: { type: "signups" },
      });
    };
    this.record = (tab) => {
      currentURL.get(() => `/admin/features/logo/${tab}`);
      return this.history.record({
        name: "adminFeatures.item.tab",
        params: { item_id: "logo", tab_id: tab },
      });
    };
  });

  test("merges visits made before and during the first load without counting them twice", async function (assert) {
    pretender.get("/admin/features/history.json", () =>
      response({
        visits: [
          {
            url: "/admin/features/logo/mobile",
            i18n_key: key,
            icon: "image",
            at: new Date(),
          },
        ],
      })
    );

    assert.deepEqual(
      await this.record("mobile"),
      { i18nKey: key },
      "returns the key for the beacon"
    );
    assert.strictEqual(
      await this.record("mobile"),
      undefined,
      "skips consecutive duplicates"
    );
    const loading = this.history.load();
    await this.record("logo");
    await loading;

    assert.deepEqual(
      this.history.visits.map((visit) => visit.title),
      ["Logo › Mobile", "Logo"],
      "keeps the latest visit and the saved visit once each"
    );
  });

  test("keeps a report's name with its original visit when navigating away", async function (assert) {
    const report = this.recordReport();
    await this.record("mobile");

    assert.strictEqual(
      (await report).dynamicTitle,
      "Signups",
      "the beacon gets just the report title"
    );
    assert.deepEqual(
      this.history.visits.map(({ title }) => title),
      ["Reports › Signups", "Logo › Mobile"],
      "a late title keeps the visits in navigation order"
    );
  });

  test("clearing while a report title loads also cancels the history part of its beacon", async function (assert) {
    pretender.delete("/admin/features/history.json", () => response({}));
    const report = this.recordReport();
    await this.history.clear();

    assert.strictEqual(
      await report,
      undefined,
      "the beacon omits the cleared visit"
    );
    assert.deepEqual(
      this.history.visits,
      [],
      "the late title leaves history empty"
    );
  });

  test("distinguishes users on the same tab after a reload", async function (assert) {
    pretender.get("/admin/features/history.json", () =>
      response({
        visits: ["martin", "sam"].map((username, index) => ({
          url: `/admin/features/users/all-users/${index + 14}/${username}`,
          i18n_key: "admin.new_navigation.registry.tabs.users.all_users.name",
          dynamic_title: username,
          icon: "users",
          at: new Date(),
        })),
      })
    );

    await this.history.load();
    assert.deepEqual(
      this.history.visits.map(({ title }) => title),
      ["Users › martin", "Users › sam"],
      "the feature name is translated and the username comes from the visit"
    );
  });

  test("keeps recording visits if loading history fails", async function (assert) {
    pretender.get("/admin/features/history.json", () => response(500, {}));
    await assert.rejects(this.history.load(), "the initial request fails");
    await this.record("mobile");
    assert.strictEqual(
      this.history.visits.length,
      1,
      "the local visit is available"
    );
    assert.false(this.history.loaded, "the next load can retry");
  });
});
