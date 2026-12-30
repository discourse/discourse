import { module, test } from "qunit";
import cappedCount, { cappedCountText } from "discourse/lib/capped-count";

module("Unit | Utility | capped-count", function () {
  test("adds a plus sign past 99", function (assert) {
    assert.strictEqual(cappedCount(1), 1);
    assert.strictEqual(cappedCount(99), 99);
    assert.strictEqual(cappedCount(100), "99+");
  });

  test("translates a text with a capped count", function (assert) {
    const key = "notifications.dismiss_confirmation.body.default";

    assert.strictEqual(
      cappedCountText(key, 1),
      "Are you sure? You have 1 important notification."
    );
    assert.strictEqual(
      cappedCountText(key, 99),
      "Are you sure? You have 99 important notifications."
    );
    assert.strictEqual(
      cappedCountText(key, 100),
      "Are you sure? You have 99+ important notifications."
    );
  });
});
