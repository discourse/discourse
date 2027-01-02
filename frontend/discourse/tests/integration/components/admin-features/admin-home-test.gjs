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

const hrefs = (selector) =>
  [...document.querySelectorAll(selector)].map((el) => el.getAttribute("href"));

const PILLS = ".admin-home__shortcut";
const RECENT = `${PILLS}.--recent`;
const PROBLEMS = `${PILLS}.--problems`;
const EXPLORE = "[data-group='explore'] .admin-feature-card";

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

const dashboard = (problems = []) => response({ problems });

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

  test("shows search, the pills, then Explore", async function (assert) {
    await render(<template><AdminHome /></template>);

    const blocks = [
      ".admin-home__search",
      ".admin-home__shortcuts",
      "[data-group='explore']",
    ];
    assert.deepEqual(
      [...document.querySelectorAll(blocks.join(","))].map((el) =>
        blocks.findIndex((selector) => el.matches(selector))
      ),
      [0, 1, 2]
    );
  });

  test("the search box shows its keys", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert.dom(".admin-home__search .d-shortcut").includesText("K");
    assert.dom(".admin-home__search").hasAttribute("aria-keyshortcuts");
  });

  test("Explore has six features as cards, none of them recent or a favorite", async function (assert) {
    const features = () =>
      [...document.querySelectorAll(EXPLORE)].map((el) => el.dataset.featureId);
    await render(<template><AdminHome /></template>);

    const picks = features();
    assert.strictEqual(picks.length, 6);
    assert
      .dom(`${EXPLORE} .admin-feature-card__description`)
      .exists({ count: 6 }, "each says what it's for");
    assert.dom("[data-group='explore'] h2 a").doesNotExist();
    assert
      .dom("[data-group='explore'] .admin-feature-grid + .--explore-more")
      .hasText(i18n("admin.new_navigation.home.explore_more"))
      .hasAttribute("href", "/admin/features");

    const page = (id) => ({
      url: `/admin/features/${id}`,
      title: id,
      icon: "gear",
      at: Date.now(),
    });
    const { id: tabId } = findAdminIaFeature(picks[0]).item.tabs[0];
    this.owner.lookup("service:admin-features-history").visits = [
      page(`${picks[0]}/${tabId}`),
    ];
    this.owner.lookup("service:admin-features-favorites").pages = [
      page(picks[1]),
    ];
    await settled();

    assert.strictEqual(features().length, 6);
    assert.deepEqual(
      features().slice(0, 4),
      picks.slice(2),
      "the others move up"
    );
  });

  test("the first six of Recent activity come after the pills always there", async function (assert) {
    const pages = ["a", "b", "c", "d", "e", "f", "g"];
    stubVisits(
      pages.flatMap((page, index) =>
        Array(pages.length - index).fill(`/admin/${page}`)
      )
    );

    await render(<template><AdminHome /></template>);

    assert.deepEqual(
      hrefs(RECENT),
      pages.slice(0, 6).map((page) => `/admin/${page}`)
    );
    assert.dom(`li:has([data-shortcut='recent']) + li ${RECENT}`).exists();
    assert
      .dom("[data-shortcut='recent']")
      .hasAttribute("href", "/admin/history");
  });

  test("a recent feature has one pill, whichever of its tabs you used", async function (assert) {
    stubVisits([
      "/admin/features/fonts/fonts",
      "/admin/features/fonts/fonts",
      "/admin/features/badges/settings",
      "/admin/features/badges/badges",
      "/admin/features/badges/badges/1",
      "/admin/all-settings?filter=title",
      "/admin/all-settings?filter=logo",
    ]);

    await render(<template><AdminHome /></template>);

    assert.deepEqual(
      hrefs(RECENT),
      [
        "/admin/features/badges/badges",
        "/admin/features/fonts/fonts",
        "/admin/features/all-settings/settings",
      ],
      "most used first, all of its tabs together"
    );
    assert
      .dom(RECENT)
      .hasText(i18n("admin.new_navigation.registry.items.badges.name"));
  });

  test("the recent pages have no pages of cards and none the sidebar or a pill links to", async function (assert) {
    stubFavorites([
      "/admin/features/logo/logo",
      "/admin/features/badges/badges",
      "/admin/all-settings?filter=title",
    ]);
    stubVisits([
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
      "/admin/features/dashboard/highlights",
      "/admin/history",
      "/admin/recent-changes",
      "/admin/features/fonts/fonts",
    ]);

    await render(<template><AdminHome /></template>);

    assert.deepEqual(hrefs(RECENT), [
      "/admin/features/all-settings/settings",
      "/admin/features/fonts/fonts",
    ]);
  });

  test("shows the rest when the recent pages can't load", async function (assert) {
    pretender.get("/admin/features/history.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert.dom(RECENT).doesNotExist();
    assert.dom("[data-shortcut]").exists();
    assert.dom(EXPLORE).exists();
  });

  test("the first pill says how many problems there are, without running the checks", async function (assert) {
    pretender.post("/admin/dashboard/problems.json", () => {
      assert.step("runs the checks");
      return response({ problems: [] });
    });

    await render(<template><AdminHome /></template>);
    assert.dom(PROBLEMS).doesNotExist("nothing when there are none");

    pretender.get("/admin/dashboard.json", () =>
      dashboard([problem(1), problem(2, "high")])
    );
    await render(<template><AdminHome /></template>);

    assert.dom(PILLS).hasClass("--problems");
    assert
      .dom(PROBLEMS)
      .hasText(i18n("admin.new_navigation.home.problems", { count: 2 }))
      .hasAttribute("href", "/admin/features/problem-checks/problems");
    assert.verifySteps([]);
  });

  test("everything under search waits for the problems, so nothing moves", async function (assert) {
    let send;
    pretender.get(
      "/admin/dashboard.json",
      () => new Promise((resolve) => (send = () => resolve(dashboard())))
    );

    render(<template><AdminHome /></template>);
    await waitUntil(() => send);
    await new Promise((resolve) => setTimeout(resolve, 50));
    assert.dom(PILLS).doesNotExist();
    assert.dom(EXPLORE).doesNotExist();

    send();
    await settled();
    assert.dom(PILLS).exists();
    assert.dom(EXPLORE).exists();
  });

  test("shows the rest when the problems can't load", async function (assert) {
    pretender.get("/admin/dashboard.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert.dom(PROBLEMS).doesNotExist();
    assert.dom(PILLS).exists();
    assert.dom(EXPLORE).exists();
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
      "dashboard",
      "invite",
      "whats_new",
      "upcoming_changes",
      "support",
      "recent",
    ]);

    giveManageAccountTabs();
    await render(<template><AdminHome /></template>);
    assert.deepEqual(shortcuts().slice(1, 3), ["invite", "manage_account"]);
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
      [
        "users/all-users",
        "users/all-users/1/sam",
        "tags/tags",
        "groups/all-groups",
      ].map((page) => `/admin/features/${page}`)
    );

    await render(<template><AdminHome /></template>);

    assert
      .dom(RECENT)
      .doesNotExist(
        "not a page only admins can open, nor a feature their sidebar links to"
      );
    assert.deepEqual(shortcuts(), [
      "dashboard",
      "whats_new",
      "support",
      "recent",
    ]);
  });
});
