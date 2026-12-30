import { click, render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHome from "discourse/admin/components/admin-home";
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

const RECENT = "[data-group='recent'] .admin-feature-tile";
const PILLS = ".admin-home__shortcut";
const PROBLEMS = `${PILLS}.--problems`;
const EXPLORE = `${PILLS}.--explore`;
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

  test("shows search, the pills, then Recent, and no dashboard", async function (assert) {
    stubVisits(["/admin/features/fonts/fonts"]);

    await render(<template><AdminHome /></template>);

    const blocks = [
      ".admin-home__search",
      ".admin-home__shortcuts",
      "[data-group='recent']",
    ];
    assert.deepEqual(
      [...document.querySelectorAll(blocks.join(","))].map((el) =>
        blocks.findIndex((selector) => el.matches(selector))
      ),
      [0, 1, 2]
    );
    assert.dom(".db-main").doesNotExist();
  });

  test("the search box shows its keys", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert.dom(".admin-home__search .d-shortcut").includesText("K");
    assert.dom(".admin-home__search").hasAttribute("aria-keyshortcuts");
  });

  test("the first three favorites that aren't pills yet come after Get support", async function (assert) {
    stubFavorites([
      "/admin/a",
      "/admin/features/updates/what-s-new",
      "/admin/b",
      "/admin/c",
      "/admin/d",
    ]);

    await render(<template><AdminHome /></template>);

    assert.deepEqual(hrefs(FAVORITES), ["/admin/a", "/admin/b", "/admin/c"]);
    assert.deepEqual(hrefs(PILLS).slice(-7, -3), [
      "https://meta.discourse.org",
      "/admin/a",
      "/admin/b",
      "/admin/c",
    ]);
  });

  test("three features to explore end the pills, none of them in Recent or Favorites", async function (assert) {
    await render(<template><AdminHome /></template>);
    const picks = hrefs(EXPLORE);
    assert.strictEqual(picks.length, 3);
    assert.true(
      picks.every((href) => href.startsWith("/admin/features/")),
      picks.join()
    );
    assert.deepEqual(hrefs(PILLS).slice(-3), picks);
    assert.dom(EXPLORE).hasAttribute("title", /./, "says what it's for");

    this.owner.lookup("service:admin-features-history").visits = [
      { url: picks[0], title: "Visited", icon: "gear", at: Date.now() },
    ];
    this.owner.lookup("service:admin-features-favorites").pages = [
      { url: picks[1], title: "Starred", icon: "gear" },
    ];
    await settled();

    assert.strictEqual(hrefs(EXPLORE).length, 3);
    assert.strictEqual(hrefs(EXPLORE)[0], picks[2], "the others move up");
  });

  test("Recent has the first six of Recent activity", async function (assert) {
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
    assert
      .dom("[data-group='recent'] h2 a")
      .hasAttribute("href", "/admin/history");
  });

  test("Recent has no pages of cards and none the sidebar or a pill links to", async function (assert) {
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
    ]);

    await render(<template><AdminHome /></template>);

    assert.deepEqual(hrefs(RECENT), [
      "/admin/features/logo/mobile",
      "/admin/all-settings?filter=logo",
    ]);
  });

  test("leaves Recent out when it can't load", async function (assert) {
    pretender.get("/admin/features/history.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert.dom("[data-group='recent']").doesNotExist();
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
    stubVisits(["/admin/features/fonts/fonts"]);
    let send;
    pretender.get(
      "/admin/dashboard.json",
      () => new Promise((resolve) => (send = () => resolve(dashboard())))
    );

    render(<template><AdminHome /></template>);
    await waitUntil(() => send);
    await new Promise((resolve) => setTimeout(resolve, 50));
    assert.dom(PILLS).doesNotExist();
    assert.dom(RECENT).doesNotExist();

    send();
    await settled();
    assert.dom(PILLS).exists();
    assert.dom(RECENT).exists();
  });

  test("shows the rest when the problems can't load", async function (assert) {
    stubVisits(["/admin/features/fonts/fonts"]);
    pretender.get("/admin/dashboard.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert.dom(PROBLEMS).doesNotExist();
    assert.dom(PILLS).exists();
    assert.dom(RECENT).exists();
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
      hrefs(RECENT),
      ["/admin/features/users/all-users/1/sam"],
      "not a page only admins can open, nor one their sidebar links to"
    );
    assert.deepEqual(shortcuts(), ["whats_new", "support"]);
  });
});
