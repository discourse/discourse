import { module, test } from "qunit";
import adminUserPath from "discourse/lib/admin-user-path";

module("Unit | Lib | admin-user-path", function () {
  test("builds a user's admin page path", function (assert) {
    assert.strictEqual(
      adminUserPath(42, "Eviltrout"),
      "/admin/users/42/Eviltrout"
    );
  });
});
