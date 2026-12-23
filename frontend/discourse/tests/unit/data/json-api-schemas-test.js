import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { jsonApiSchemas } from "discourse/data/schemas/json-api/index";

module("Unit | Data | json-api-schemas", function (hooks) {
  setupTest(hooks);

  test("registers core schemas on warp-store", function (assert) {
    const warpStore = this.owner.lookup("service:warp-store");

    for (const type of ["groups", "users"]) {
      assert.true(
        warpStore.schema.hasResource({ type }),
        `registers ${type} on warp-store`
      );
    }
  });

  test("keeps generated field names unique after applying LegacyMode defaults", function (assert) {
    for (const schema of jsonApiSchemas) {
      const names = schema.fields.map((field) => field.name);
      assert.strictEqual(
        new Set(names).size,
        names.length,
        `${schema.type} has unique field names`
      );
    }
  });
});
