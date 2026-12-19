import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function favoritesServer(needs, { pages = [] } = {}) {
  const requests = [];

  needs.hooks.beforeEach(() => (requests.length = 0));
  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
    server.get("/admin/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
    server.get("/admin/features/favorites.json", () => {
      requests.push("GET");
      return helper.response({ pages });
    });
    server.post("/admin/features/favorites.json", (request) => {
      const page = Object.fromEntries(new URLSearchParams(request.requestBody));
      requests.push(page);
      return helper.response({ pages: [page] });
    });
    server.delete("/admin/features/favorites.json", () => {
      requests.push("DELETE");
      return helper.response({ pages: [] });
    });
  });

  return requests;
}

const FAVORITES = ".sidebar-section[data-section-name='admin-favorites']";

acceptance("Admin - favorites, new navigation off", function (needs) {
  needs.user({ admin: true });
  const requests = favoritesServer(needs);

  test("favorites are not loaded", async function (assert) {
    await visit("/admin");
    await visit("/admin/users/list/active");

    assert.dom(".admin-feature-favorite").doesNotExist();
    assert.dom(FAVORITES).doesNotExist();
    assert.deepEqual(requests, []);
  });
});

acceptance("Admin - favorites, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  const requests = favoritesServer(needs);

  test("a feature tab can be starred and unstarred", async function (assert) {
    await visit("/admin/features/appearance/branding/fonts");

    assert.strictEqual(requests[0], "GET", "loads the favorites");
    assert.dom(".admin-feature-favorite").doesNotHaveClass("--active");

    await click(".admin-feature-favorite");

    assert.dom(".admin-feature-favorite").hasClass("--active");
    assert.deepEqual(requests[1], {
      url: "/admin/features/appearance/branding/fonts",
      title: "Branding › Fonts",
      icon: requests[1].icon,
    });

    await click(".admin-feature-favorite");

    assert.dom(".admin-feature-favorite").doesNotHaveClass("--active");
    assert.strictEqual(requests[2], "DELETE");
  });

  test("a group's page of cards and All settings can be starred", async function (assert) {
    await visit("/admin/features/appearance");
    await click(".admin-feature-favorite");

    assert.strictEqual(requests.at(-1).title, "Appearance");

    await visit("/admin/all-settings");
    await click(".admin-feature-favorite");

    assert.strictEqual(requests.at(-1).url, "/admin/all-settings");
  });
});

acceptance("Admin Sidebar - Favorites, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  favoritesServer(needs);

  test("sits between the top links and Features", async function (assert) {
    await visit("/admin");

    const names = [...document.querySelectorAll(".sidebar-section")].map(
      (section) => section.dataset.sectionName
    );
    assert.deepEqual(
      names.slice(names.indexOf("admin-root"), names.indexOf("admin-root") + 3),
      ["admin-root", "admin-favorites", "admin-features"]
    );
    assert.dom(`${FAVORITES} .sidebar-section-header`).hasText("Favorites");
  });

  test("lists starred pages, which can be removed again", async function (assert) {
    await visit("/admin/features/appearance/branding/fonts");
    assert.dom(".admin-favorites-empty-state").exists();

    await click(".admin-feature-favorite");

    assert.dom(".admin-favorites-empty-state").doesNotExist();
    assert
      .dom(`${FAVORITES} .sidebar-section-link`)
      .hasText("Branding › Fonts")
      .hasAttribute("href", "/admin/features/appearance/branding/fonts");

    await click(`${FAVORITES} .sidebar-section-hover-button`);

    assert.dom(`${FAVORITES} .sidebar-section-link`).doesNotExist();
    assert.dom(".admin-feature-favorite").doesNotHaveClass("--active");
  });

  test("its header action adds the page you're on", async function (assert) {
    await visit("/admin/all-settings");
    await click(`${FAVORITES} .sidebar-section-header-button`);

    assert.dom(`${FAVORITES} .sidebar-section-link`).hasText("All settings");
  });
});

acceptance("Admin - favorites, new navigation on, moderator", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.settings({ admin_new_navigation: true });
  favoritesServer(needs, {
    pages: [{ url: "/admin/features/members", title: "Members" }],
  });

  test("moderators can star the pages they use", async function (assert) {
    await visit("/admin/features/members");

    assert.dom(".admin-feature-favorite").hasClass("--active");
    assert.dom(`${FAVORITES} .sidebar-section-link`).hasText("Members");
  });
});
