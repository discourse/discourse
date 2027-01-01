import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const VISITS = [{ url: "/admin/badges", title: "Badges", icon: "certificate" }];

module("Unit | Service | admin-features-history", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.history = this.owner.lookup("service:admin-features-history");
    this.history.visits = VISITS;
  });

  test("clear empties the history on the server", async function (assert) {
    let deleted = false;
    pretender.delete("/admin/features/history.json", () => {
      deleted = true;
      return response({});
    });

    const clearing = this.history.clear();
    assert.deepEqual(this.history.visits, [], "emptied optimistically");

    await clearing;
    assert.true(deleted, "deleted on the server");
    assert.deepEqual(this.history.visits, [], "stays empty");
  });

  test("a failed clear keeps the history", async function (assert) {
    pretender.delete("/admin/features/history.json", () => response(500, {}));

    await this.history.clear();

    assert.deepEqual(this.history.visits, VISITS, "restored");
  });

  test("records a visit when the earlier ones can't load", async function (assert) {
    pretender.get("/admin/features/history.json", () => response(500, {}));
    pretender.post("/admin/features/history.json", () => response({}));
    this.history.visits = [];

    await this.history.record({ url: "/admin/badges", title: "Badges" });

    assert.strictEqual(this.history.visits.length, 1);
    assert.false(this.history.loaded);
  });
});
