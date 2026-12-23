import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { jsonApiSchemas } from "discourse/plugins/discourse-data-explorer/discourse/data/schemas/json-api/index";
import initializer from "discourse/plugins/discourse-data-explorer/discourse/initializers/initialize-data-explorer";

module("Data Explorer | Unit | Data | json-api-schemas", function (hooks) {
  setupTest(hooks);

  function setAdmin(owner, admin) {
    owner.unregister("service:current-user");
    owner.register("service:current-user", { admin }, { instantiate: false });
  }

  function initializeAsAdmin(owner) {
    setAdmin(owner, true);
    initializer.initialize(owner);
    return owner.lookup("service:warp-store");
  }

  test("registers Data Explorer schemas for admins", function (assert) {
    const warpStore = initializeAsAdmin(this.owner);

    for (const type of ["cachedResults", "queries", "queryRuns"]) {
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

  test("targets a registered resource from every relationship", function (assert) {
    const warpStore = initializeAsAdmin(this.owner);
    const relationships = jsonApiSchemas.flatMap((schema) =>
      schema.fields.filter((field) =>
        ["belongsTo", "hasMany"].includes(field.kind)
      )
    );
    assert.true(relationships.length > 0, "has relationships to check");

    for (const { name, type } of relationships) {
      assert.true(
        warpStore.schema.hasResource({ type }),
        `${name} targets the registered resource ${type}`
      );
    }
  });

  test("preserves the groups pagination links on a query", function (assert) {
    const warpStore = initializeAsAdmin(this.owner);
    const links = {
      related: "/api/data-explorer/queries/1/groups",
      next: "/api/data-explorer/queries/1/groups?page[offset]=20",
    };

    const query = warpStore.push({
      data: {
        type: "queries",
        id: "1",
        relationships: {
          groups: {
            data: [{ type: "groups", id: "20" }],
            links: { ...links },
          },
        },
      },
      included: [{ type: "groups", id: "20" }],
    });

    assert.propContains(
      query.hasMany("groups").links(),
      links,
      "preserves the next and related links for loading all groups"
    );
  });

  test("does not instantiate warp-store for non-admins", function (assert) {
    let instantiated = false;

    setAdmin(this.owner, false);
    this.owner.unregister("service:warp-store");
    this.owner.register("service:warp-store", {
      create() {
        instantiated = true;
      },
    });

    initializer.initialize(this.owner);

    assert.false(
      instantiated,
      "does not instantiate warp-store for non-admins"
    );
  });
});
