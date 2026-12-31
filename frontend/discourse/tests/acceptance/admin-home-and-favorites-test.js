import {
  click,
  currentURL,
  fillIn,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import { AUTO_GROUPS } from "discourse/lib/constants";
import {
  addAdminFeature,
  adminFeatureUrl,
  setupTabSettings,
  stubAdminFeatureRequests,
} from "discourse/tests/helpers/admin-ia-helpers";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Home and Favorites", function (needs) {
  needs.user({ admin: true, visibleGroups: [AUTO_GROUPS.admins] });
  setupTabSettings(needs.hooks);
  needs.settings({ enable_command_center: false, navigation_menu: "sidebar" });
  needs.pretender((server, helper) => {
    stubAdminFeatureRequests(server, helper);
    server.post("/admin/features/favorites.json", (request) => {
      const page = Object.fromEntries(new URLSearchParams(request.requestBody));
      return helper.response({ pages: [page] });
    });
    server.delete("/admin/features/favorites.json", () =>
      helper.response({ pages: [] })
    );
  });

  test("starring a feature adds it to Favorites in the sidebar", async function (assert) {
    await visit(adminFeatureUrl("logo", "mobile"));
    await click(".admin-feature-favorite");

    assert
      .dom(".sidebar-section[data-section-name='admin-favorites']")
      .includesText("Mobile")
      .doesNotIncludeText("Logo ›");
  });

  test("favorites that would read the same keep their feature's name", async function (assert) {
    const url = adminFeatureUrl;
    const pages = [
      { title: "Chat › Settings", url: url("logo", "mobile") },
      { title: "Events › Settings", url: url("logo", "logo") },
      { title: "Users › All users", url: url("users", "all-users") },
    ];
    pretender.get("/admin/features/favorites.json", () => response({ pages }));

    await visit("/admin");
    assert.deepEqual(
      [
        ...document.querySelectorAll(
          "[data-section-name='admin-favorites'] .sidebar-section-link"
        ),
      ].map((link) => link.textContent.trim()),
      ["Chat › Settings", "Events › Settings", "All users"]
    );
  });

  test("a feature's page of cards and its first tab are starred apart", async function (assert) {
    pretender.get("/admin/features/favorites.json", () =>
      response({ pages: [{ url: adminFeatureUrl("logo"), title: "Logo" }] })
    );

    await visit(adminFeatureUrl("logo"));
    assert.dom(".admin-feature-favorite").hasClass("--active");

    await visit(adminFeatureUrl("logo", "logo"));
    assert.dom(".admin-feature-favorite").doesNotHaveClass("--active");
  });

  test("the sidebar highlights the most specific favorite the page is in", async function (assert) {
    for (const [id, name] of [
      ["notes", "Notes"],
      ["drafts", "Drafts"],
    ]) {
      addAdminFeature({
        section: "writing",
        item: { id, name, icon: "pencil" },
        tabs: ["one", "two"].map((tab) => ({
          id: tab,
          name: tab,
          settings: ["poll_enabled"],
        })),
      });
    }
    const tab = adminFeatureUrl;
    const pages = [
      { title: "Member experience", url: tab("members") },
      { title: "Writing", url: tab("writing") },
      { title: "Moderation", url: tab("moderation") },
      { title: "Logo", url: tab("logo") },
      { title: "Logo › Mobile", url: tab("logo", "mobile") },
      { title: "Notes", url: tab("notes", "one") },
      { title: "Fonts", url: `${tab("fonts")}?x=1` },
    ];
    pretender.get("/admin/features/favorites.json", () => response({ pages }));
    const highlighted = () =>
      [...document.querySelectorAll(".admin-panel .active")].map(
        (link) => link.dataset.linkName
      );
    const favorite = (url) => `admin_ia_favorite_${url}`;

    for (const [url, expected, message] of [
      [tab("logo", "mobile"), favorite(tab("logo", "mobile")), "a tab"],
      [tab("logo", "logo"), favorite(tab("logo")), "its feature's other tab"],
      [
        tab("notes", "two"),
        favorite(tab("notes", "one")),
        "a tab named after its feature stands for all of it",
      ],
      [tab("drafts", "two"), favorite(tab("writing")), "part of a page"],
      [tab("members"), favorite(tab("members")), "the page itself"],
      [tab("moderation"), favorite(tab("moderation")), "another page"],
      [tab("fonts"), "admin_ia_section_appearance", "not only a filtered view"],
      ["/admin", "admin_ia_home", "in no favorite"],
    ]) {
      await visit(url);
      assert.deepEqual(highlighted(), [expected], `${message}: ${url}`);
    }
  });

  test("a favorite tab isn't highlighted on its feature's other tabs", async function (assert) {
    const url = adminFeatureUrl("logo", "mobile");
    pretender.get("/admin/features/favorites.json", () =>
      response({ pages: [{ title: "Logo › Mobile", url }] })
    );

    await visit(adminFeatureUrl("logo", "logo"));
    assert
      .dom(`.sidebar-section-link[data-link-name='admin_ia_favorite_${url}']`)
      .doesNotHaveClass("active");
    assert
      .dom("[data-link-name='admin_ia_section_appearance']")
      .hasClass("active");
  });

  test("a group's page of cards can be starred too", async function (assert) {
    await visit(adminFeatureUrl("appearance"));
    await click(".admin-feature-favorite");

    assert
      .dom(".sidebar-section[data-section-name='admin-favorites']")
      .includesText("Appearance");
  });

  test("any admin page can be added to Favorites and removed again", async function (assert) {
    await visit("/admin/all-settings");
    assert
      .dom(".admin-favorites-empty-state")
      .exists("says how to add a favorite");

    await click(
      ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-header-button"
    );

    assert
      .dom(".sidebar-section[data-section-name='admin-favorites']")
      .includesText("All settings");

    await click(
      ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-hover-button"
    );
    assert
      .dom(
        ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-link"
      )
      .doesNotExist();
  });

  test("admin search is the command center, not the sidebar", async function (assert) {
    await visit("/admin");
    assert.dom(".sidebar-search").doesNotExist();

    await click(".admin-home__search");
    assert.dom(".command-center-modal").exists("on with the change");

    await fillIn(".command-center__input", "logo");
    await click("[data-command-id='admin-all-settings:logo']");

    assert.strictEqual(currentURL(), "/admin/all-settings?filter=logo");
    assert
      .dom(".admin-site-settings-filter-controls .d-filter-controls__input")
      .hasValue("logo");
  });

  test("Cmd/Ctrl+K opens the admin's search, also from a text field", async function (assert) {
    const scope = ".command-center__scope-label";
    const press = (target) =>
      triggerKeyEvent(target, "keydown", "K", metaModifier);

    await visit("/admin/all-settings");
    await press(document);
    assert.dom(scope).hasText(i18n("command_center.scopes.admin"));

    await press(document);
    assert.dom(".command-center-modal").doesNotExist("the keys close it too");

    await press(
      ".admin-site-settings-filter-controls .d-filter-controls__input"
    );
    assert.dom(scope).exists();
    await press(document);

    await visit("/latest");
    await press(document);
    assert.dom(".command-center-modal").exists();
    assert.dom(scope).doesNotExist("not limited to the admin elsewhere");
  });
});

acceptance("Admin - Home with unseen features", function (needs) {
  needs.user({ admin: true, has_unseen_features: true });
  needs.settings({ navigation_menu: "sidebar" });

  // parity: sidebar.whats-new.dot
  test("Home shows a dot while there are unseen features", async function (assert) {
    await visit("/admin");

    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_ia_home'] .admin-sidebar-nav-link__dot"
      )
      .exists();
    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_ia_dashboard'] .admin-sidebar-nav-link__dot"
      )
      .doesNotExist();
  });
});

acceptance(
  "Admin - Home with unseen features for moderators",
  function (needs) {
    needs.user({ admin: false, moderator: true, has_unseen_features: true });
    needs.settings({ navigation_menu: "sidebar" });

    // parity: sidebar.whats-new.dot
    test("Home shows a dot while there are unseen features", async function (assert) {
      await visit("/admin");

      assert
        .dom(
          ".sidebar-section-link[data-link-name='admin_ia_home'] .admin-sidebar-nav-link__dot"
        )
        .exists();
    });
  }
);
