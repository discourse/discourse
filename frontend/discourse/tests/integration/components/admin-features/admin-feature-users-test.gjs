import { clearRender, click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureUsers from "discourse/admin/components/admin-feature-users";
import { TabQueryParams } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureUsers", function (hooks) {
  setupRenderingTest(hooks);

  test("switches lists through the list query param", async function (assert) {
    ["active", "suspended"].forEach((query) =>
      pretender.get(`/admin/users/list/${query}.json`, () => {
        assert.step(query);
        return response([
          { id: 1, username: "eviltrout", avatar_template: "" },
        ]);
      })
    );
    const params = new TabQueryParams();

    await render(
      <template>
        <AdminFeatureUsers
          @onChangeQueryParams={{params.change}}
          @queryParams={{params.values}}
        />
      </template>
    );
    assert.dom(".users-list.active").exists();

    await fillIn(".admin-feature-users__lists", "suspended");

    assert.strictEqual(params.values.list, "suspended");
    assert.dom(".users-list.suspended").exists();
    assert.dom(".admin-feature-users__lists").isFocused();
    assert.verifySteps(["active", "suspended"]);

    await click(".d-filter-controls__reset");

    assert.strictEqual(params.values.list, null);
    assert.dom(".admin-feature-users__lists").hasValue("active");
    assert.verifySteps(["active"]);
  });

  test("starts from the list, filter and order in the URL", async function (assert) {
    pretender.get("/admin/users/list/staff.json", (request) => {
      const { filter, order, asc } = request.queryParams;
      assert.step(`${filter} ${order} ${asc}`);
      return response([]);
    });
    const params = new TabQueryParams({
      list: "staff",
      filter: "sam",
      order: "username",
      asc: "true",
    });

    await render(
      <template><AdminFeatureUsers @queryParams={{params.values}} /></template>
    );

    assert.verifySteps(["sam username true"]);
  });

  test("exports the selected list", async function (assert) {
    this.currentUser.set("admin", true);
    pretender.get("/admin/users/list/new.json", () => response([]));
    pretender.post("/export_csv/export_entity.json", (request) => {
      assert.step(
        new URLSearchParams(request.requestBody).get("args[trust_level]")
      );
      return response({});
    });
    const params = new TabQueryParams({ list: "new" });

    await render(
      <template><AdminFeatureUsers @queryParams={{params.values}} /></template>
    );
    assert
      .dom(".admin-users__header-export-users")
      .hasClass("btn-default", "one primary action per subheader");
    await click(".admin-users__header-export-users");

    assert.verifySteps(["new"]);
  });

  // parity: users.header.send-invites
  // parity: users.header.export-csv.admin-only
  test("offers Send invites but not Export to moderators", async function (assert) {
    this.currentUser.setProperties({
      admin: false,
      moderator: true,
      can_invite_to_forum: true,
    });
    pretender.get("/admin/users/list/active.json", () => response([]));

    await render(<template><AdminFeatureUsers /></template>);

    assert.dom(".admin-users__header-send-invites").exists();
    assert.dom(".admin-users__header-export-users").doesNotExist();
  });

  // parity: users.list.show-emails.kept
  test("emails stay shown on another list and after leaving the tab", async function (assert) {
    this.currentUser.setProperties({ admin: true, can_check_emails: true });
    ["active", "staff"].forEach((query) =>
      pretender.get(`/admin/users/list/${query}.json`, () => response([]))
    );
    const params = new TabQueryParams();
    const renderTab = () =>
      render(
        <template>
          <AdminFeatureUsers
            @onChangeQueryParams={{params.change}}
            @queryParams={{params.values}}
          />
        </template>
      );

    await renderTab();
    await click(".d-page-actions__more");
    await click(".admin-users__subheader-show-emails");
    await fillIn(".admin-feature-users__lists", "staff");
    await click(".d-page-actions__more");
    assert.dom(".admin-users__subheader-hide-emails").exists();

    await clearRender();
    await renderTab();
    await click(".d-page-actions__more");
    assert.dom(".admin-users__subheader-hide-emails").exists();
  });
});
