import { click, fillIn, render, select, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureGroups from "discourse/admin/components/admin-feature-groups";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const TYPE_FILTERS = ["my", "owner", "public", "close", "automatic"];

function groupsResponse(groups, extras = {}) {
  return response({
    groups,
    extras: { type_filters: TYPE_FILTERS, ...extras },
    total_rows_groups: groups.length,
  });
}

// Stands in for the tab's query params: pass `values` as @queryParams and
// `change` as @onChangeQueryParams.
class TabQueryParams {
  values;

  change = (changes) => (this.values = { ...this.values, ...changes });

  constructor(values = {}) {
    this.values = values;
  }
}

// The store asks /groups without params and /groups.json with them.
function onGroups(handler) {
  pretender.get("/groups", handler);
  pretender.get("/groups.json", handler);
}

// Answers with `groups`, recording each request's params.
function stubGroups(assert, groups = []) {
  onGroups(({ queryParams: { filter, type, order } }) => {
    assert.step(
      `filter=${filter || ""} type=${type || ""} order=${order || ""}`
    );
    return groupsResponse(groups);
  });
}

module("Integration | Component | AdminFeatureGroups", function (hooks) {
  setupRenderingTest(hooks);

  test("lists each group with its name, kind and members", async function (assert) {
    onGroups(() =>
      groupsResponse([
        {
          id: 1,
          name: "staff",
          automatic: true,
          user_count: 3,
          is_group_user: true,
          can_admin_group: true,
        },
        {
          id: 2,
          name: "designers",
          full_name: "Design team",
          bio_excerpt: "We <b>draw</b> things",
          public_admission: true,
          user_count: 12,
          is_group_owner: true,
          can_admin_group: true,
          can_edit_group: true,
        },
        {
          id: 3,
          name: "secret",
          visibility_level: 2,
          allow_membership_requests: true,
          user_count: 1,
        },
      ])
    );

    await render(<template><AdminFeatureGroups /></template>);

    const row = (name) => `.admin-groups-list__row[data-item-id='${name}']`;
    assert.dom(`${row("designers")} .admin-list__name`).hasText("Design team");
    assert
      .dom(`${row("designers")} .admin-groups-list__handle`)
      .hasText("@designers");
    assert.dom(`${row("designers")} .admin-list__about b`).hasText("draw");
    assert.dom(`${row("staff")} .admin-list__name`).hasText("staff");

    const badges = (name) =>
      [...document.querySelectorAll(`${row(name)} .admin-list__badge`)].map(
        (badge) => badge.textContent.trim()
      );
    assert.deepEqual(badges("staff"), ["Automatic", "Member"]);
    assert.deepEqual(badges("designers"), ["Public", "Owner"]);
    assert.deepEqual(badges("secret"), ["Closed", "Private", "Join requests"]);
    assert
      .dom(`${row("secret")} .admin-groups-list__type`)
      .hasAttribute("href", "/admin/groups?type=close");

    assert.dom(`${row("designers")} .admin-groups-list__members`).hasText(/12/);
    assert
      .dom(
        `${row("designers")} .admin-groups-list__members .d-table__mobile-label`
      )
      .hasText("Members");

    assert
      .dom(`${row("designers")} .admin-list__link`)
      .hasAttribute("href", "/g/designers/manage");
    assert.dom(`${row("designers")} .admin-groups-list__manage`).exists();
    assert
      .dom(`${row("staff")} .admin-list__link`)
      .hasAttribute(
        "href",
        "/g/staff/manage",
        "an admin of the group manages it"
      );
    assert
      .dom(`${row("secret")} .admin-list__link`)
      .hasAttribute(
        "href",
        "/g/secret/members",
        "who can't manage it sees members"
      );
    assert.dom(`${row("secret")} .admin-groups-list__manage`).doesNotExist();
  });

  test("searches on the server and reports the search to the tab", async function (assert) {
    stubGroups(assert, [{ id: 1, name: "mods" }]);
    const params = new TabQueryParams({ filter: "mo", type: "public" });

    await render(
      <template>
        <AdminFeatureGroups
          @onChangeQueryParams={{params.change}}
          @queryParams={{params.values}}
        />
      </template>
    );
    assert.dom(".d-filter-controls__input").hasValue("mo");

    await fillIn(".d-filter-controls__input", "staff");
    await waitFor(".admin-groups-list");

    assert.verifySteps([
      "filter=mo type=public order=",
      "filter=staff type=public order=",
    ]);
    assert.strictEqual(params.values.filter, "staff");
  });

  test("filters by group type from the dropdown, a badge or ?type=", async function (assert) {
    stubGroups(assert, [{ id: 1, name: "everyone", automatic: true }]);
    const params = new TabQueryParams({ type: "close" });

    await render(
      <template>
        <AdminFeatureGroups
          @onChangeQueryParams={{params.change}}
          @queryParams={{params.values}}
        />
      </template>
    );
    assert.dom(".d-filter-controls__dropdown").hasValue("close");
    assert
      .dom(".d-filter-controls__dropdown option")
      .exists({ count: TYPE_FILTERS.length + 1 });

    await select(".d-filter-controls__dropdown", "public");
    assert.strictEqual(params.values.type, "public");

    await click(".admin-groups-list__type[data-type='automatic']");
    assert.strictEqual(params.values.type, "automatic");
    assert.dom(".d-filter-controls__dropdown").hasValue("automatic");

    await select(".d-filter-controls__dropdown", "all");
    assert.strictEqual(params.values.type, null);

    assert.verifySteps([
      "filter= type=close order=",
      "filter= type=public order=",
      "filter= type=automatic order=",
      "filter= type= order=",
    ]);
  });

  // parity: groups.list.sort
  test("sorts by name or members, starting from the URL's sort", async function (assert) {
    onGroups(({ queryParams: { order, asc } }) => {
      assert.step(`${order} ${asc}`);
      return groupsResponse([{ id: 1, name: "staff" }]);
    });
    const params = new TabQueryParams({ order: "user_count", asc: "true" });

    await render(
      <template>
        <AdminFeatureGroups
          @onChangeQueryParams={{params.change}}
          @queryParams={{params.values}}
        />
      </template>
    );
    await click("#table-header-toggle-user_count");
    await click("#table-header-toggle-name");

    assert.verifySteps([
      "user_count true",
      "user_count undefined",
      "name undefined",
    ]);
    assert.deepEqual(
      { order: params.values.order, asc: params.values.asc },
      { order: "name", asc: null }
    );
  });

  test("offers New group to who can create groups", async function (assert) {
    stubGroups(assert);
    this.currentUser.can_create_group = true;

    await render(<template><AdminFeatureGroups /></template>);

    assert.dom(".groups-header-new").hasText("New Group");
    assert.verifySteps(["filter= type= order="]);
  });

  test("offers no New group to who can't create groups", async function (assert) {
    stubGroups(assert);
    this.currentUser.can_create_group = false;

    await render(<template><AdminFeatureGroups /></template>);

    assert.dom(".groups-header-new").doesNotExist();
    assert.verifySteps(["filter= type= order="]);
  });

  test("says when there are no groups to show", async function (assert) {
    stubGroups(assert);

    await render(<template><AdminFeatureGroups /></template>);

    assert
      .dom(".admin-groups-list__empty")
      .hasText("There are no visible groups.");
    assert.verifySteps(["filter= type= order="]);
  });
});
