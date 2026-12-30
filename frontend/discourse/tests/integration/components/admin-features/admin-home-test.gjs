import { click, render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHome from "discourse/admin/components/admin-home";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import CreateInvite from "discourse/components/modal/create-invite";
import { adminIaCoreSections } from "discourse/lib/admin-ia-sections";
import { addAdminFeatureTab } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const asModerator = (owner) =>
  owner
    .lookup("service:current-user")
    .setProperties({ admin: false, moderator: true, staff: true });

const texts = (selector) =>
  [...document.querySelectorAll(selector)].map((el) => el.textContent.trim());

const hrefs = (selector) =>
  [...document.querySelectorAll(selector)].map((el) => el.getAttribute("href"));

const VISITS = "[data-group='recent'] .--page";
const PROBLEMS = "[data-group='attention'] .--problem";
const PILLS = ".admin-home__shortcut";
const FAVORITES = `${PILLS}.--favorite`;

const shortcuts = () =>
  [...document.querySelectorAll("[data-shortcut]")].map(
    (el) => el.dataset.shortcut
  );

const giveManageAccountTabs = () =>
  addAdminFeatureTab({
    section: "site",
    item: "manage-account",
    tab: { id: "billing", name: "Billing", settings: ["title"] },
  });

const problem = (id, priority = "low") => ({
  id,
  priority,
  message: `Problem ${id}`,
});

const dashboard = (problems = []) =>
  response({ sections: [], configuration: { sections: [] }, problems });

const minutesAgo = (count) =>
  new Date(Date.now() - count * 60 * 1000).toISOString();

const stubVisits = (urls) =>
  pretender.get("/admin/features/history.json", () =>
    response({
      visits: urls.map((url, index) => ({
        url,
        i18n_key: "admin.new_navigation.registry.items.fonts.name",
        icon: "gear",
        at: minutesAgo(index),
      })),
    })
  );

const stubFavorites = (urls) =>
  pretender.get("/admin/features/favorites.json", () =>
    response({ pages: urls.map((url) => ({ url, title: url, icon: "gear" })) })
  );

module("Integration | Component | AdminHome", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.lookup("service:current-user").setProperties({
      admin: true,
      moderator: false,
      staff: true,
      can_invite_to_forum: true,
    });
    pretender.get("/admin/dashboard.json", () => dashboard());
  });

  test("shows search, shortcuts, problems, recent visits and the dashboard in order", async function (assert) {
    pretender.get("/admin/dashboard.json", () => dashboard([problem(1)]));
    stubVisits(["/admin/features/fonts/fonts"]);

    await render(<template><AdminHome /></template>);

    const blocks = [
      ".admin-home__search",
      ".admin-home__shortcuts",
      "[data-group='attention']",
      "[data-group='recent']",
      ".admin-home__dashboard",
    ];
    assert.deepEqual(
      [...document.querySelectorAll(blocks.join(","))].map((el) =>
        blocks.findIndex((selector) => el.matches(selector))
      ),
      [0, 1, 2, 3, 4]
    );
    assert
      .dom(".admin-home__dashboard h2")
      .hasText(i18n("admin.dashboard.title"));
    assert.dom(".admin-home__dashboard .db-configure-trigger").exists();
  });

  test("the search box shows its keys", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert.dom(".admin-home__search .d-shortcut").includesText("K");
    assert.dom(".admin-home__search").hasAttribute("aria-keyshortcuts");
  });

  test("the first three favorites that aren't pills yet end the shortcuts", async function (assert) {
    stubFavorites([
      "/admin/a",
      "/admin/features/updates/what-s-new",
      "/admin/b",
      "/admin/c",
      "/admin/d",
    ]);

    await render(<template><AdminHome /></template>);

    assert.deepEqual(hrefs(FAVORITES), ["/admin/a", "/admin/b", "/admin/c"]);
    assert.deepEqual(
      hrefs(PILLS).slice(-4),
      ["https://meta.discourse.org", "/admin/a", "/admin/b", "/admin/c"],
      "after Get support"
    );
  });

  test("shows the three latest visits", async function (assert) {
    pretender.get("/admin/features/history.json", () =>
      response({
        visits: [
          ["a", 40],
          ["b", 30],
          ["b", 29],
          ["c", 20],
          ["d", 60 * 25],
          ["a", 10],
        ].map(([page, at]) => ({
          url: `/admin/${page}`,
          i18n_key: "admin.new_navigation.registry.items.fonts.name",
          icon: "gear",
          at: minutesAgo(at),
        })),
      })
    );

    await render(<template><AdminHome /></template>);

    assert.deepEqual(hrefs(VISITS), ["/admin/a", "/admin/c", "/admin/b"]);
    assert
      .dom("[data-group='recent'] .admin-home__group-header a")
      .hasAttribute("href", "/admin/history");
  });

  test("a visit has its feature, tab, what that's for and when it was", async function (assert) {
    pretender.get("/admin/features/history.json", () =>
      response({
        visits: [
          {
            url: "/admin/features/logo/mobile",
            i18n_key: "admin.new_navigation.registry.tabs.logo.mobile.name",
            icon: "image",
            at: minutesAgo(60 * 25),
          },
        ],
      })
    );

    await render(<template><AdminHome /></template>);

    const { description } = findAdminIaFeature("logo").item;
    assert.dom(`${VISITS} strong`).hasText("Logo");
    assert.dom(`${VISITS} .admin-home__page-title`).hasText("Logo › Mobile");
    assert
      .dom(`${VISITS} .admin-home__page-description`)
      .hasText(description, "a tab without its own has the feature's");
    assert.dom(`${VISITS} .admin-home__page-age`).hasText("1 day ago");
  });

  test("Recent visits has no pages of cards and none the sidebar or a shortcut links to", async function (assert) {
    stubFavorites([
      "/admin/features/logo/logo",
      "/admin/features/badges/badges",
      "/admin/all-settings?filter=title",
    ]);
    stubVisits([
      "/admin",
      "/admin?range=last_7_days",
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
    ]);

    await render(<template><AdminHome /></template>);

    assert.deepEqual(hrefs(VISITS), [
      "/admin/features/logo/mobile",
      "/admin/all-settings?filter=logo",
    ]);
  });

  test("leaves out what it has nothing for, or can't load", async function (assert) {
    pretender.get("/admin/features/history.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert.dom("[data-group]").doesNotExist();
    assert.dom(".admin-home__dashboard").isVisible();
  });

  test("lists the problems that need attention, the important ones first, as plain text", async function (assert) {
    pretender.post("/admin/dashboard/problems.json", () => {
      assert.step("runs the checks");
      return response({ problems: [] });
    });
    pretender.get("/admin/dashboard.json", () => {
      assert.step("dashboard");
      return dashboard([
        problem(1),
        {
          ...problem(2),
          message: "See <a href='/x'>the <b>logs</b></a> &amp; fix",
        },
        problem(3, "high"),
        problem(4),
        problem(5),
      ]);
    });

    await render(<template><AdminHome /></template>);

    assert.deepEqual(texts(`${PROBLEMS} .admin-home__problem`), [
      "Problem 3",
      "Problem 1",
      "See the logs & fix",
    ]);
    assert.dom(PROBLEMS).hasClass("--high");
    assert
      .dom(`${PROBLEMS} .sr-only`)
      .exists({ count: 1 }, "only the important one is announced as such")
      .hasText(i18n("admin.new_navigation.home.high_priority"));
    assert
      .dom("[data-group='attention'] .--more")
      .hasText(i18n("admin.new_navigation.home.more_problems", { count: 2 }));
    assert.true(
      hrefs(`${PROBLEMS}, .--more`).every(
        (href) => href === "/admin/features/problem-checks/problems"
      )
    );
    assert.verifySteps(
      ["dashboard"],
      "one request, without running the checks"
    );
  });

  test("everything under the shortcuts waits, so nothing moves", async function (assert) {
    stubVisits(["/admin/features/fonts/fonts"]);
    let send;
    pretender.get(
      "/admin/dashboard.json",
      () => new Promise((resolve) => (send = () => resolve(dashboard())))
    );

    render(<template><AdminHome /></template>);
    await waitUntil(() => send);
    await new Promise((resolve) => setTimeout(resolve, 50));
    assert.dom("[data-group]").doesNotExist();
    assert.dom(".admin-home__dashboard").isNotVisible();

    send();
    await settled();
    assert.dom("[data-group='recent']").exists();
    assert.dom(".admin-home__dashboard").isVisible();
  });

  test("shows the visits when the dashboard can't load", async function (assert) {
    stubVisits(["/admin/features/fonts/fonts"]);
    pretender.get("/admin/dashboard.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert.dom("[data-group='recent']").exists();
    assert.dom(".admin-home__dashboard .db-main__error").exists();
  });

  test("Invite people opens its dialog", async function (assert) {
    const shown = [];
    this.owner.lookup("service:modal").show = (component) =>
      shown.push(component);

    await render(<template><AdminHome /></template>);
    await click("[data-shortcut='invite']");

    assert.deepEqual(shown, [CreateInvite]);
  });

  test("Manage account comes after Invite people, only where hosting provides it", async function (assert) {
    await render(<template><AdminHome /></template>);
    assert.deepEqual(shortcuts(), [
      "invite",
      "whats_new",
      "upcoming_changes",
      "support",
    ]);

    giveManageAccountTabs();
    await render(<template><AdminHome /></template>);
    assert.deepEqual(shortcuts().slice(0, 2), ["invite", "manage_account"]);
    assert
      .dom("[data-shortcut='manage_account']")
      .hasAttribute("href", "/admin/features/manage-account/billing");
  });

  test("Manage account opens hosting's own page where there is one", async function (assert) {
    const router = this.owner.lookup("service:router");
    const recognize = router.recognize.bind(router);
    router.recognize = (url) =>
      url === "/admin/manage-account"
        ? { name: "adminManageAccount" }
        : recognize(url);

    await render(<template><AdminHome /></template>);

    assert
      .dom("[data-shortcut='manage_account']")
      .hasAttribute("href", "/admin/manage-account");
  });

  test("Support opens Meta in a new tab, or the Support feature once it has tabs", async function (assert) {
    await render(<template><AdminHome /></template>);
    assert
      .dom("[data-shortcut='support']")
      .hasAttribute("target", "_blank")
      .hasAttribute("href", "https://meta.discourse.org");

    addAdminFeatureTab({
      section: adminIaCoreSections().find((s) =>
        s.items.some((i) => i.id === "support")
      ).id,
      item: "support",
      tab: { id: "tickets", name: "Tickets", settings: ["title"] },
    });
    await render(<template><AdminHome /></template>);
    assert
      .dom("[data-shortcut='support']")
      .hasAttribute("href", "/admin/features/support");
  });

  test("moderators get only what they can open", async function (assert) {
    asModerator(this.owner);
    this.owner.lookup("service:current-user").can_invite_to_forum = false;
    giveManageAccountTabs();
    stubVisits(
      ["users/all-users", "users/all-users/1/sam", "tags/tags"].map(
        (page) => `/admin/features/${page}`
      )
    );

    await render(<template><AdminHome /></template>);

    assert.deepEqual(
      hrefs(VISITS),
      ["/admin/features/users/all-users/1/sam"],
      "not a page only admins can open, nor one their sidebar links to"
    );
    assert.deepEqual(shortcuts(), ["whats_new", "support"]);
    assert.dom(".admin-home__dashboard .db-configure-trigger").doesNotExist();
  });
});
