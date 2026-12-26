import { render, settled, waitUntil } from "@ember/test-helpers";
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
    pretender.get("/admin/dashboard.json", () => response({ problems: [] }));
  });

  test("shows search, problems, Recent and Explore in order", async function (assert) {
    pretender.get("/admin/dashboard.json", () =>
      response({ problems: [problem(1)] })
    );
    pretender.get("/admin/features/history.json", () =>
      response({
        visits: [
          {
            url: "/admin/features/logo/logo",
            title: "Logo",
            icon: "image",
            at: new Date().toISOString(),
          },
        ],
      })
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

  test("Recent has no pages of cards and none the sidebar or Explore always links to", async function (assert) {
    const at = new Date().toISOString();
    pretender.get("/admin/features/favorites.json", () =>
      response({
        pages: [
          { url: "/admin/features/logo/logo", title: "Logo" },
          { url: "/admin/features/badges/badges", title: "Badges" },
          { url: "/admin/all-settings?filter=title", title: "Title" },
        ],
      })
    );
    pretender.get("/admin/features/history.json", () =>
      response({
        visits: [
          "/admin",
          "/admin/features",
          "/admin/features/appearance",
          "/admin/features/branding",
          "/admin/features/logo",
          "/admin/features/logo/logo",
          "/admin/features/logo/logo?x=1",
          "/admin/features/logo/mobile",
          "/admin/features/badges/badges",
          "/admin/all-settings?filter=title",
          "/admin/all-settings?filter=logo",
          "/admin/features/updates/what-s-new",
          "/admin/whats-new",
          "/admin/features/updates/upcoming-changes",
          "/admin/config/upcoming-changes?filter=chat",
        ].map((url) => ({ url, title: url, icon: "gear", at })),
      })
    );

    await render(<template><AdminHome /></template>);

    assert.deepEqual(hrefs("recent"), [
      "/admin/features/logo/mobile",
      "/admin/all-settings?filter=logo",
    ]);
    assert.false(
      hrefs("explore").some((href) => /\/(logo|badges)\//.test(href)),
      "Explore has no favorites' features either"
    );
  });

  test("What's new says if the version is current, not that checking failed", async function (assert) {
    const metaFor = async (version) => {
      pretender.get("/admin/version_check.json", () => response(version));
      await render(<template><AdminHome /></template>);
      return document
        .querySelector("[href$='/what-s-new'] .admin-feature-tile__meta")
        ?.textContent.trim();
    };
    const version = {
      updated_at: new Date().toISOString(),
      installed_version: "3.6.0",
      latest_version: "3.6.0",
      missing_versions_count: 0,
    };

    assert.strictEqual(
      await metaFor(version),
      i18n("admin.dashboard.up_to_date")
    );
    assert.strictEqual(
      await metaFor({ ...version, stale_data: true }),
      undefined
    );
    assert.strictEqual(
      await metaFor({ ...version, updated_at: null }),
      undefined
    );
  });

  test("leaves Recent out before there are pages", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert.dom("[data-group='recent']").doesNotExist();
    assert.dom("[data-group='explore']").exists();
  });

  test("leaves Recent out when it can't load", async function (assert) {
    pretender.get("/admin/features/history.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert.dom("[data-group='recent']").doesNotExist();
    assert.dom("[data-group='explore']").exists();
  });

  test("Explore has three features, then the standing cards", async function (assert) {
    await render(<template><AdminHome /></template>);
    const first = hrefs("explore").slice(0, 3);

    assert.true(
      first.every((href) => href.startsWith("/admin/features/")),
      first.join()
    );
    assert.deepEqual(hrefs("explore").slice(3), STANDING);
    assert
      .dom("[data-group='explore'] h2 a")
      .hasAttribute("href", "/admin/features");
  });

  test("shows how many problems there are, without running the checks", async function (assert) {
    pretender.post("/admin/dashboard/problems.json", () => {
      assert.step("runs the checks");
      return response({ problems: [] });
    });
    pretender.get("/admin/dashboard.json", () =>
      response({ problems: [problem(1), problem(2, "high")] })
    );

    await render(<template><AdminHome /></template>);

    assert
      .dom(".admin-home__problems")
      .hasText(i18n("admin.new_navigation.home.problems", { count: 2 }))
      .hasAttribute("href", "/admin/features/problem-checks/problems");
    assert.verifySteps([]);
  });

  test("the cards wait for the problems above them", async function (assert) {
    let sendProblems;
    pretender.get(
      "/admin/dashboard.json",
      () =>
        new Promise((resolve) => {
          sendProblems = () => resolve(response({ problems: [problem(1)] }));
        })
    );

    render(<template><AdminHome /></template>);
    await waitUntil(() => sendProblems);
    await new Promise((resolve) => setTimeout(resolve, 50));
    assert.dom(".admin-feature-tile").doesNotExist();

    sendProblems();
    await settled();
    assert.dom(".admin-home__problems").exists();
    assert.dom("[data-group='explore']").exists();
  });

  test("shows its cards when the problems can't load", async function (assert) {
    pretender.get("/admin/dashboard.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert.dom(".admin-home__problems").doesNotExist();
    assert.dom("[data-group='explore']").exists();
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
        visits: ["users/all-users", "users/all-users/1/sam", "tags/tags"].map(
          (page) => ({
            url: `/admin/features/${page}`,
            title: page,
            icon: "gear",
            at,
          })
        ),
      })
    );

    await render(<template><AdminHome /></template>);

    assert.deepEqual(
      hrefs("recent"),
      ["/admin/features/users/all-users/1/sam"],
      "not a page only admins can open, nor one their sidebar links to"
    );
    assert.verifySteps([], "no version check for moderators");
  });
});
