import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminBadgesList from "discourse/admin/components/admin-badges-list";
import Badge from "discourse/models/badge";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | AdminBadgesList", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.setupRouter();
    this.badges = [Badge.create({ id: 7, name: "Editor", description: "" })];
  });

  test("links each badge to its page", async function (assert) {
    const badges = this.badges;

    await render(<template><AdminBadgesList @badges={{badges}} /></template>);

    assert
      .dom(".admin-badge-list-item a")
      .hasAttribute("href", "/admin/badges/7");
  });

  test("links each badge to @selectedRoute", async function (assert) {
    const badges = this.badges;

    await render(
      <template>
        <AdminBadgesList
          @badges={{badges}}
          @selectedRoute="adminBadges.award"
        />
      </template>
    );

    assert
      .dom(".admin-badge-list-item a")
      .hasAttribute("href", "/admin/badges/award/7");
  });
});
