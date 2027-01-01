import { module, test } from "qunit";
import SessionStoreService from "discourse/services/session-store";

module("Unit | Service | session-store", function () {
  test("ignores non-string owner arguments and falls back to the default prefix", function (assert) {
    const owner = { lookup() {} };
    const store = new SessionStoreService(owner);

    assert.strictEqual(store.context, "__test_discourse_");
  });

  test("preserves an explicit string prefix", function (assert) {
    const store = new SessionStoreService("custom_");

    assert.strictEqual(store.context, "__test_custom_");
  });
});
