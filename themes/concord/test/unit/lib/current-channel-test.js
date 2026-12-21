import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import CurrentChannel from "../../../discourse/lib/current-channel.js";

module("Unit | Lib | current-channel", function (hooks) {
  setupTest(hooks);

  for (const [route, title] of [
    ["groups.index", "Groups"],
    ["users", "Users"],
    ["review.index", "Review"],
  ]) {
    test(`the header uses the server menu title for ${route}`, function (assert) {
      const router = this.owner.lookup("service:router");
      sinon.stub(router, "currentRouteName").value(route);

      const channel = new CurrentChannel(this.owner);
      assert.strictEqual(
        channel.value.name,
        title,
        "the title matches the menu"
      );
    });
  }
});
