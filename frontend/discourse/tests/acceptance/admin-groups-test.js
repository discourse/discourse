import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import groupFixtures from "discourse/tests/fixtures/groups-fixtures";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

acceptance("Admin | Groups", function (needs) {
  let requests;

  needs.user({ admin: true, can_create_group: true });
  needs.hooks.beforeEach(() => (requests = []));
  needs.pretender((server, helper) => {
    const list = (request) => {
      requests.push(request.queryParams);
      const json = cloneJSON(groupFixtures["/groups.json"]);
      delete json.load_more_groups;
      json.extras = { type_filters: ["public", "automatic"] };
      return helper.response(json);
    };
    server.get("/groups", list);
    server.get("/groups.json", list);
  });

  // parity: groups.header
  test("has a header with the Settings and Groups tabs", async function (assert) {
    await visit("/admin/groups");

    assert
      .dom(".d-page-header__title")
      .hasText(i18n("admin.config.groups.title"));
    assert
      .dom(".admin-groups-tabs__settings a")
      .hasAttribute("href", "/admin/groups/settings");
    assert
      .dom(".admin-groups-tabs__index a")
      .hasAttribute("href", "/admin/groups");
  });

  // parity: groups.list
  test("lists the groups as cards that open the group page", async function (assert) {
    await visit("/admin/groups");

    assert.dom(".groups-boxes .group-box").exists({ count: 2 });
    assert
      .dom(".group-box[data-group-name='discourse']")
      .hasAttribute("href", "/g/discourse/members");
  });

  // parity: groups.list.filter
  test("filters by name on the server and keeps the filter in the URL", async function (assert) {
    await visit("/admin/groups");
    await fillIn(".groups-header-filters-name", "disc");

    assert.strictEqual(requests.at(-1).filter, "disc");
    assert.strictEqual(currentURL(), "/admin/groups?filter=disc");
  });

  // parity: groups.list.sort
  // parity: groups.list.type-filter
  test("sends the type, order and direction from the URL to the server", async function (assert) {
    await visit("/admin/groups?type=automatic&order=user_count&asc=true");

    assert.strictEqual(requests.at(-1).type, "automatic");
    assert.strictEqual(requests.at(-1).order, "user_count");
    assert.strictEqual(requests.at(-1).asc, "true");
  });

  // parity: groups.list.type-filter.menu
  test("filters by a type picked from the menu", async function (assert) {
    await visit("/admin/groups");

    const types = selectKit(".groups-header-filters-type");
    await types.expand();
    await types.selectRowByValue("public");

    assert.strictEqual(requests.at(-1).type, "public");
    assert.strictEqual(currentURL(), "/admin/groups?type=public");
  });

  // parity: groups.new-link
  test("New group opens the group creation page", async function (assert) {
    await visit("/admin/groups");
    await click(".groups-header-new");

    assert.strictEqual(currentURL(), "/g/custom/new");
  });
});
