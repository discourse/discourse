import { LinkTo } from "@ember/routing";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import adminPageRouteName from "discourse/admin/helpers/admin-page-route-name";
import AdminUser from "discourse/admin/models/admin-user";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Helper | admin-page-route-name", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.setupRouter();
  });

  test("a user's admin link is today's page while the new navigation is off", async function (assert) {
    const user = AdminUser.create({ id: 2, username: "Sam" });

    await render(
      <template>
        <LinkTo @model={{user}} @route={{adminPageRouteName "adminUser"}}>
          {{user.username}}
        </LinkTo>
      </template>
    );

    assert.dom("a").hasAttribute("href", "/admin/users/2/sam");
  });

  test("a user's admin link is their page under All users while it's on", async function (assert) {
    this.siteSettings.admin_new_navigation = true;
    const user = AdminUser.create({ id: 2, username: "Sam" });

    await render(
      <template>
        <LinkTo @model={{user}} @route={{adminPageRouteName "adminUser"}}>
          {{user.username}}
        </LinkTo>
      </template>
    );

    assert
      .dom("a")
      .hasAttribute("href", "/admin/features/members/users/all-users/2/sam");
  });
});
