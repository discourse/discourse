import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Unit | Service | admin-features-history", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/features/history.json", () =>
      response({ visits: [] })
    );
    pretender.post("/admin/features/history.json", () => response({}));
  });

  test("records visits, but not to History itself", async function (assert) {
    const history = this.owner.lookup("service:admin-features-history");

    await history.record({ url: "/admin/history", title: "History" });
    await history.record({ url: "/admin/badges", title: "Badges" });

    assert.deepEqual(
      history.visits.map((visit) => visit.url),
      ["/admin/badges"]
    );
  });

  test("records a visit when the earlier ones can't load", async function (assert) {
    pretender.get("/admin/features/history.json", () => response(500, {}));
    const history = this.owner.lookup("service:admin-features-history");

    await history.record({ url: "/admin/badges", title: "Badges" });

    assert.strictEqual(history.visits.length, 1);
    assert.false(history.loaded);
  });
});
