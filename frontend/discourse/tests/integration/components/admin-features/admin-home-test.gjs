import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHome from "discourse/admin/components/admin-home";
import { adminIaCoreSections } from "discourse/lib/admin-ia-sections";
import { addAdminFeatureTab } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const asModerator = (owner) =>
  owner
    .lookup("service:current-user")
    .setProperties({ admin: false, moderator: true, staff: true });

const hrefs = (group) =>
  [
    ...document.querySelectorAll(`[data-group='${group}'] .admin-feature-tile`),
  ].map((tile) => tile.getAttribute("href"));

module("Integration | Component | AdminHome", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner
      .lookup("service:current-user")
      .setProperties({ admin: true, moderator: false, staff: true });
    pretender.get("/admin/version_check.json", () => response({}));
  });

  test("shows search, Management, recent activity and Discourse in order", async function (assert) {
    await render(<template><AdminHome /></template>);

    const blocks = [
      ".admin-home__search",
      "[data-group='management']",
      ".admin-home__recent-activity",
      "[data-group='discourse']",
    ];
    const rendered = [...document.querySelectorAll(blocks.join(","))];

    assert.deepEqual(
      rendered.map((el) =>
        blocks.findIndex((selector) => el.matches(selector))
      ),
      [0, 1, 2, 3]
    );
    assert
      .dom(".admin-home__recent-activity")
      .hasAttribute("href", "/admin/history");
  });

  test("Management has Review, Users, Groups, Categories and Tags", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert.deepEqual(hrefs("management"), [
      "/admin/features/review/queue",
      "/admin/features/users/all-users",
      "/admin/features/groups/all-groups",
      "/admin/features/categories/categories",
      "/admin/features/tags/tags",
    ]);
  });

  test("Discourse has What's new, Upcoming changes, Explore and Support", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert.deepEqual(hrefs("discourse"), [
      "/admin/features/updates/what-s-new",
      "/admin/features/updates/upcoming-changes",
      "/admin/explore",
      "https://meta.discourse.org",
    ]);
    assert
      .dom("[data-group='discourse'] .admin-feature-tile:last-child")
      .hasAttribute("target", "_blank")
      .includesText(i18n("admin.new_navigation.home.support_community"));
  });

  test("Support opens the Support feature once it has tabs", async function (assert) {
    addAdminFeatureTab({
      section: adminIaCoreSections().find((s) =>
        s.items.some((i) => i.id === "support")
      ).id,
      item: "support",
      tab: { id: "tickets", name: "Tickets", settings: ["title"] },
    });

    await render(<template><AdminHome /></template>);

    assert.strictEqual(hrefs("discourse").at(-1), "/admin/features/support");
  });

  test("moderators get only the cards they can open", async function (assert) {
    asModerator(this.owner);
    pretender.get("/admin/version_check.json", () => {
      assert.step("version check");
      return response({});
    });

    await render(<template><AdminHome /></template>);

    assert.false(
      hrefs("management").includes("/admin/features/tags/tags"),
      "Tags are admins' only"
    );
    assert.true(hrefs("management").includes("/admin/features/review/queue"));
    assert.true(hrefs("discourse").includes("/admin/explore"));
    assert.verifySteps([], "no version check for moderators");
  });
});
