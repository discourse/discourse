import {
  click,
  currentURL,
  fillIn,
  findAll,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import searchFixtures from "discourse/tests/fixtures/search-fixtures";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Command Center - Disabled", function (needs) {
  needs.user();
  needs.settings({ enable_command_center: false });

  test("does not open on shortcut when upcoming change is disabled", async function (assert) {
    await visit("/latest");
    assert
      .dom(".command-center-toggle")
      .doesNotExist("header trigger is hidden");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom(".command-center-modal")
      .doesNotExist("command center stays closed when disabled");

    await triggerKeyEvent(document, "keypress", "?".charCodeAt(0));
    assert
      .dom(".keyboard-shortcuts-modal")
      .exists("keyboard shortcuts help modal opens");
    assert
      .dom(".keyboard-shortcuts-modal")
      .doesNotContainText(
        "Open command center",
        "command center is hidden from keyboard help modal"
      );
  });
});

acceptance("Command Center - Enabled", function (needs) {
  needs.user();
  needs.settings({
    enable_command_center: true,
    tagging_enabled: true,
    allow_uncategorized_topics: true,
  });
  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({
        users: [
          {
            id: 42,
            username: "alice",
            name: "Alice Example",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/a/8c91f0/{size}.png",
          },
        ],
        groups: [
          {
            id: 10,
            name: "alice-team",
            full_name: "Alice Team",
            messageable: true,
          },
          {
            id: 11,
            name: "alice-restricted",
            full_name: "Alice Restricted",
            messageable: false,
          },
        ],
      })
    );

    server.get("/search/query", () =>
      helper.response(searchFixtures["search/query"])
    );

    server.post("/t/280/notifications", () => helper.response({}));
  });

  test("toggles via Cmd/Ctrl+K with no header icon and respects text inputs unless Alt is held", async function (assert) {
    await visit("/latest");

    assert
      .dom(".command-center-toggle")
      .doesNotExist("does not render header icon when enabled");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom(".command-center-modal")
      .exists("opens command center with primary modifier + K");
    assert
      .dom(".command-center__modes")
      .doesNotExist("does not render mode chips bar");
    assert
      .dom(".command-center__footer")
      .doesNotExist("does not render footer hints bar");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom(".command-center-modal")
      .doesNotExist("closes command center when pressed again");

    await click("#create-topic");
    assert.dom(".d-editor-input").exists("composer textarea is open");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", metaModifier);
    assert
      .dom(".command-center-modal")
      .doesNotExist("does not hijack plain mod+K inside composer textarea");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    assert
      .dom(".command-center-modal")
      .exists("opens command center inside textarea when Alt is held");
  });

  test("navigates to discovered routes and records recent history", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    const initialGroupKeys = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    const navGroupIndex = initialGroupKeys.indexOf("navigation");
    const actionsGroupIndex = initialGroupKeys.indexOf("actions");
    assert.notStrictEqual(
      navGroupIndex,
      -1,
      "renders Navigation group on empty query"
    );
    assert.notStrictEqual(
      actionsGroupIndex,
      -1,
      "renders Actions group on empty query"
    );
    assert.true(
      navGroupIndex < actionsGroupIndex,
      "renders Navigation group ahead of Actions group on discovery routes"
    );

    const initialNavIds = findAll(
      '[data-group="navigation"] .command-center__item'
    ).map((element) => element.dataset.commandId);
    assert.true(
      initialNavIds.includes("nav:home"),
      "includes Home in empty-query Navigation group"
    );
    assert.true(
      initialNavIds.includes("nav:latest"),
      "includes Latest in empty-query Navigation group"
    );
    assert.true(
      initialNavIds.includes("nav:new"),
      "includes New in empty-query Navigation group"
    );
    assert.true(
      initialNavIds.includes("nav:categories"),
      "includes Categories in empty-query Navigation group"
    );

    await fillIn(".command-center__input", "home");
    assert
      .dom('[data-group="navigation"] [data-command-id="nav:home"]')
      .exists("discovers Home item from nav menu")
      .hasAttribute("href", "/");

    await fillIn(".command-center__input", "latest");
    assert
      .dom('[data-group="navigation"] [data-command-id="nav:latest"]')
      .exists("discovers Latest item from nav menu")
      .hasAttribute("href", "/latest");

    await fillIn(".command-center__input", "new");
    assert
      .dom('[data-group="navigation"] [data-command-id="nav:new"]')
      .exists("discovers enabled New nav menu item")
      .hasAttribute("href", "/new");

    await fillIn(".command-center__input", "categories");
    assert.strictEqual(
      document.querySelector(
        '[data-command-id="nav:categories"] .command-center__item-label'
      ).textContent,
      "Categories",
      "renders no extra space after highlight match"
    );

    await click('[data-command-id="nav:categories"]');

    assert.strictEqual(
      currentURL(),
      "/categories",
      "transitions to selected route"
    );
    assert
      .dom(".command-center-modal")
      .doesNotExist("closes modal after navigation");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom('[data-group="recent"] [data-command-id="nav:categories"]')
      .exists("shows recently visited route on next open");
  });

  test("surfaces contextual topic actions and notification sub-menu", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom(".command-center-modal")
      .hasAttribute(
        "aria-label",
        "Command center",
        "exposes accessible dialog label even when modal header is hidden"
      );
    assert
      .dom('[data-group="contextual"] [data-command-id="topic:reply"]')
      .exists("includes contextual reply action on topic page");
    assert
      .dom('[data-group="contextual"] [data-command-id="topic:copy-link"]')
      .exists("includes contextual copy link action on topic page");

    await click('[data-command-id="topic:notifications"]');
    assert
      .dom('[data-command-id="topic:notify-watching"]')
      .exists("opens topic notification level sub-menu");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    assert
      .dom(".command-center-modal")
      .exists("keeps real modal open when pressing Escape inside a sub-menu");
    assert
      .dom(".command-center__scope-label")
      .doesNotExist("returns from sub-menu to root palette on Escape");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    assert
      .dom(".command-center-modal")
      .doesNotExist("closes modal on second Escape from root palette");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="topic:notifications"]');
    await click('[data-command-id="topic:notify-watching"]');
    assert
      .dom(".command-center-modal")
      .doesNotExist("closes modal after changing notification level");
  });

  test("matches commands, tags, users, groups, and topics in main flow plus keyboard help", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "log out");
    assert
      .dom('[data-command-id="action:logout"]')
      .exists("matches commands directly in main flow");

    await fillIn(".command-center__input", "monkey");
    assert
      .dom('[data-group="tags"] [data-command-id="tag:monkey"]')
      .exists("loads matching tags in main flow without prefix");

    await fillIn(".command-center__input", "#monkey");
    assert
      .dom(".command-center__scope-label")
      .doesNotExist("does not convert # into a scope pill");
    assert
      .dom('[data-group="tags"] [data-command-id="tag:monkey"]')
      .exists("still matches tags when # prefix is typed");

    await fillIn(".command-center__input", "alice");
    assert
      .dom('[data-command-id="user:alice"]')
      .exists("loads matching users in main flow");
    assert
      .dom('[data-command-id="group:alice-team"]')
      .exists("loads matching groups in main flow");

    const aliceGroupKeys = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    assert.true(
      aliceGroupKeys.indexOf("users") < aliceGroupKeys.indexOf("search"),
      "ranks direct user matches ahead of search fallback"
    );

    await fillIn(".command-center__input", "> latest");
    assert
      .dom(".command-center__scope-label")
      .doesNotExist("does not convert > into a scope pill");
    assert
      .dom('[data-command-id="nav:latest"]')
      .doesNotExist("excludes navigation pages when > command prefix is typed");

    await fillIn(".command-center__input", "vagrant");
    assert
      .dom('[data-group="topics"] .command-center__item')
      .exists("loads async topic search results in main flow");
    assert
      .dom('[data-group="search"] .command-center__item')
      .exists("shows full-page search fallback option");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    assert
      .dom(".command-center-modal")
      .doesNotExist(
        "dismisses modal on Escape even when search input has text"
      );
    await triggerKeyEvent(document, "keypress", "?".charCodeAt(0));
    assert
      .dom(".keyboard-shortcuts-modal")
      .includesText(
        "Open command center",
        "lists command center in keyboard shortcuts help modal"
      );
  });

  test("drills down into quick actions for matched users and groups", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "alice");
    assert
      .dom('[data-command-id="user:alice"] img.command-center__item-image')
      .exists("renders user avatar prefix on matched user item");
    assert
      .dom('[data-command-id="user:alice"] .command-center__item-arrow')
      .exists("shows sub-menu arrow on matched user item");

    await click('[data-command-id="user:alice"]');
    assert
      .dom(".command-center__scope-label")
      .hasText("alice", "opens quick-actions sub-menu for selected user");
    assert
      .dom('[data-command-id="user:profile:alice"]')
      .hasAttribute("href", "/u/alice", "includes user profile action");
    assert
      .dom('[data-command-id="user:message:alice"]')
      .exists("includes private message action for user");
    assert
      .dom('[data-command-id="user:admin:alice"]')
      .hasAttribute(
        "href",
        "/admin/users/42/alice",
        "includes admin user link for staff"
      );

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    await fillIn(".command-center__input", "alice");
    await click('[data-command-id="group:alice-team"]');
    assert
      .dom(".command-center__scope-label")
      .hasText("Alice Team", "opens quick-actions sub-menu for selected group");
    assert
      .dom('[data-command-id="group:view:alice-team"]')
      .hasAttribute("href", "/g/alice-team", "includes group page action");
    assert
      .dom('[data-command-id="group:message:alice-team"]')
      .exists("includes private message action for group");
    assert
      .dom('[data-command-id="group:manage:alice-team"]')
      .hasAttribute(
        "href",
        "/g/alice-team/manage",
        "includes manage group action for admin"
      );

    await fillIn(".command-center__input", "manage");
    assert
      .dom('[data-command-id="group:manage:alice-team"]')
      .exists("filters group quick actions inside sub-menu");
    assert
      .dom('[data-command-id="group:view:alice-team"]')
      .doesNotExist("hides non-matching actions when filtering sub-menu");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    await fillIn(".command-center__input", "alice");
    await click('[data-command-id="group:alice-restricted"]');
    assert
      .dom('[data-command-id="group:message:alice-restricted"]')
      .doesNotExist("does not offer Message action for non-messageable group");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    await fillIn(".command-center__input", "alice");
    await click('[data-command-id="group:alice-team"]');
    await click('[data-command-id="group:message:alice-team"]');
    assert
      .dom("#reply-control.open")
      .exists("opens composer when selecting group message action");
    assert
      .dom(".add-warning")
      .doesNotExist(
        "does not offer official warning checkbox when messaging a group"
      );
  });
});

acceptance("Command Center - Admin Support", function (needs) {
  needs.user({ admin: true, moderator: true });
  needs.settings({ enable_command_center: true });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );
  });

  test("surfaces admin sidebar screens, reports, resolved settings, themes, and upcoming changes from forum pages", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    const emptyGroupKeys = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    const navGroupIndex = emptyGroupKeys.indexOf("navigation");
    const actionsGroupIndex = emptyGroupKeys.indexOf("actions");
    assert.notStrictEqual(navGroupIndex, -1, "renders Navigation group");
    assert.notStrictEqual(actionsGroupIndex, -1, "renders Actions group");
    assert.true(
      navGroupIndex < actionsGroupIndex,
      "places Navigation ahead of Actions for staff on forum routes"
    );

    const pinnedIds = findAll('[data-group="navigation"] .command-center__item')
      .slice(0, 5)
      .map((element) => element.dataset.commandId);
    assert.deepEqual(
      pinnedIds,
      ["nav:home", "nav:admin", "nav:latest", "nav:new", "nav:categories"],
      "pins Home, Admin, Latest, New, and Categories at the top of Navigation"
    );

    await fillIn(".command-center__input", "admin");
    assert
      .dom('[data-group="navigation"] [data-command-id="nav:admin"]')
      .exists("shows Admin under Navigation when searching 'admin'");
    assert
      .dom('[data-group="admin"] [data-command-id="admin:page:admin_home"]')
      .doesNotExist("avoids duplicate /admin dashboard entry in Admin group");

    await fillIn(".command-center__input", "backup logs");
    assert
      .dom(
        '[data-group="admin"] [data-command-id="admin:page:admin_backups_logs"]'
      )
      .exists("shows 3rd-level admin sidebar screen for admins")
      .hasAttribute(
        "href",
        "/admin/backups/logs",
        "links directly to backups logs URL"
      );

    await fillIn(".command-center__input", "sharing");
    assert
      .dom(
        '[data-group="admin"] [data-command-id="admin:page:admin_content_sharing"]'
      )
      .exists("shows Community > Content > Sharing tab for admins")
      .hasAttribute(
        "href",
        "/admin/config/content/sharing",
        "links directly to Content > Sharing URL"
      );

    await fillIn(".command-center__input", "components");
    assert
      .dom(
        '[data-group="admin"] [data-command-id="admin:page:admin_components"]'
      )
      .exists("shows Appearance > Themes & components > Components tab")
      .hasAttribute(
        "href",
        "/admin/config/customize/components",
        "links directly to Customize > Components URL"
      );

    await fillIn(".command-center__input", "logins");
    assert
      .dom(
        '[data-group="reports"] [data-command-id="admin:report:admin_logins"]'
      )
      .exists("shows matching report under Reports group for admin");
    assert.strictEqual(
      document.querySelector(
        '[data-command-id="admin:report:admin_logins"] .command-center__item-label'
      ).textContent,
      "Admin Logins",
      "renders report label without extra highlight spacing"
    );

    await fillIn(".command-center__input", "title");
    assert
      .dom(
        '[data-group="admin_settings"] [data-command-id="admin:setting:title"]'
      )
      .exists("shows matching site setting under Site settings group")
      .hasAttribute(
        "href",
        "/admin/config/about?filter=title",
        "resolves setting URL to its config area page"
      );

    await fillIn(".command-center__input", "clickable topic");
    assert
      .dom('[data-group="admin"] [data-command-id="admin:component:59"]')
      .exists("shows matching theme component")
      .hasAttribute("href", "/admin/customize/components/59");

    await fillIn(".command-center__input", "upload debug");
    assert
      .dom(
        '[data-group="admin"] [data-command-id="admin:upcoming_change:enable_upload_debug_mode"]'
      )
      .exists("shows matching upcoming change")
      .hasAttribute(
        "href",
        "/admin/config/upcoming-changes?changeNamesFilter=enable_upload_debug_mode"
      );
  });

  test("opens admin-scoped Command Center from sidebar search while preserving Cmd+/ admin search on admin routes", async function (assert) {
    await visit("/admin");
    assert
      .dom(".sidebar-search__input")
      .exists("renders admin sidebar search input");

    await click(".sidebar-search__input");
    assert
      .dom(".command-center-modal")
      .exists("opens Command Center instead of legacy Admin Search modal");
    assert
      .dom(".command-center__input-group .command-center__input-icon")
      .exists("renders search icon inside the input wrapper");
    assert
      .dom(".admin-search-modal")
      .doesNotExist("does not open legacy Admin Search modal");
    assert
      .dom(".command-center__scope-label")
      .hasText("Admin", "opens pre-scoped to Admin");
    assert
      .dom('[data-group="admin"] [data-command-id="admin:page:admin_home"]')
      .exists("shows admin sidebar screens immediately in empty admin scope");
    assert
      .dom(
        '[data-group="reports"] [data-command-id="admin:report:admin_logins"]'
      )
      .exists("shows admin reports in empty admin scope");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    assert.dom(".command-center-modal").doesNotExist("closes modal on Escape");

    await triggerKeyEvent(document, "keydown", "/", metaModifier);
    assert
      .dom(".admin-search-modal")
      .exists("keeps mod+/ opening the existing admin search modal");
    assert
      .dom(".command-center-modal")
      .doesNotExist("does not open Command Center via mod+/");
  });

  test("prioritizes admin results over other groups and avoids cross-word subsequence noise on admin routes", async function (assert) {
    await visit("/admin/reports");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "repo");
    assert
      .dom(
        '[data-group="admin"] [data-command-id="admin:page:admin_all_reports"]'
      )
      .hasClass(
        "is-selected",
        "selects Reports first when searching repo on admin routes"
      );
    assert
      .dom('[data-command-id="user:preferences:profile"]')
      .doesNotExist("does not match Preferences › Profile for repo");
    assert
      .dom('[data-command-id="admin:page:admin_themes_and_components"]')
      .doesNotExist("does not match Themes & components for repo");

    await fillIn(".command-center__input", "security");
    const groupKeys = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    const adminIndex = groupKeys.indexOf("admin");
    const userIndex = groupKeys.indexOf("user");

    assert.notStrictEqual(adminIndex, -1, "includes Admin group");
    assert.notStrictEqual(userIndex, -1, "includes Account group");
    assert.true(
      adminIndex < userIndex,
      "places Admin group before Account group when on admin routes"
    );
  });
});

acceptance("Command Center - Moderator Scoping", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.settings({ enable_command_center: true });

  let adminSearchCalled = false;

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );

    server.get("/admin/search/all.json", () => {
      adminSearchCalled = true;
      return helper.response(403, {});
    });
  });

  test("surfaces moderator sidebar screens without fetching admin-only search or reports", async function (assert) {
    adminSearchCalled = false;
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "watched words");
    assert
      .dom(
        '[data-group="admin"] [data-command-id="admin:page:admin_watched_words"]'
      )
      .exists("shows moderator-accessible admin sidebar page");

    await fillIn(".command-center__input", "backups");
    assert
      .dom('[data-group="admin"] [data-command-id="admin:page:admin_backups"]')
      .doesNotExist("hides admin-only sidebar pages from moderator");

    await fillIn(".command-center__input", "logins");

    assert.false(
      adminSearchCalled,
      "does not request /admin/search/all.json for non-admin moderator"
    );
    assert
      .dom('[data-group="reports"]')
      .doesNotExist("does not render Reports group for non-admin moderator");
  });
});

acceptance("Command Center - Non-Staff Navigation", function (needs) {
  needs.user({ admin: false, moderator: false });
  needs.settings({ enable_command_center: true });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );
  });

  test("omits Admin from Navigation while keeping primary discovery items first for non-staff", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    const groupKeys = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    const navIndex = groupKeys.indexOf("navigation");
    const actionsIndex = groupKeys.indexOf("actions");
    assert.notStrictEqual(navIndex, -1, "renders Navigation group");
    assert.notStrictEqual(actionsIndex, -1, "renders Actions group");
    assert.true(
      navIndex < actionsIndex,
      "places Navigation ahead of Actions for non-staff users"
    );

    assert
      .dom('[data-command-id="nav:admin"]')
      .doesNotExist("hides Admin navigation item from non-staff users");
    assert.deepEqual(
      findAll('[data-group="navigation"] .command-center__item')
        .slice(0, 4)
        .map((element) => element.dataset.commandId),
      ["nav:home", "nav:latest", "nav:new", "nav:categories"],
      "pins Home, Latest, New, and Categories first for non-staff users"
    );
  });
});

acceptance("Command Center - Anonymous", function (needs) {
  needs.settings({ enable_command_center: true });

  test("does not open on shortcut or show in help modal for anonymous visitors", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom(".command-center-modal")
      .doesNotExist("keeps command center closed on mod+K when anonymous");

    await triggerKeyEvent(document, "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    assert
      .dom(".command-center-modal")
      .doesNotExist("keeps command center closed on mod+alt+K when anonymous");

    await triggerKeyEvent(document, "keypress", "?".charCodeAt(0));
    assert
      .dom(".keyboard-shortcuts-modal")
      .exists("opens keyboard shortcuts help modal");
    assert
      .dom(".keyboard-shortcuts-modal")
      .doesNotContainText(
        "Open command center",
        "hides command center shortcut from anonymous users"
      );
  });
});
