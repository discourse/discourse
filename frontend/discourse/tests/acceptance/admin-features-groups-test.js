import { currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import groupFixtures from "discourse/tests/fixtures/groups-fixtures";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

const TAB = "/admin/features/members/groups/all-groups";

function groups(needs, state) {
  needs.hooks.beforeEach(() => {
    state.requests = [];
  });
  needs.pretender((server, helper) => {
    server.get("/groups.json", (request) => {
      state.requests.push(request.queryParams);
      const json = cloneJSON(groupFixtures["/groups.json"]);
      delete json.load_more_groups;
      json.extras.type_filters = ["automatic", "public"];
      return helper.response(json);
    });
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance("Admin - Groups feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  groups(needs, {});

  test("today's groups page stays", async function (assert) {
    await visit("/admin/groups?filter=disc");

    assert.strictEqual(currentURL(), "/admin/groups?filter=disc");
    assert.dom(".groups-boxes .group-box").exists();
    assert.dom(".admin-feature-tab").doesNotExist();
  });
});

acceptance("Admin - Groups feature, new navigation on", function (needs) {
  const state = {};

  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  groups(needs, state);

  test("the All groups tab lists the groups in place", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom(".admin-feature-tab[data-tab-id='all-groups'] .group-box")
      .exists({ count: 2 });

    await fillIn(".groups-header-filters-name", "disc");

    assert.strictEqual(state.requests.at(-1).filter, "disc");
    assert.strictEqual(currentURL(), `${TAB}?filter=disc`);

    const type = selectKit(".groups-header-filters-type");
    await type.expand();
    await type.selectRowByValue("automatic");

    assert.strictEqual(state.requests.at(-1).type, "automatic");
    assert.strictEqual(currentURL(), `${TAB}?filter=disc&type=automatic`);
  });

  test("the tab URL's filter, type, order and direction are sent", async function (assert) {
    const url = `${TAB}?asc=true&filter=disc&order=user_count&type=automatic`;
    await visit(url);

    assert.strictEqual(currentURL(), url);
    const params = state.requests.at(-1);
    assert.strictEqual(params.filter, "disc");
    assert.strictEqual(params.type, "automatic");
    assert.strictEqual(params.order, "user_count");
    assert.strictEqual(params.asc, "true");
    assert
      .dom(".admin-feature-tab .groups-header-filters-name")
      .hasValue("disc");
  });

  test("today's groups URL opens the tab with its params", async function (assert) {
    await visit("/admin/groups?filter=disc&type=automatic");

    assert.strictEqual(currentURL(), `${TAB}?filter=disc&type=automatic`);
    assert.strictEqual(state.requests.at(-1).filter, "disc");
    assert.dom(".admin-feature-tab .group-box").exists();
  });
});
