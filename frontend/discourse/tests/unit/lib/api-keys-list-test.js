import { module, test } from "qunit";
import {
  apiKeyListParams,
  nextApiKeySort,
} from "discourse/admin/lib/api-keys-list";

module("Unit | Lib | api-keys-list", function () {
  test("nextApiKeySort flips the active column and resets others", function (assert) {
    assert.deepEqual(nextApiKeySort({}, "created_at"), {
      order: "created_at",
      asc: "true",
    });
    assert.deepEqual(
      nextApiKeySort({ order: "created_at", asc: "true" }, "created_at"),
      { order: null, asc: null }
    );
    assert.deepEqual(
      nextApiKeySort({ order: "created_at", asc: "true" }, "last_used_at"),
      { order: "last_used_at", asc: null }
    );
  });

  test("apiKeyListParams drops defaults and unknown orders", function (assert) {
    assert.strictEqual(apiKeyListParams({ order: "bogus" }), undefined);
    assert.deepEqual(
      apiKeyListParams({ order: "last_used_at", asc: "true", username: " a " }),
      { order: "last_used_at", asc: true, username: "a" }
    );
  });
});
