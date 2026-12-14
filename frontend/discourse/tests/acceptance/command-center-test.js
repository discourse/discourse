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
import { cloneJSON } from "discourse/lib/object";
import searchFixtures from "discourse/tests/fixtures/search-fixtures";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Command Center - Disabled", function (needs) {
  needs.user();
  needs.settings({
    enable_command_center: false,
    allow_uncategorized_topics: true,
  });

  test("does not open on shortcut when upcoming change is disabled", async function (assert) {
    await visit("/latest");
    assert
      .dom(".command-center-toggle")
      .doesNotExist("header trigger is hidden");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom(".command-center-modal")
      .doesNotExist("command center stays closed when disabled");

    await click("#create-topic");
    await triggerKeyEvent(".d-editor-input", "keydown", "K", metaModifier);
    assert
      .dom(".upsert-hyperlink-modal")
      .exists("preserves mod+K for insert link modal when disabled");
    await click(".upsert-hyperlink-modal .btn-transparent");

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

    const linkShortcutRow = findAll(
      ".shortcut-category-composing tbody tr"
    ).find((row) => row.textContent.includes("Insert link"));
    assert
      .dom(linkShortcutRow?.querySelector(".shortcut-key"))
      .includesText(
        "K",
        "keeps K shortcut for composer Insert link when disabled"
      );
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

    assert
      .dom("#welcome-banner-search-input")
      .exists("non-composer input is visible");

    await triggerKeyEvent(
      "#welcome-banner-search-input",
      "keydown",
      "K",
      metaModifier
    );
    assert
      .dom(".command-center-modal")
      .doesNotExist("does not hijack plain mod+K inside non-composer input");

    await triggerKeyEvent("#welcome-banner-search-input", "keydown", "K", {
      ...metaModifier,
      altKey: true,
    });
    assert
      .dom(".command-center-modal")
      .exists(
        "opens command center inside non-composer input when Alt is held"
      );

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    await triggerKeyEvent(document, "keypress", "?".charCodeAt(0));
    assert
      .dom(".keyboard-shortcuts-modal")
      .includesText(
        "Open command center",
        "lists command center in keyboard shortcuts help modal"
      );

    const linkShortcutRow = findAll(
      ".shortcut-category-composing tbody tr"
    ).find((row) => row.textContent.includes("Insert link"));
    assert
      .dom(linkShortcutRow?.querySelector(".shortcut-key"))
      .includesText("L", "updates composer Insert link shortcut to L in help");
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

  test("opens admin-scoped Command Center from sidebar search while preserving Cmd+/ admin search", async function (assert) {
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

    await triggerKeyEvent(".admin-search-modal", "keydown", "Escape");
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

  test("surfaces composer actions and takes over Cmd/Ctrl+K while moving insert link to Cmd/Ctrl+L", async function (assert) {
    await visit("/latest");
    await click("#create-topic");
    await fillIn(".d-editor-input", "Draft body");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", metaModifier);
    assert
      .dom(".command-center-modal")
      .exists("opens Command Center from open composer on plain mod+K");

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
      .includesText("L", "shows updated L shortcut for Insert link");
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

    await triggerKeyEvent(".d-editor-input", "keydown", "L", metaModifier);
    assert
      .dom(".upsert-hyperlink-modal")
      .exists("opens Insert link modal in composer via mod+L");
    await click(".upsert-hyperlink-modal .btn-transparent");

    await triggerKeyEvent(".d-editor-input", "keydown", "K", metaModifier);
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
