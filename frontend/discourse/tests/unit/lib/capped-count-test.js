import { module, test } from "qunit";
import cappedCount from "discourse/lib/capped-count";

module("Unit | Utility | capped-count", function () {
  test("adds a plus sign past 99", function (assert) {
    assert.strictEqual(cappedCount(1), 1);
    assert.strictEqual(cappedCount(99), 99);
    assert.strictEqual(cappedCount(100), "99+");
  });
});
