import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminUsersList from "discourse/admin/components/admin-users-list";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const user = { id: 1, username: "eviltrout", avatar_template: "" };

module("Integration | Component | AdminUsersList", function (hooks) {
  setupRenderingTest(hooks);

  test("loads the list for its query", async function (assert) {
    pretender.get("/admin/users/list/new.json", (request) => {
      assert.step(`activation=${request.queryParams.activation}`);
      return response([user]);
    });

    await render(
      <template>
        <AdminUsersList @activation="activated" @query="new" />
      </template>
    );

    assert.verifySteps(["activation=activated"]);
    assert.dom(".users-list.new .directory-table__row").exists({ count: 1 });
    assert.dom(".admin-users-list__no-results").doesNotExist();
  });

  test("falls back to human accounts for an unknown staff account type", async function (assert) {
    pretender.get("/admin/users/list/staff.json", (request) => {
      assert.step(`account_type=${request.queryParams.account_type}`);
      return response([]);
    });

    await render(
      <template>
        <AdminUsersList @accountType="robots" @query="staff" />
      </template>
    );

    assert.verifySteps(["account_type=human"]);
    assert.dom(".admin-users-list__no-results").exists();
  });
});
