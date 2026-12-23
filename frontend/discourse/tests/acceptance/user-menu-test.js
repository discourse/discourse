/* eslint-disable qunit/no-conditional-assertions */
import { later } from "@ember/runloop";
import {
  click,
  currentRouteName,
  currentURL,
  findAll,
  triggerEvent,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import { Promise } from "rsvp";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { setPrefix } from "discourse/lib/get-url";
import { cloneJSON } from "discourse/lib/object";
import { withPluginApi } from "discourse/lib/plugin-api";
import { NOTIFICATION_TYPES } from "discourse/tests/fixtures/concerns/notification-types";
import TopicFixtures from "discourse/tests/fixtures/topic";
import UserMenuFixtures from "discourse/tests/fixtures/user-menu";
import {
  acceptance,
  loggedInUser,
  publishToMessageBus,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

acceptance("User menu", function (needs) {
  needs.user({
    unread_high_priority_notifications: 73,
    trust_level: 3,
    can_post_anonymously: true,
    grouped_unread_notifications: {
      [NOTIFICATION_TYPES.replied]: 2,
    },
  });

  needs.settings({
    enable_user_menu_mentions_tab: true,
    allow_anonymous_mode: true,
  });

  let requestHeaders = {};

  needs.pretender((server, helper) => {
    server.get("/t/1234.json", (request) => {
      const json = cloneJSON(TopicFixtures["/t/130.json"]);
      json.id = 1234;
      json.post_stream.posts.forEach((post) => {
        post.topic_id = 1234;
      });
      requestHeaders = request.requestHeaders;
      return helper.response(json);
    });
  });

  needs.hooks.afterEach(() => {
    requestHeaders = {};
  });

  test("plugin-owned notifications reveals no unrelated core filters", async function (assert) {
    updateCurrentUser({
      available_notification_types: [NOTIFICATION_TYPES.chat_mention],
    });
    withPluginApi((api) => {
      api.registerUserMenuTab((UserMenuTab) => {
        return class extends UserMenuTab {
          id = "plugin-notifications";
          icon = "comment";
          panelComponent = DButton;
          notificationTypes = ["chat_mention"];

          get title() {
            return "Plugin notifications";
          }
        };
      });
    });
    await visit("/");
    await click(".d-header-icons .current-user button");

    assert
      .dom("#user-menu-button-plugin-notifications")
      .exists("plugin visibility rules remain unchanged");
    assert
      .dom("#user-menu-button-other-notifications")
      .doesNotExist("an empty core filter remains hidden");
  });

  test("new notification filters appear on the next menu opening", async function (assert) {
    updateCurrentUser({ available_notification_types: [] });
    await visit("/");
    await click(".d-header-icons .current-user button");
    assert
      .dom("#user-menu-button-likes")
      .doesNotExist("a new user has no Likes tab");

    await publishToMessageBus(`/notification/${loggedInUser().id}`, {
      available_notification_types: [NOTIFICATION_TYPES.liked],
      grouped_unread_notifications: { [NOTIFICATION_TYPES.liked]: 1 },
    });
    assert
      .dom("#user-menu-button-likes")
      .doesNotExist("the open menu does not rearrange itself");

    await click(".d-header-icons .current-user button");
    await click(".d-header-icons .current-user button");
    assert
      .dom("#user-menu-button-likes")
      .exists("the first like reveals the tab on reopening");
    assert
      .dom("#user-menu-button-likes .badge-notification")
      .hasText("1", "the new tab shows its unread count");

    const tabIds = findAll(".user-menu-tab").map((tab) => tab.id);
    await publishToMessageBus(`/notification/${loggedInUser().id}`, {
      available_notification_types: [NOTIFICATION_TYPES.liked],
      grouped_unread_notifications: { [NOTIFICATION_TYPES.liked]: 2 },
    });
    assert
      .dom("#user-menu-button-likes .badge-notification")
      .hasText(
        "2",
        "an already-visible tab updates its badge without reopening"
      );
    assert
      .dom("#user-menu-button-all-notifications")
      .isFocused("a badge update preserves keyboard focus");
    assert.deepEqual(
      findAll(".user-menu-tab").map((tab) => tab.id),
      tabIds,
      "badge updates preserve tab order"
    );

    await publishToMessageBus(`/notification/${loggedInUser().id}`, {
      available_notification_types: [NOTIFICATION_TYPES.liked],
      grouped_unread_notifications: {},
    });
    assert
      .dom("#user-menu-button-likes .badge-notification")
      .doesNotExist("the unread badge clears while the menu is still open");
    await click(".d-header-icons .current-user button");
    await click(".d-header-icons .current-user button");
    assert
      .dom("#user-menu-button-likes")
      .exists("reading all likes does not hide the revealed tab");
    assert
      .dom("#user-menu-button-likes .badge-notification")
      .doesNotExist("the badge clears independently of visibility");

    await publishToMessageBus(`/notification/${loggedInUser().id}`, {
      available_notification_types: [],
      grouped_unread_notifications: {},
    });
    assert
      .dom("#user-menu-button-likes")
      .exists("deletion does not move open tabs");
    await click(".d-header-icons .current-user button");
    await click(".d-header-icons .current-user button");
    assert
      .dom("#user-menu-button-likes")
      .doesNotExist("deleting the last like hides its filter on reopening");
  });

  test("notifications panel has a11y attributes", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");

    assert
      .dom("#quick-access-all-notifications ul")
      .hasAria("labelledby", "user-menu-button-all-notifications");
  });

  test("replies notifications panel has a11y attributes", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-replies");

    assert
      .dom("#quick-access-replies ul")
      .hasAria("labelledby", "user-menu-button-replies");
  });

  test("profile panel has a11y attributes", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-profile");

    assert
      .dom("#quick-access-profile ul")
      .hasAria("labelledby", "user-menu-button-profile");
  });

  test("clicking on an unread notification", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");

    assert
      .dom("#user-menu-button-replies .badge-notification")
      .hasText("2", "badge shows the right count");

    await click(".user-menu ul li.replied a");

    assert.strictEqual(
      requestHeaders["Discourse-Clear-Notifications"],
      123, // id is from the fixtures in fixtures/notification-fixtures.js
      "the Discourse-Clear-Notifications request header is set to the notification id in the next ajax request"
    );

    await click(".d-header-icons .current-user button");
    assert
      .dom("#user-menu-button-replies .badge-notification")
      .hasText("1", "badge shows count reduced by one");
  });

  test("clicking on user menu items", async function (assert) {
    updateCurrentUser({ reviewable_count: 1 });

    await visit("/");
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-review-queue");

    assert
      .dom("#user-menu-button-review-queue .badge-notification")
      .hasText(
        "8",
        "updates user's reviewable count based on request's response"
      );

    await click("#quick-access-review-queue li.reviewable.pending a");

    assert.strictEqual(
      currentURL(),
      "/review/17",
      "clicking on an item results in navigation to the item's page"
    );
    assert
      .dom(".user-menu")
      .doesNotExist("clicking on an item closes the menu after navigating");

    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-review-queue");
    await click("#quick-access-review-queue li.reviewable.pending a");

    assert.strictEqual(
      currentURL(),
      "/review/17",
      "clicking on the same item again keeps on the same page"
    );
    assert
      .dom(".user-menu")
      .doesNotExist("clicking on the same item again closes the menu");
  });

  test("tabs have title attributes", async function (assert) {
    updateCurrentUser({ reviewable_count: 1 });
    withPluginApi((api) => {
      api.registerUserMenuTab((UserMenuTab) => {
        return class extends UserMenuTab {
          get id() {
            return "tiny-tab-1";
          }

          get count() {
            return this.currentUser.get("unread_high_priority_notifications");
          }

          get icon() {
            return "wrench";
          }

          get panelComponent() {
            return DButton;
          }

          get title() {
            return `Custom title: ${this.count}`;
          }
        };
      });
    });

    const expectedTitles = {
      "user-menu-button-all-notifications": i18n(
        "user_menu.tabs.all_notifications"
      ),
      "user-menu-button-replies": i18n("user_menu.tabs.replies_with_unread", {
        count: 2,
      }),
      "user-menu-button-mentions": i18n("user_menu.tabs.mentions"),
      "user-menu-button-likes": i18n("user_menu.tabs.likes"),
      "user-menu-button-messages": i18n("user_menu.tabs.messages"),
      "user-menu-button-bookmarks": i18n("user_menu.tabs.bookmarks"),
      "user-menu-button-tiny-tab-1": "Custom title: 73",
      "user-menu-button-review-queue": i18n(
        "user_menu.tabs.review_queue_with_unread",
        { count: 1 }
      ),
      "user-menu-button-other-notifications": i18n(
        "user_menu.tabs.other_notifications"
      ),
      "user-menu-button-profile": i18n("user_menu.tabs.profile"),
    };
    await visit("/");
    await click(".d-header-icons .current-user button");
    for (const [key, title] of Object.entries(expectedTitles)) {
      assert
        .dom(`#${key}`)
        .hasAttribute("title", title, `${key} tab has the right title`);
    }

    await publishToMessageBus(`/notification/${loggedInUser().id}`, {
      unread_high_priority_notifications: 22,
    });
    assert
      .dom("#user-menu-button-tiny-tab-1")
      .hasAttribute(
        "title",
        "Custom title: 22",
        "tabs titles can update dynamically"
      );
  });

  test("tabs added via the plugin API", async function (assert) {
    updateCurrentUser({ reviewable_count: 1 });
    withPluginApi((api) => {
      api.registerUserMenuTab((UserMenuTab) => {
        return class extends UserMenuTab {
          get id() {
            return "custom-tab-1";
          }

          get count() {
            return this.currentUser.get("unread_high_priority_notifications");
          }

          get icon() {
            return "wrench";
          }

          get panelComponent() {
            return DButton;
          }
        };
      });

      api.registerUserMenuTab((UserMenuTab) => {
        return class extends UserMenuTab {
          get id() {
            return "custom-tab-2";
          }

          get count() {
            return 29;
          }

          get icon() {
            return "plus";
          }

          get panelComponent() {
            return DButton;
          }
        };
      });
    });
    const expectedTabOrder = {
      "user-menu-button-all-notifications": "0",
      "user-menu-button-replies": "1",
      "user-menu-button-mentions": "2",
      "user-menu-button-likes": "3",
      "user-menu-button-messages": "4",
      "user-menu-button-bookmarks": "5",
      "user-menu-button-custom-tab-1": "6",
      "user-menu-button-custom-tab-2": "7",
      "user-menu-button-review-queue": "8",
      "user-menu-button-other-notifications": "9",
    };

    await visit("/");
    await click(".d-header-icons .current-user button");

    assert
      .dom("#user-menu-button-custom-tab-1")
      .exists("first custom tab is rendered");
    assert
      .dom("#user-menu-button-custom-tab-2")
      .exists("second custom tab is rendered");

    const tabs = findAll(".tabs-list.top-tabs .btn");

    assert.deepEqual(
      tabs.reduce((acc, tab) => {
        acc[tab.id] = tab.dataset.tabNumber;
        return acc;
      }, {}),
      expectedTabOrder,
      "data-tab-number of the tabs has no gaps when custom tabs are added and the tabs are in the right order"
    );
    assert
      .dom(".tabs-list.bottom-tabs .btn")
      .hasAttribute(
        "data-tab-number",
        "10",
        "bottom tab has the correct data-tab-number"
      );

    assert
      .dom("#user-menu-button-custom-tab-1 .badge-notification")
      .hasText("73", "bubble shows the right count");

    assert
      .dom("#user-menu-button-custom-tab-2 .badge-notification")
      .hasText("29", "bubble shows the right count");

    await publishToMessageBus(`/notification/${loggedInUser().id}`, {
      unread_high_priority_notifications: 18,
    });

    assert
      .dom("#user-menu-button-custom-tab-1 .badge-notification")
      .hasText(
        "18",
        "displayed bubble count updates when the value is changed"
      );

    await click("#user-menu-button-custom-tab-1");

    assert
      .dom("#user-menu-button-custom-tab-1.active")
      .exists("custom tabs can be clicked on and become active");

    assert
      .dom("#quick-access-custom-tab-1 button.btn")
      .exists("the tab's content is now displayed in the panel");
  });

  test("notifications tab applies model transformations registered by plugins", async function (assert) {
    withPluginApi((api) => {
      api.registerModelTransformer("notification", (notifications) => {
        notifications.forEach((notification, index) => {
          if (notification.fancy_title) {
            notification.fancy_title = `pluginNotificationTransformer ${index} ${notification.fancy_title}`;
          }
        });
      });
    });

    await visit("/");
    await click(".d-header-icons .current-user button");

    const notifications = findAll(
      "#quick-access-all-notifications ul li.notification"
    );
    assert
      .dom(notifications[0])
      .hasText("velesin pluginNotificationTransformer 0 edited topic 443");
    assert
      .dom(notifications[1])
      .hasText("velesin pluginNotificationTransformer 1 some title");
  });

  test("bookmarks tab applies model transformations registered by plugins", async function (assert) {
    withPluginApi((api) => {
      api.registerModelTransformer("bookmark", (bookmarks) => {
        bookmarks.forEach((bookmark) => {
          if (bookmark.fancy_title) {
            bookmark.fancy_title = `pluginBookmarkTransformer ${bookmark.fancy_title}`;
          }
        });
      });
    });

    await visit("/");
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-bookmarks");

    assert
      .dom("#quick-access-bookmarks ul li.bookmark")
      .hasText("osama pluginBookmarkTransformer Test poll topic hello world");
  });

  test("messages tab applies model transformations registered by plugins", async function (assert) {
    withPluginApi((api) => {
      api.registerModelTransformer("topic", (topics) => {
        topics.forEach((topic) => {
          topic.fancy_title = `pluginTransformer#1 ${topic.fancy_title}`;
        });
      });
      api.registerModelTransformer("topic", async (topics) => {
        // sleep 1 ms
        await new Promise((resolve) => later(resolve, 1));
        topics.forEach((topic) => {
          topic.fancy_title = `pluginTransformer#2 ${topic.fancy_title}`;
        });
      });
    });

    await visit("/");
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-messages");

    assert
      .dom("#quick-access-messages ul li.message")
      .hasText(
        "mixtape pluginTransformer#2 pluginTransformer#1 BUG: Can not render emoji properly"
      );
  });

  test("the profile tab", async function (assert) {
    const clickOutside = () => triggerEvent("header.d-header", "pointerdown");

    updateCurrentUser({ draft_count: 13 });
    await visit("/");
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-profile");

    assert
      .dom("#quick-access-profile ul li.summary a")
      .hasAttribute(
        "href",
        /\/u\/eviltrout\/summary$/,
        "has a link to the summary page of the user"
      );
    assert
      .dom("#quick-access-profile ul li.summary a")
      .hasText(i18n("user.summary.title"), "summary link has the right label");
    assert
      .dom("#quick-access-profile ul li.summary a .d-icon-user")
      .exists("summary link has the right icon");

    assert
      .dom("#quick-access-profile ul li.activity a")
      .hasAttribute(
        "href",
        /\/u\/eviltrout\/activity$/,
        "has a link to the activity page of the user"
      );
    assert
      .dom("#quick-access-profile ul li.activity a")
      .hasText(
        i18n("user.activity_stream"),
        "activity link has the right label"
      );
    assert
      .dom("#quick-access-profile ul li.activity a .d-icon-bars-staggered")
      .exists("activity link has the right icon");

    assert
      .dom("#quick-access-profile ul li.invites a")
      .hasAttribute(
        "href",
        /\/u\/eviltrout\/invited$/,
        "has a link to the invites page of the user"
      );
    assert
      .dom("#quick-access-profile ul li.invites a")
      .hasText(i18n("user.invited.title"), "invites link has the right label");
    assert
      .dom("#quick-access-profile ul li.invites a .d-icon-user-plus")
      .exists("invites link has the right icon");

    await clickOutside();
    updateCurrentUser({ can_invite_to_forum: false });
    await click(".d-header-icons .current-user button");

    await click("#user-menu-button-profile");

    assert
      .dom("#quick-access-profile ul li.invites")
      .doesNotExist("invites link not shown when the user can't invite");

    assert
      .dom("#quick-access-profile ul li.drafts a")
      .hasAttribute(
        "href",
        /\/u\/eviltrout\/activity\/drafts$/,
        "has a link to the drafts page of the user"
      );
    assert
      .dom("#quick-access-profile ul li.drafts a")
      .hasText(
        i18n("drafts.label_with_count", { count: 13 }),
        "drafts link has the right label with count of the user's drafts"
      );
    assert
      .dom("#quick-access-profile ul li.drafts a .d-icon-pencil")
      .exists("drafts link has the right icon");

    assert
      .dom("#quick-access-profile ul li.preferences a")
      .hasAttribute(
        "href",
        /\/u\/eviltrout\/preferences$/,
        "has a link to the preferences page of the user"
      );
    assert
      .dom("#quick-access-profile ul li.preferences a")
      .hasText(
        i18n("user.preferences.title"),
        "preferences link has the right label"
      );
    assert
      .dom("#quick-access-profile ul li.preferences a .d-icon-gear")
      .exists("preferences link has the right icon");

    assert
      .dom("#quick-access-profile ul li.do-not-disturb .btn")
      .hasText(
        i18n("pause_notifications.label"),
        "Do Not Disturb button has the right label"
      );
    assert
      .dom("#quick-access-profile ul li.do-not-disturb .btn .d-icon-toggle-off")
      .exists("Do Not Disturb button has the right icon");

    await clickOutside();
    const date = new Date();
    date.setHours(date.getHours() + 2);
    updateCurrentUser({ do_not_disturb_until: date.toISOString() });
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-profile");

    assert
      .dom("#quick-access-profile ul li.do-not-disturb .btn")
      .hasText(
        `${i18n("pause_notifications.label")} 2h`,
        "Do Not Disturb button has the right label when Do Not Disturb is enabled"
      );
    assert
      .dom("#quick-access-profile ul li.do-not-disturb .btn .d-icon-toggle-on")
      .exists(
        "Do Not Disturb button has the right icon when Do Not Disturb is enabled"
      );

    assert
      .dom("#quick-access-profile ul li.enable-anonymous .btn")
      .exists("toggle anon button is shown");
    assert
      .dom("#quick-access-profile ul li.enable-anonymous .btn")
      .hasText(
        i18n("switch_to_anon"),
        "toggle anonymous button has the right label when the user isn't anonymous"
      );
    assert
      .dom(
        "#quick-access-profile ul li.enable-anonymous .btn .d-icon-user-secret"
      )
      .exists(
        "toggle anonymous button has the right icon when the user isn't anonymous"
      );

    await clickOutside();
    updateCurrentUser({ is_anonymous: true });
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-profile");

    assert
      .dom("#quick-access-profile ul li.disable-anonymous .btn")
      .hasText(
        i18n("switch_from_anon"),
        "toggle anonymous button has the right label when the user is anonymous"
      );
    assert
      .dom("#quick-access-profile ul li.disable-anonymous .btn .d-icon-ban")
      .exists(
        "toggle anonymous button has the right icon when the user is anonymous"
      );

    await clickOutside();
    updateCurrentUser({
      is_anonymous: false,
      can_post_anonymously: false,
      trust_level: 2,
      visibleGroups: [
        AUTO_GROUPS.trust_level_0,
        AUTO_GROUPS.trust_level_1,
        AUTO_GROUPS.trust_level_2,
      ],
    });
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-profile");

    assert
      .dom("#quick-access-profile ul li.enable-anonymous")
      .doesNotExist(
        "toggle anon button isn't shown when the user can't use it"
      );
    assert
      .dom("#quick-access-profile ul li.disable-anonymous")
      .doesNotExist(
        "toggle anon button isn't shown when the user can't use it"
      );

    await clickOutside();
    updateCurrentUser({
      is_anonymous: true,
      trust_level: 2,
      can_post_anonymously: true,
      visibleGroups: [
        AUTO_GROUPS.trust_level_0,
        AUTO_GROUPS.trust_level_1,
        AUTO_GROUPS.trust_level_2,
      ],
    });
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-profile");

    assert
      .dom("#quick-access-profile ul li.disable-anonymous")
      .exists("toggle anon button is always shown if the user is anonymous");

    await clickOutside();
    updateCurrentUser({
      is_anonymous: true,
      can_post_anonymously: true,
      trust_level: 4,
      visibleGroups: [
        AUTO_GROUPS.trust_level_0,
        AUTO_GROUPS.trust_level_1,
        AUTO_GROUPS.trust_level_2,
        AUTO_GROUPS.trust_level_3,
        AUTO_GROUPS.trust_level_4,
      ],
    });
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-profile");

    assert
      .dom("#quick-access-profile ul li.enable-anonymous")
      .doesNotExist(
        "toggle anon button is not shown if the allow_anonymous_mode setting is false"
      );

    await clickOutside();
    updateCurrentUser({
      is_anonymous: false,
      can_post_anonymously: false,
      trust_level: 2,
      visibleGroups: [
        AUTO_GROUPS.trust_level_0,
        AUTO_GROUPS.trust_level_1,
        AUTO_GROUPS.trust_level_2,
      ],
    });
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-profile");

    assert
      .dom("#quick-access-profile ul li.enable-anonymous")
      .doesNotExist(
        "toggle anon button is not shown if the user is not allowed to post anonymously"
      );

    assert
      .dom("#quick-access-profile ul li.logout .btn")
      .hasText(i18n("user.log_out"), "logout button has the right label");
    assert
      .dom("#quick-access-profile ul li.logout .btn .d-icon-right-from-bracket")
      .exists("logout button has the right icon");
  });

  test("Extra items added to profile tab via plugin API are rendered properly", async function (assert) {
    withPluginApi((api) => {
      api.addQuickAccessProfileItem({
        className: "test-1-item",
        icon: "wrench",
        content: "test 1",
        href: "/test_1_path",
      });

      api.addQuickAccessProfileItem({
        className: "test-2-item",
        content: "test 2",
        href: "https://example.com/billing",
      });
    });

    await visit("/");
    await click(".d-header-icons .current-user button");
    setPrefix("/forum");
    await click("#user-menu-button-profile");

    assert
      .dom("#quick-access-profile ul li.test-1-item .d-icon-wrench")
      .exists("The first item's icon is rendered");
    assert
      .dom("#quick-access-profile ul li.test-1-item a")
      .hasAttribute(
        "href",
        "/forum/test_1_path",
        "The first item's link is present with correct href"
      );

    assert
      .dom("#quick-access-profile ul li.test-2-item .d-icon")
      .doesNotExist("The second item doesn't have an icon");
    assert
      .dom("#quick-access-profile ul li.test-2-item a")
      .hasAttribute(
        "href",
        "https://example.com/billing",
        "The second item's link is present with correct href"
      );
  });

  test("the active tab can be clicked again to navigate to a page", async function (assert) {
    updateCurrentUser({ reviewable_count: 1 });
    withPluginApi((api) => {
      api.registerUserMenuTab((UserMenuTab) => {
        return class extends UserMenuTab {
          get id() {
            return "custom-tab-1";
          }

          get icon() {
            return "wrench";
          }

          get panelComponent() {
            return DButton;
          }

          get linkWhenActive() {
            return "/u/eviltrout/preferences";
          }
        };
      });

      api.registerUserMenuTab((UserMenuTab) => {
        return class extends UserMenuTab {
          get id() {
            return "custom-tab-2";
          }

          get icon() {
            return "plus";
          }

          get panelComponent() {
            return DButton;
          }
        };
      });
    });
    await visit("/");
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-all-notifications");
    assert.strictEqual(
      currentURL(),
      "/u/eviltrout/notifications",
      "clicking on active tab navigates to the page it links to"
    );
    assert
      .dom(".user-menu")
      .doesNotExist("user menu is closed after navigating");

    const tabs = [
      ["#user-menu-button-custom-tab-1", "/u/eviltrout/preferences/account"],
      ["#user-menu-button-replies", "/u/eviltrout/notifications/responses"],
      ["#user-menu-button-mentions", "/u/eviltrout/notifications/mentions"],
      ["#user-menu-button-messages", "/u/eviltrout/messages"],
      ["#user-menu-button-bookmarks", "/u/eviltrout/activity/bookmarks"],
      ["#user-menu-button-likes", "/u/eviltrout/notifications/likes-received"],
      ["#user-menu-button-custom-tab-2", null],
      ["#user-menu-button-review-queue", "/review"],
      ["#user-menu-button-profile", "/u/eviltrout/summary"],
    ];
    for (const [id, expectedLink] of tabs) {
      await click(".d-header-icons .current-user button");
      await click(id);
      await click(id);
      if (expectedLink) {
        assert.strictEqual(
          currentURL(),
          expectedLink,
          `clicking on the ${id} tab navigates to ${expectedLink}`
        );
        assert
          .dom(".user-menu")
          .doesNotExist("user menu is closed after navigating");
      } else {
        assert
          .dom(".user-menu")
          .exists("user menu remains open if tab doesn't link to anywhere");
      }
      await click("#site-logo");
    }
  });

  test("tabs have hrefs and can be opened in new window/tab", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");

    assert
      .dom("#user-menu-button-replies")
      .hasAttribute("href", "/u/eviltrout/notifications/responses");

    // Add a top-level click listener to stub attempts to open a new window/tab
    const newWindowOpenedAssertion = assert.async();
    const interceptor = (event) => {
      event.preventDefault();

      newWindowOpenedAssertion();
      const target = event.target;
      assert.strictEqual(target.tagName, "A");
      assert.true(target.href.endsWith("/u/eviltrout/notifications/responses"));
    };

    window.addEventListener("click", interceptor);

    try {
      await click("#user-menu-button-replies", { shiftKey: true });
    } finally {
      window.removeEventListener("click", interceptor);
    }
  });

  test("tabs without hrefs can be visited with the keyboard", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");

    await triggerKeyEvent(
      "#user-menu-button-other-notifications",
      "keydown",
      "Enter"
    );

    assert
      .dom("#quick-access-other-notifications")
      .exists(
        "the other notifications panel can display using keyboard navigation"
      );
  });

  test("closes the menu when navigating away", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-profile");
    await click(".quick-access-panel .preferences a");

    assert.dom(".user-menu").doesNotExist();
    assert.strictEqual(currentRouteName(), "preferences.account");
  });
});

acceptance("User menu - Dismiss button", function (needs) {
  needs.user({
    unread_high_priority_notifications: 10,
    grouped_unread_notifications: {
      [NOTIFICATION_TYPES.bookmark_reminder]: 103,
      [NOTIFICATION_TYPES.private_message]: 89,
      [NOTIFICATION_TYPES.votes_released]: 1,
      [NOTIFICATION_TYPES.code_review_commit_approved]: 3,
    },
  });

  let markRead = false;
  let markReadRequestBody;

  needs.pretender((server, helper) => {
    server.put("/notifications/mark-read", (request) => {
      markReadRequestBody = request.requestBody;
      markRead = true;
      return helper.response({ success: true });
    });

    server.get("/u/eviltrout/user-menu-bookmarks", () => {
      if (markRead) {
        const copy = cloneJSON(
          UserMenuFixtures["/u/:username/user-menu-bookmarks"]
        );
        copy.notifications = [];
        return helper.response(copy);
      } else {
        return helper.response(
          UserMenuFixtures["/u/:username/user-menu-bookmarks"]
        );
      }
    });

    server.get("/u/eviltrout/user-menu-private-messages", () => {
      if (markRead) {
        const copy = cloneJSON(
          UserMenuFixtures["/u/:username/user-menu-private-messages"]
        );
        copy.unread_notifications = [];
        return helper.response(copy);
      } else {
        return helper.response(
          UserMenuFixtures["/u/:username/user-menu-private-messages"]
        );
      }
    });
  });

  needs.hooks.afterEach(() => {
    markRead = false;
    markReadRequestBody = null;
  });

  test("shows confirmation modal for the all-notifications list", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");

    await click(".user-menu .notifications-dismiss");
    assert
      .dom(".dismiss-notification-confirmation .d-modal__body")
      .hasText(
        i18n("notifications.dismiss_confirmation.body.default", { count: 10 }),
        "confirmation modal is shown when there are unread high pri notifications"
      );

    await click(".d-modal__footer .btn-default"); // click cancel on the dismiss modal
    assert.false(markRead, "mark-read request isn't sent");

    await click(".user-menu .notifications-dismiss");
    await click(".d-modal__footer .btn-primary"); // click confirm on the dismiss modal
    assert.true(markRead, "mark-read request is sent");
  });

  test("shows confirmation modal for the bookmarks list", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");

    assert
      .dom("#user-menu-button-bookmarks .badge-notification")
      .hasText("99+", "bookmarks tab has bubble with count");
    assert
      .dom("#user-menu-button-bookmarks")
      .hasAttribute("title", "Bookmarks (99+)");

    await click("#user-menu-button-bookmarks");
    assert
      .dom("#quick-access-bookmarks ul li.notification")
      .exists("bookmark reminder notifications are visible");
    assert
      .dom("#quick-access-bookmarks ul li.bookmark")
      .exists("bookmarks are visible");

    await click(".user-menu .notifications-dismiss");

    assert.dom(".dismiss-notification-confirmation .d-modal__body").hasText(
      i18n("notifications.dismiss_confirmation.body.bookmarks_capped", {
        count: "99+",
      }),
      "confirmation modal is shown when there are unread bookmark reminder notifications"
    );
    assert.false(markRead, "mark-read request isn't sent");

    await click(".d-modal__footer .btn-primary"); // confirm dismiss on the dismiss modal

    assert
      .dom("#quick-access-bookmarks ul li.notification")
      .doesNotExist("bookmark reminder notifications are gone");
    assert
      .dom("#quick-access-bookmarks ul li.bookmark")
      .exists("bookmarks are still visible");
    assert
      .dom("#user-menu-button-bookmarks .badge-notification")
      .doesNotExist("bookmarks tab no longer has bubble");
    assert.true(markRead, "mark-read request is sent");
    assert.strictEqual(
      markReadRequestBody,
      "dismiss_types=bookmark_reminder",
      "mark-read request specifies bookmark_reminder types"
    );
    assert.dom(".user-menu .notifications-dismiss").doesNotExist();
  });

  test("shows confirmation modal for the messages list", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");

    assert
      .dom("#user-menu-button-messages .badge-notification")
      .hasText("89", "messages tab has bubble with count");

    await click("#user-menu-button-messages");
    assert
      .dom("#quick-access-messages ul li.notification")
      .exists("messages notifications are visible");
    assert
      .dom("#quick-access-messages ul li.message")
      .exists("messages are visible");

    await click(".user-menu .notifications-dismiss");

    assert.dom(".dismiss-notification-confirmation .d-modal__body").hasText(
      i18n("notifications.dismiss_confirmation.body.messages", {
        count: 89,
      }),
      "confirmation modal is shown when there are unread messages notifications"
    );
    assert.false(markRead, "mark-read request isn't sent");

    await click(".d-modal__footer .btn-primary"); // confirm dismiss on the dismiss modal

    assert
      .dom("#quick-access-messages ul li.notification")
      .doesNotExist("messages notifications are gone");
    assert
      .dom("#quick-access-messages ul li.message")
      .exists("messages are still visible");
    assert
      .dom("#user-menu-button-messages .badge-notification")
      .doesNotExist("messages tab no longer has bubble");
    assert.true(markRead, "mark-read request is sent");
    assert.strictEqual(
      markReadRequestBody,
      "dismiss_types=private_message%2Cgroup_message_summary",
      "mark-read request specifies private_message types"
    );
    assert.dom(".user-menu .notifications-dismiss").doesNotExist();
  });

  test("doesn't show confirmation modal for the likes notifications list", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");

    await click("#user-menu-button-likes");
    await click(".user-menu .notifications-dismiss");
    assert.true(
      markRead,
      "mark-read request is sent without a confirmation modal"
    );
  });

  test("doesn't show confirmation modal for the other notifications list", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");

    await click("#user-menu-button-other-notifications");
    assert
      .dom("#user-menu-button-other-notifications .badge-notification")
      .hasText("4", "badge shows the right count");

    await click(".user-menu .notifications-dismiss");

    assert
      .dom("#user-menu-button-other-notifications .badge-notification")
      .doesNotExist();
    assert.true(
      markRead,
      "mark-read request is sent without a confirmation modal"
    );
  });
});

acceptance("User menu - avatars", function (needs) {
  needs.user();

  needs.settings({
    show_user_menu_avatars: true,
  });

  test("shows user avatars for various notifications on all notifications pane", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");
    assert.dom("li.notification.edited .icon-avatar").exists();
    assert.dom("li.notification.replied .icon-avatar").exists();
  });

  test("shows user avatars for messages", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-messages");

    assert.dom("li.notification.private-message .icon-avatar").exists();
    assert.dom("li.message .icon-avatar.user-avatar").exists();
  });

  test("shows user avatars for bookmark items and bookmark reminder notification items", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");
    await click("#user-menu-button-bookmarks");

    assert.dom("li.notification.bookmark-reminder .icon-avatar").exists();
    assert.dom("li.bookmark .icon-avatar").exists();
  });

  test("Icon avatars have correct class names based on system avatar usage", async function (assert) {
    await visit("/");
    await click(".d-header-icons .current-user button");
    assert.dom("li.group-message-summary .icon-avatar.system-avatar").exists();
    assert.dom("li.notification.replied .icon-avatar.user-avatar").exists();
  });
});
