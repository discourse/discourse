import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const USERS = { url: "/admin/users", title: "Users", icon: "users" };
const BADGES = { url: "/admin/badges", title: "Badges", icon: "certificate" };

module("Unit | Service | admin-features-favorites", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.favorites = this.owner.lookup("service:admin-features-favorites");
    this.favorites.pages = [USERS];
  });

  test("toggle and reorder use the server's list", async function (assert) {
    pretender.post("/admin/features/favorites.json", () =>
      response({ pages: [USERS, BADGES] })
    );
    pretender.put("/admin/features/favorites.json", () =>
      response({ pages: [BADGES, USERS] })
    );

    await this.favorites.toggle(BADGES);
    assert.true(this.favorites.has("/admin/badges"));

    await this.favorites.reorder(["/admin/badges", "/admin/users"]);
    assert.deepEqual(
      this.favorites.pages.map((page) => page.url),
      ["/admin/badges", "/admin/users"]
    );
  });

  test("a failed save rolls back", async function (assert) {
    pretender.delete("/admin/features/favorites.json", () => response(500, {}));

    const saving = this.favorites.toggle(USERS);
    assert.false(this.favorites.has("/admin/users"), "removed optimistically");

    await saving;
    await settled();
    assert.true(this.favorites.has("/admin/users"));
  });
});
