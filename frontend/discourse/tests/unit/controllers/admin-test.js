import { getOwner } from "@ember/owner";
import Service from "@ember/service";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";

module("Unit | Controller | admin", function (hooks) {
  setupTest(hooks);

  function classNameAt(owner, currentPath) {
    class RouterStub extends Service {
      _router = { currentPath };
    }

    owner.unregister("service:router");
    owner.register("service:router", RouterStub);

    return owner.lookup("controller:admin").adminContentsClassName;
  }

  test("the dashboard keeps the dashboard-next class", function (assert) {
    assert.strictEqual(
      classNameAt(getOwner(this), "admin.dashboard"),
      "dashboard dashboard-next"
    );
  });

  test("a page whose route only contains 'dashboard' doesn't get it", function (assert) {
    assert.strictEqual(
      classNameAt(getOwner(this), "admin.adminPlugins.show.live-dashboard"),
      "admin-plugins live-dashboard"
    );
  });

  test("a page under a feature's tab keeps the classes of its list", function (assert) {
    assert.strictEqual(
      classNameAt(getOwner(this), "admin.adminCustomizeThemes.edit"),
      "admin-customize admin-customize-themes edit"
    );
  });
});
