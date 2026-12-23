import { click, render } from "@ember/test-helpers";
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

const STANDING = [
  "/admin/features/updates/what-s-new",
  "/admin/features/updates/upcoming-changes",
  "https://meta.discourse.org",
];

const problem = (id, priority = "low") => ({
  id,
  priority,
  message: `Problem ${id}`,
});

module("Integration | Component | AdminHome", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner
      .lookup("service:current-user")
      .setProperties({ admin: true, moderator: false, staff: true });
    pretender.get("/admin/version_check.json", () => response({}));
    pretender.post("/admin/dashboard/problems.json", () =>
      response({ problems: [] })
    );
  });

  test("shows search, problems, Recent and Explore in order", async function (assert) {
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [{ kind: "setup_wizard" }] })
    );
    pretender.post("/admin/dashboard/problems.json", () =>
      response({ problems: [problem(1)] })
    );

    await render(<template><AdminHome /></template>);

    const blocks = [
      ".admin-home__search",
      ".admin-home__problems",
      "[data-group='recent']",
      "[data-group='explore']",
    ];
    assert.deepEqual(
      [...document.querySelectorAll(blocks.join(","))].map((el) =>
        blocks.findIndex((selector) => el.matches(selector))
      ),
      [0, 1, 2, 3]
    );
  });

  test("the search box shows its keys", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert.dom(".admin-home__search .d-shortcut").includesText("K");
    assert.dom(".admin-home__search").hasAttribute("aria-keyshortcuts");
  });

  test("Recent has the first six of Recent activity, without Home", async function (assert) {
    const pages = ["a", "b", "c", "d", "e", "f", "g"];
    const at = new Date().toISOString();
    pretender.get("/admin/features/history.json", () =>
      response({
        visits: [
          ...pages.flatMap((page, index) =>
            Array.from({ length: pages.length - index }, () => ({
              url: `/admin/${page}`,
              title: page,
              icon: "gear",
              at,
            }))
          ),
          ...Array.from({ length: 9 }, () => ({
            url: "/admin",
            title: "Home",
            icon: "house",
            at,
          })),
        ],
      })
    );

    await render(<template><AdminHome /></template>);

    assert.deepEqual(
      hrefs("recent"),
      pages.slice(0, 6).map((page) => `/admin/${page}`)
    );
    assert
      .dom("[data-group='recent'] h2 a")
      .hasAttribute("href", "/admin/history");
  });

  test("Recent says what it's for before there are pages", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert
      .dom("[data-group='recent'] .admin-home__empty")
      .hasText(i18n("admin.new_navigation.history.empty"));
  });

  test("leaves Recent out when it can't load", async function (assert) {
    pretender.get("/admin/features/history.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert.dom("[data-group='recent']").doesNotExist();
    assert.dom("[data-group='explore']").exists();
  });

  test("Explore has the first three of its page, then the standing cards", async function (assert) {
    await render(<template><AdminHome /></template>);
    assert.deepEqual(hrefs("explore"), STANDING, "nothing to suggest");

    pretender.get("/admin/features/explore.json", () =>
      response({
        suggestions: [
          { kind: "setup_wizard" },
          { kind: "feature", setting: "enable_badges", reason: "likes" },
          { kind: "feature", setting: "enable_gifs", reason: "likes" },
          {
            kind: "feature",
            setting: "enable_google_oauth2_logins",
            reason: "likes",
          },
        ],
      })
    );
    await render(<template><AdminHome /></template>);

    assert.deepEqual(hrefs("explore"), [
      "/wizard",
      "/admin/features/badges/badges",
      "/admin/features/emoji-and-reactions/gifs",
      ...STANDING,
    ]);
    assert
      .dom("[data-group='explore'] h2 a")
      .hasAttribute("href", "/admin/explore");
  });

  test("counts the suggestions it shows as seen, and the ones opened as clicked", async function (assert) {
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [{ kind: "setup_wizard" }] })
    );
    for (const action of ["seen", "clicked"]) {
      pretender.post(`/admin/features/explore/${action}.json`, (request) => {
        assert.step(`${action} ${decodeURIComponent(request.requestBody)}`);
        return response({});
      });
    }

    await render(<template><AdminHome /></template>);
    assert.verifySteps(["seen suggestions[]=setup_wizard"]);

    const tile = document.querySelector(
      "[data-group='explore'] .admin-feature-tile"
    );
    tile.addEventListener("click", (event) => event.preventDefault());
    await click(tile);
    assert.verifySteps(["clicked suggestion=setup_wizard"]);
  });

  test("shows how many problems there are, with a link to them", async function (assert) {
    pretender.post("/admin/dashboard/problems.json", () =>
      response({ problems: [problem(1), problem(2, "high")] })
    );

    await render(<template><AdminHome /></template>);

    assert
      .dom(".admin-home__problems")
      .hasText(i18n("admin.new_navigation.home.problems", { count: 2 }))
      .hasAttribute("href", "/admin/features/problem-checks/problems");
  });

  test("says nothing about problems when there are none", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert.dom(".admin-home__search").exists();
    assert.dom(".admin-home__problems").doesNotExist();
  });

  test("Support opens Meta in a new tab", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert
      .dom("[data-group='explore'] .admin-feature-tile:last-child")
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

    assert.strictEqual(hrefs("explore").at(-1), "/admin/features/support");
  });

  test("moderators get only the cards they can open", async function (assert) {
    asModerator(this.owner);
    pretender.get("/admin/version_check.json", () => {
      assert.step("version check");
      return response({});
    });
    const at = new Date().toISOString();
    pretender.get("/admin/features/history.json", () =>
      response({
        visits: ["users/all-users", "tags/tags"].map((page) => ({
          url: `/admin/features/${page}`,
          title: page,
          icon: "gear",
          at,
        })),
      })
    );

    await render(<template><AdminHome /></template>);

    assert.deepEqual(
      hrefs("recent"),
      ["/admin/features/users/all-users"],
      "not a page only admins can open"
    );
    assert.verifySteps([], "no version check for moderators");
  });
});
