import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import IpLookupAccountsTable from "discourse/admin/components/ip-lookup-accounts-table";
import AdminUser from "discourse/admin/models/admin-user";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | ip-lookup-accounts-table", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.setupRouter();
  });

  test("a user's admin link is today's page while the new navigation is off", async function (assert) {
    const accounts = [AdminUser.create({ id: 2, username: "Sam" })];

    await render(
      <template><IpLookupAccountsTable @accounts={{accounts}} /></template>
    );

    assert
      .dom(".ip-lookup-table .user a")
      .hasAttribute("href", "/admin/users/2/sam");
  });

  test("a user's admin link is their page under All users while it's on", async function (assert) {
    this.siteSettings.admin_new_navigation = true;
    const accounts = [AdminUser.create({ id: 2, username: "Sam" })];

    await render(
      <template><IpLookupAccountsTable @accounts={{accounts}} /></template>
    );

    assert
      .dom(".ip-lookup-table .user a")
      .hasAttribute("href", "/admin/features/members/users/all-users/2/sam");
  });
});
