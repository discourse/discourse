import {
  click,
  currentURL,
  fillIn,
  find,
  findAll,
  settled,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { cloneJSON } from "discourse/lib/object";
import searchFixtures from "discourse/tests/fixtures/search-fixtures";
import {
  acceptance,
  metaModifier,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Command Center - Disabled", function (needs) {
  needs.user();
  needs.settings({ enable_command_center: false });

  test("does not open on shortcut when upcoming change is disabled", async function (assert) {
    await visit("/latest");
    assert
      .dom(".command-center-toggle")
      .doesNotExist("header trigger is hidden");

    await click(
      ".sidebar-section[data-section-name='community'] .sidebar-more-section-trigger"
    );
    assert
      .dom(
        ".sidebar-more-section-content [data-list-item-name='command-center']"
      )
      .doesNotExist("hides Command Center button in sidebar More menu");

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
    await triggerKeyEvent(".keyboard-shortcuts-modal", "keydown", "Escape");

    await visit("/admin");
    await triggerKeyEvent(document, "keydown", "/", metaModifier);
    assert
      .dom(".admin-search-modal")
      .exists("falls back to legacy Admin Search modal on mod+/ when disabled");
  });
});

acceptance("Command Center - Enabled", function (needs) {
  needs.user({
    sidebar_tags: [
      { id: 4, name: "pm-secret", slug: "pm-secret", pm_only: true },
    ],
  });
  needs.settings({
    enable_command_center: true,
    enable_emoji: true,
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

    server.get("/search/query", () => {
      const payload = cloneJSON(searchFixtures["search/query"]);
      const vagrantTopic = payload.topics.find((topic) => topic.id === 12170);
      if (vagrantTopic) {
        vagrantTopic.title =
          "Development environment: Vagrant or Docker? :rocket:";
        vagrantTopic.fancy_title = vagrantTopic.title;
        vagrantTopic.tags = [{ id: 1, name: "vagrant", slug: "vagrant" }];
      }
      return helper.response(payload);
    });

    server.post("/t/280/notifications", () => helper.response({}));
  });

  test("toggles via Cmd/Ctrl+K with no header icon, respects text inputs, and shows in keyboard help", async function (assert) {
    await visit("/latest");

    assert
      .dom(".command-center-toggle")
      .doesNotExist("does not render header icon when enabled");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom(".command-center-modal")
      .exists("opens command center with primary modifier + K");
    assert
      .dom('[data-group="navigation"] .command-center__item-subtitle')
      .doesNotExist("does not render subtitles on navigation items");

    const modalStyle = getComputedStyle(find(".d-modal.command-center-modal"));
    const bodyStyle = getComputedStyle(
      find(".d-modal.command-center-modal .d-modal__body")
    );
    const resultsStyle = getComputedStyle(find(".command-center__results"));
    assert.strictEqual(
      modalStyle.overflow,
      "hidden",
      "prevents outer modal wrapper from scrolling"
    );
    assert.strictEqual(
      bodyStyle.overflow,
      "hidden",
      "prevents modal body wrapper from scrolling"
    );
    assert.strictEqual(
      resultsStyle.overscrollBehavior,
      "contain",
      "contains scroll chaining inside command center results"
    );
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
    assert
      .dom(".upsert-hyperlink-modal")
      .exists("keeps plain mod+K opening insert link modal in composer");
    await click(".upsert-hyperlink-modal .btn-transparent");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    assert
      .dom(".command-center-modal")
      .exists("opens command center inside textarea when Alt is held");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    await triggerKeyEvent(document, "keypress", "?".charCodeAt(0));
    assert
      .dom(".keyboard-shortcuts-modal")
      .includesText(
        "Open command center",
        "lists command center in keyboard shortcuts help modal"
      );
  });

  test("opens from Community sidebar More menu with right-aligned keyboard shortcut", async function (assert) {
    updateCurrentUser({ admin: false });
    await visit("/latest");

    await click(
      ".sidebar-section[data-section-name='community'] .sidebar-more-section-trigger"
    );

    assert
      .dom(".sidebar-more-section-content .dropdown-menu__divider")
      .doesNotExist("does not render divider for non-admins");
    assert
      .dom(
        ".sidebar-more-section-content .dropdown-menu > li:last-child [data-list-item-name='command-center']"
      )
      .exists("renders Command Center at the end of the main More list");
    assert
      .dom(
        ".sidebar-more-section-content [data-list-item-name='command-center']"
      )
      .exists("renders Command Center button inside Community More menu");
    assert
      .dom(
        ".sidebar-more-section-content [data-list-item-name='command-center'] .sidebar-section-link-content-text"
      )
      .hasText(
        i18n("command_center.modal_title"),
        "labels button as Command center"
      );
    assert
      .dom(
        ".sidebar-more-section-content [data-list-item-name='command-center']"
      )
      .hasAttribute(
        "aria-keyshortcuts",
        /.+/,
        "sets aria-keyshortcuts when keyboard is detected"
      );
    assert
      .dom(
        ".sidebar-more-section-content [data-list-item-name='command-center'] .sidebar-section-link-shortcut"
      )
      .exists("renders keyboard shortcut badge on Command Center button");

    const buttonRect = find(
      ".sidebar-more-section-content [data-list-item-name='command-center']"
    ).getBoundingClientRect();
    const buttonPrefixRect = find(
      ".sidebar-more-section-content [data-list-item-name='command-center'] .sidebar-section-link-prefix"
    ).getBoundingClientRect();
    const labelRect = find(
      ".sidebar-more-section-content [data-list-item-name='command-center'] .sidebar-section-link-content-text"
    ).getBoundingClientRect();
    const shortcutRect = find(
      ".sidebar-more-section-content [data-list-item-name='command-center'] .sidebar-section-link-shortcut"
    ).getBoundingClientRect();
    const linkRect = find(
      ".sidebar-more-section-content a.sidebar-section-link"
    ).getBoundingClientRect();
    const linkPrefixRect = find(
      ".sidebar-more-section-content a.sidebar-section-link .sidebar-section-link-prefix"
    ).getBoundingClientRect();
    const linkLabelRect = find(
      ".sidebar-more-section-content a.sidebar-section-link .sidebar-section-link-content-text"
    ).getBoundingClientRect();
    assert.true(
      shortcutRect.left > labelRect.right,
      "positions keyboard shortcut to the right of the label"
    );
    assert.true(
      Math.abs(buttonPrefixRect.left - linkPrefixRect.left) < 1,
      "aligns Command center icon horizontally with other More menu links"
    );
    assert.true(
      Math.abs(labelRect.left - linkLabelRect.left) < 1,
      "aligns Command center label horizontally with other More menu links"
    );
    assert.true(
      Math.abs(buttonRect.height - linkRect.height) < 1,
      "matches row height of other More menu links"
    );

    await click(
      ".sidebar-more-section-content [data-list-item-name='command-center']"
    );

    assert
      .dom(".sidebar-more-section-content")
      .doesNotExist("closes More menu when opening Command Center");
    assert
      .dom(".command-center-modal")
      .exists("opens Command Center modal from sidebar More menu");
    assert
      .dom(".command-center__input")
      .isFocused("focuses Command Center input after closing More menu");
  });

  test("shows both Command center and Customize buttons for admins in Community More menu", async function (assert) {
    updateCurrentUser({ admin: true });
    await visit("/latest");

    await click(
      ".sidebar-section[data-section-name='community'] .sidebar-more-section-trigger"
    );

    assert
      .dom(
        ".sidebar-more-section-content [data-list-item-name='command-center']"
      )
      .exists("shows Command Center button for admins");
    assert
      .dom(".sidebar-more-section-content [data-list-item-name='customize']")
      .exists("preserves Customize button for admins");

    const menuItems = findAll(
      ".sidebar-more-section-content .dropdown-menu > li"
    );
    const commandCenterIndex = menuItems.findIndex((item) =>
      item.querySelector("[data-list-item-name='command-center']")
    );
    const dividerIndex = menuItems.findIndex((item) =>
      item.querySelector(".dropdown-menu__divider")
    );
    const customizeIndex = menuItems.findIndex((item) =>
      item.querySelector("[data-list-item-name='customize']")
    );

    assert.true(
      commandCenterIndex >= 0,
      "finds Command Center in Community More menu"
    );
    assert.true(
      commandCenterIndex < dividerIndex,
      "renders Command Center above the divider"
    );
    assert.true(
      dividerIndex < customizeIndex,
      "keeps Customize below the divider"
    );
  });

  test("hides shortcut badge on Command Center sidebar button when no keyboard is detected", async function (assert) {
    const capabilities = this.owner.lookup("service:capabilities");
    sinon.stub(capabilities, "hasKeyboard").get(() => false);

    await visit("/latest");

    await click(
      ".sidebar-section[data-section-name='community'] .sidebar-more-section-trigger"
    );

    assert
      .dom(
        ".sidebar-more-section-content [data-list-item-name='command-center']"
      )
      .exists("keeps Command Center button visible without a keyboard");
    assert
      .dom(
        ".sidebar-more-section-content [data-list-item-name='command-center'] .sidebar-section-link-shortcut"
      )
      .doesNotExist("hides shortcut badge when no keyboard is detected");
    assert
      .dom(
        ".sidebar-more-section-content [data-list-item-name='command-center']"
      )
      .doesNotHaveAttribute(
        "aria-keyshortcuts",
        "omits aria-keyshortcuts when no keyboard is detected"
      );
  });

  test("discovers routes, tags, topics, and admin items, navigates, and records recent history", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    await fillIn(".command-center__input", "monkey");
    assert
      .dom('[data-group="tags"] [data-command-id="tag:monkey"]')
      .exists("loads matching tags in main flow without prefix");

    await fillIn(".command-center__input", "pm-secret");
    assert
      .dom('[data-group="tags"] [data-command-id="tag:pm-secret"]')
      .hasAttribute(
        "href",
        "/u/eviltrout/messages/tags/pm-secret",
        "routes pm_only sidebar tags to user private message tags"
      );

    await fillIn(".command-center__input", "vagrant");
    assert
      .dom('[data-group="topics"] .command-center__item')
      .exists("loads async topic search results in main flow");
    assert
      .dom(
        '[data-group="topics"] [data-command-id="topic:12170"] .command-center__item-label img.emoji[alt="rocket"]'
      )
      .exists("renders emojis inside topic search result title");
    assert
      .dom(
        '[data-group="topics"] [data-command-id="topic:12170"] .command-center__item-topic-meta span.badge-category__wrapper'
      )
      .hasText("dev", "shows topic category badge below topic title");
    assert
      .dom(
        '[data-group="topics"] [data-command-id="topic:12170"] .command-center__item-topic-meta .discourse-tags span.discourse-tag[data-tag-name="vagrant"]'
      )
      .exists("shows topic tags below topic title");
    assert
      .dom('[data-group="search"] .command-center__item')
      .exists("shows full-page search fallback option");

    await fillIn(".command-center__input", "backup logs");
    assert
      .dom(
        '[data-group="admin"] [data-command-id="admin:page:admin_backups_logs"]'
      )
      .exists("shows admin sidebar screen for admins")
      .hasAttribute("href", "/admin/backups/logs");

    await fillIn(".command-center__input", "logins");
    assert
      .dom(
        '[data-group="reports"] [data-command-id="admin:report:admin_logins"]'
      )
      .exists("shows matching report under Reports group for admin");

    await fillIn(".command-center__input", "title");
    assert
      .dom(
        '[data-group="admin_settings"] [data-command-id="admin:setting:title"]'
      )
      .exists("shows matching site setting under Site settings group")
      .hasAttribute("href", "/admin/config/about?filter=title");

    await fillIn(".command-center__input", "categories");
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

  test("surfaces contextual topic actions, notification sub-menu, and Escape dismissal", async function (assert) {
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

    const input = find(".command-center__input");
    input.dispatchEvent(
      new KeyboardEvent("keydown", {
        key: "Escape",
        isComposing: true,
        bubbles: true,
      })
    );
    input.dispatchEvent(
      new KeyboardEvent("keydown", {
        key: "Escape",
        keyCode: 229,
        bubbles: true,
      })
    );
    await settled();
    assert
      .dom(".command-center__scope-label")
      .exists("keeps active sub-menu open on Escape during IME composition");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    assert
      .dom(".command-center-modal")
      .exists("keeps real modal open when pressing Escape inside a sub-menu");
    assert
      .dom(".command-center__scope-label")
      .doesNotExist("returns from sub-menu to root palette on Escape");

    find(".command-center__input").dispatchEvent(
      new KeyboardEvent("keydown", {
        key: "Escape",
        isComposing: true,
        bubbles: true,
      })
    );
    await settled();
    assert
      .dom(".command-center-modal")
      .exists("keeps modal open on Escape during IME composition");

    await fillIn(".command-center__input", "alice");
    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    assert
      .dom(".command-center-modal")
      .doesNotExist(
        "dismisses modal on Escape even when search input has text"
      );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="topic:notifications"]');
    await click('[data-command-id="topic:notify-watching"]');
    assert
      .dom(".command-center-modal")
      .doesNotExist("closes modal after changing notification level");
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

  test("opens admin-scoped Command Center from sidebar search and mod+/", async function (assert) {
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
      .dom(".command-center-modal")
      .exists(
        "opens Command Center instead of legacy Admin Search modal via mod+/"
      );
    assert
      .dom(".admin-search-modal")
      .doesNotExist("does not open legacy Admin Search modal on mod+/");
    assert
      .dom(".command-center__scope-label")
      .hasText("Admin", "pre-scopes mod+/ Command Center to Admin");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "security");

    const groupKeys = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    assert.true(groupKeys.includes("admin"), "includes Admin group");
    assert.true(groupKeys.includes("user"), "includes Account group");
    assert.true(
      groupKeys.indexOf("admin") < groupKeys.indexOf("user"),
      "places Admin group before Account group when searching on admin routes"
    );
  });

  test("surfaces composer actions and executes popup menu options when composer is open", async function (assert) {
    await visit("/latest");
    await click("#create-topic");
    await fillIn(".d-editor-input", "Draft body");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    assert
      .dom(".command-center-modal")
      .exists("opens Command Center from open composer on mod+alt+K");

    const groupKeys = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    assert.strictEqual(
      groupKeys[0],
      "composer",
      "places Composer group first when composer is open"
    );
    assert.strictEqual(
      find('[data-group="composer"] .command-center__item')?.dataset.commandId,
      "composer:insert-link",
      "places Insert link at the top of the Composer group"
    );
    assert
      .dom(
        '[data-group="composer"] [data-command-id="composer:insert-link"] .command-center__item-shortcut'
      )
      .includesText("K", "shows K shortcut for Insert link");
    assert
      .dom(
        '[data-group="composer"] [data-command-id="composer:popup:toggle-spreadsheet"]'
      )
      .exists("shows popup menu actions in Composer group");

    await fillIn(".command-center__input", "add a link to a topic");
    assert
      .dom('[data-group="composer"] [data-command-id="composer:insert-link"]')
      .exists(
        "matches Insert link when searching for adding a link to a topic"
      );

    await click('[data-command-id="composer:insert-link"]');
    assert
      .dom(".command-center-modal")
      .doesNotExist("closes Command Center before opening link modal");
    assert
      .dom(".upsert-hyperlink-modal")
      .exists("opens Insert link modal from Command Center action");
    await click(".upsert-hyperlink-modal .btn-transparent");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", metaModifier);
    assert
      .dom(".upsert-hyperlink-modal")
      .exists("keeps mod+K opening Insert link modal in composer");
    await click(".upsert-hyperlink-modal .btn-transparent");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    await click('[data-command-id="composer:popup:toggle-spreadsheet"]');
    assert
      .dom(".command-center-modal")
      .doesNotExist("closes modal after running composer action");
    assert
      .dom(".d-editor-input")
      .hasValue(
        /\| --- \|/,
        "inserts Markdown table into composer editor via popup option"
      );
  });

  test("minimizes, resumes, toggles fullscreen, and discards composer from Command Center", async function (assert) {
    await visit("/latest");
    await click("#create-topic");
    await fillIn(".d-editor-input", "Draft body");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    assert
      .dom('[data-group="composer"] [data-command-id="composer:minimize"]')
      .exists("shows Minimize composer when composer is open");
    assert
      .dom('[data-group="composer"] [data-command-id="composer:discard"]')
      .exists("shows Discard draft when composer is open");

    await click('[data-command-id="composer:minimize"]');
    assert
      .dom(".command-center-modal")
      .doesNotExist("closes modal after minimizing composer");
    assert
      .dom("#reply-control.draft")
      .exists("minimizes composer to draft state");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    const minimizedGroups = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    assert.strictEqual(
      minimizedGroups[0],
      "composer",
      "places Composer group first when composer is minimized"
    );
    assert
      .dom('[data-group="composer"] [data-command-id="composer:resume-draft"]')
      .exists("shows Resume draft while minimized");
    assert
      .dom(
        '[data-group="composer"] [data-command-id="composer:toggle-fullscreen"]'
      )
      .exists("shows Enter fullscreen composer while minimized");
    assert
      .dom(
        '[data-group="composer"] [data-command-id="composer:save-and-close"]'
      )
      .exists("shows Save draft and close while minimized");
    assert
      .dom('[data-group="composer"] [data-command-id="composer:discard"]')
      .exists("shows Discard draft while minimized");
    assert
      .dom('[data-group="composer"] [data-command-id="composer:insert-link"]')
      .doesNotExist("hides Insert link while minimized");
    assert
      .dom('[data-group="composer"] [data-command-id="composer:minimize"]')
      .doesNotExist("hides Minimize composer while minimized");

    await click('[data-command-id="composer:toggle-fullscreen"]');
    assert
      .dom("#reply-control.fullscreen")
      .exists("opens minimized composer directly in fullscreen");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    await fillIn(".command-center__input", "exit fullscreen");
    assert
      .dom('[data-command-id="composer:toggle-fullscreen"]')
      .includesText(
        "Exit fullscreen composer",
        "shows Exit fullscreen composer label while fullscreen"
      );
    await click('[data-command-id="composer:toggle-fullscreen"]');
    assert
      .dom("#reply-control.open")
      .exists("exits fullscreen back to open state");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    await click('[data-command-id="composer:minimize"]');
    assert
      .dom("#reply-control.draft")
      .exists("minimizes composer again before resuming");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="composer:resume-draft"]');
    assert
      .dom("#reply-control.open")
      .exists("resumes minimized composer back to open state");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    await click('[data-command-id="composer:discard"]');
    assert
      .dom(".discard-draft-modal")
      .exists("opens discard confirmation modal from open composer");
    await click(".discard-draft-modal__discard-btn");
    assert
      .dom("#reply-control.open")
      .doesNotExist("closes open composer after confirming discard");
    assert
      .dom("#reply-control.draft")
      .doesNotExist("does not leave minimized composer after discard");

    await click("#create-topic");
    await fillIn(".d-editor-input", "Minimized draft");
    await triggerKeyEvent(".d-editor-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    await click('[data-command-id="composer:minimize"]');
    assert
      .dom("#reply-control.draft")
      .exists("minimizes second draft before discarding");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="composer:discard"]');
    assert
      .dom(".discard-draft-modal")
      .exists("opens discard confirmation modal from minimized composer");
    await click(".discard-draft-modal__discard-btn");
    assert
      .dom("#reply-control.draft")
      .doesNotExist("discards minimized composer after confirmation");
  });

  test("renders g* shortcut hints, prefix filtering, and topic submenus", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-command-id="nav:latest"] .command-center__item-shortcut')
      .exists("shows g l shortcut hint on Latest navigation item");

    await fillIn(".command-center__input", "> ");
    assert
      .dom('[data-command-id="action:toggle-sidebar"]')
      .exists("shows command actions in > prefix filter");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");

    await visit("/t/internationalization-localization/280");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-command-id="topic:move-to-category"]')
      .exists("shows Move topic to category submenu action on topic page");
    assert
      .dom('[data-command-id="topic:jump-to-post"]')
      .exists("shows Jump to post submenu action on topic page");

    await click('[data-command-id="topic:jump-to-post"]');
    assert
      .dom(".command-center__scope-back")
      .exists("enters Jump to post submenu");

    await fillIn(".command-center__input", "5");
    assert
      .dom('[data-command-id="topic:jump-post:5"]')
      .exists("offers parameterized jump to post #5");
  });
});

acceptance("Command Center - Anonymous", function (needs) {
  needs.settings({
    enable_command_center: true,
    login_required: false,
    allow_new_registrations: true,
    tagging_enabled: true,
  });

  let tagSearchRequests = 0;
  let userSearchRequests = 0;
  const searchRequests = [];

  needs.pretender((server, helper) => {
    server.get("/tags/filter/search", () => {
      tagSearchRequests++;
      return helper.response({ results: [] });
    });

    server.get("/u/search/users", () => {
      userSearchRequests++;
      return helper.response({ users: [], groups: [] });
    });

    server.get("/search/query", (request) => {
      searchRequests.push(request.queryParams);
      return helper.response({
        posts: [],
        topics: [],
        tags: [{ id: 9, name: "monkey", slug: "monkey" }],
        users: [
          {
            id: 42,
            username: "monkey_user",
            name: "Monkey User",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/m/8c91f0/{size}.png",
          },
        ],
        groups: [
          {
            id: 10,
            name: "monkey-team",
            full_name: "Monkey Team",
          },
        ],
        categories: [],
        grouped_search_result: {},
      });
    });
  });

  test("opens for anonymous visitors, uses exclude_topics search, and promotes sign up", async function (assert) {
    tagSearchRequests = 0;
    userSearchRequests = 0;
    searchRequests.length = 0;

    await visit("/latest");
    await triggerKeyEvent(document, "keypress", "?".charCodeAt(0));
    assert
      .dom(".keyboard-shortcuts-modal")
      .includesText(
        "Open command center",
        "shows command center shortcut in help modal for anonymous visitors"
      );
    await triggerKeyEvent(".keyboard-shortcuts-modal", "keydown", "Escape");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom(".command-center-modal")
      .exists("opens command center on mod+K when anonymous");
    assert
      .dom(".command-center__anon-cta-text")
      .hasText(
        i18n("command_center.anon_signup_cta"),
        "displays anonymous sign-up recommendation banner"
      );
    assert
      .dom('[data-command-id="action:logout"]')
      .doesNotExist("hides member-only actions from anonymous visitors");

    await fillIn(".command-center__input", "monkey");
    assert.strictEqual(
      tagSearchRequests,
      0,
      "does not hit /tags/filter/search for anonymous visitors"
    );
    assert.strictEqual(
      userSearchRequests,
      0,
      "does not hit /u/search/users for anonymous visitors"
    );
    assert.strictEqual(
      searchRequests[0]?.type_filter,
      "exclude_topics",
      "requests /search/query with type_filter=exclude_topics"
    );
    assert
      .dom('[data-group="tags"] [data-command-id="tag:monkey"]')
      .exists("renders matching tag from exclude_topics search");
    assert
      .dom('[data-group="users"] [data-command-id="user:monkey_user"]')
      .exists("renders matching user from exclude_topics search");
    assert
      .dom('[data-group="groups"] [data-command-id="group:monkey-team"]')
      .exists("renders matching group from exclude_topics search");
    assert
      .dom('[data-group="search"] [data-command-id="search:all:monkey"]')
      .exists("offers full-page search link when anonymous");

    await click(".command-center__anon-signup");
    assert
      .dom(".command-center-modal")
      .doesNotExist("closes command center when clicking Sign up");
    assert.strictEqual(
      currentURL(),
      "/signup",
      "transitions to sign-up page from anonymous CTA"
    );
  });

  test("opens from Community sidebar More menu for anonymous visitors", async function (assert) {
    await visit("/latest");

    await click(
      ".sidebar-section[data-section-name='community'] .sidebar-more-section-trigger"
    );

    assert
      .dom(".sidebar-more-section-content .dropdown-menu__divider")
      .doesNotExist("does not render divider for anonymous visitors");
    assert
      .dom(
        ".sidebar-more-section-content .dropdown-menu > li:last-child [data-list-item-name='command-center']"
      )
      .exists("renders Command Center at the end of the main More list");
    assert
      .dom(
        ".sidebar-more-section-content [data-list-item-name='command-center']"
      )
      .exists("shows Command Center button in More menu for public visitors");

    await click(
      ".sidebar-more-section-content [data-list-item-name='command-center']"
    );

    assert
      .dom(".command-center-modal")
      .exists("opens Command Center modal for anonymous visitors");
  });
});

acceptance("Command Center - Header dropdown navigation", function (needs) {
  needs.user();
  needs.settings({
    enable_command_center: true,
    navigation_menu: "header dropdown",
  });

  test("opens from Community section inside header dropdown and closes hamburger", async function (assert) {
    await visit("/latest");
    await click("#toggle-hamburger-menu");

    assert
      .dom(".sidebar-hamburger-dropdown [data-list-item-name='command-center']")
      .exists("renders Command Center button inside header dropdown");
    assert
      .dom(
        ".sidebar-hamburger-dropdown [data-list-item-name='command-center'] .sidebar-section-link-shortcut"
      )
      .exists("renders keyboard shortcut badge in header dropdown");

    await click(
      ".sidebar-hamburger-dropdown [data-list-item-name='command-center']"
    );

    assert
      .dom(".sidebar-hamburger-dropdown")
      .doesNotExist("closes header dropdown menu");
    assert
      .dom(".command-center-modal")
      .exists("opens Command Center modal from header dropdown");
    assert
      .dom(".command-center__input")
      .isFocused("focuses Command Center input from header dropdown");
  });
});

acceptance("Command Center - Anonymous (login required)", function (needs) {
  needs.settings({
    enable_command_center: true,
    login_required: true,
  });

  test("does not open on shortcut or show in help modal when login_required is enabled", async function (assert) {
    await visit("/");
    assert
      .dom("[data-list-item-name='command-center']")
      .doesNotExist("does not render Command Center sidebar button");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom(".command-center-modal")
      .doesNotExist("keeps command center closed on mod+K");

    await triggerKeyEvent(document, "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    assert
      .dom(".command-center-modal")
      .doesNotExist("keeps command center closed on mod+alt+K");

    await triggerKeyEvent(document, "keypress", "?".charCodeAt(0));
    assert
      .dom(".keyboard-shortcuts-modal")
      .exists("opens keyboard shortcuts help modal");
    assert
      .dom(".keyboard-shortcuts-modal")
      .doesNotContainText(
        "Open command center",
        "hides command center shortcut when login_required is true"
      );
  });
});
