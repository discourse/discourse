import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import groupFixtures from "discourse/tests/fixtures/groups-fixtures";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - Groups tab", function (needs) {
  needs.user({ admin: true, can_create_group: true });
  needs.pretender((server, helper) => {
    server.get("/groups.json", () => {
      const json = cloneJSON(groupFixtures["/groups.json"]);
      delete json.load_more_groups;
      return helper.response(json);
    });
  });

  // parity: groups.new-link
  test("New group opens the group creation page", async function (assert) {
    await visit("/admin/groups");
    await click(".groups-header-new");

    assert.strictEqual(currentURL(), "/g/custom/new");
  });
});
