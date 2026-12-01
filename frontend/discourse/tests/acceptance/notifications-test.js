import { getOwner } from "@ember/owner";
import {
  click,
  currentURL,
  focus,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import { withPluginApi } from "discourse/lib/plugin-api";
import NotificationFixtures from "discourse/tests/fixtures/notification-fixtures";
import dSelect from "discourse/tests/helpers/d-select-helper";
import {
  acceptance,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Category Notifications", function (needs) {
  needs.user({ muted_category_ids: [1], indirectly_muted_category_ids: [2] });

  test("New category is muted when parent category is muted", async function (assert) {
    await visit("/");
    const user = getOwner(this).lookup("service:current-user");

    await publishToMessageBus("/categories", {
      categories: [
        {
          id: 3,
          parent_category_id: 99,
        },
        {
          id: 4,
        },
      ],
    });
    assert.deepEqual(user.indirectly_muted_category_ids, [2]);

    await publishToMessageBus("/categories", {
      categories: [
        {
          id: 4,
          parent_category_id: 1,
        },
        {
          id: 5,
          parent_category_id: 2,
        },
      ],
    });
    assert.deepEqual(user.indirectly_muted_category_ids, [2, 4, 5]);
  });
});

acceptance(
  "User Notifications - there are no notifications yet",
  function (needs) {
    needs.user();

    needs.pretender((server, helper) => {
      server.get("/notifications", () => {
        return helper.response({
          notifications: [],
        });
      });
    });

    test("renders the empty state panel", async function (assert) {
      await visit("/u/eviltrout/notifications");

      assert.dom("div.empty-state").exists();
      assert.dom("div.user-notifications-filter").doesNotExist();
    });
  }
);

acceptance("User Notifications", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/notifications", () => {
      return helper.response(cloneJSON(NotificationFixtures["/notifications"]));
    });
  });

  test("shows the notifications list", async function (assert) {
    await visit("/u/eviltrout/notifications");

    assert.dom("div.empty-state").doesNotExist();
    assert.dom("div.user-notifications-filter").exists();
    assert
      .dom(".user-notifications-list .notification.unread")
      .exists({ count: 6 });

    await click(".notification.liked-consolidated a");
    assert.strictEqual(
      currentURL(),
      "/u/eviltrout/notifications/likes-received?acting_username=aquaman"
    );
  });

  test("user-menu-notification-item-acting-user-avatar transformer can customize avatars in user menu", async function (assert) {
    this.siteSettings.show_user_menu_avatars = true;

    withPluginApi((api) => {
      api.registerValueTransformer(
        "user-menu-notification-item-acting-user-avatar",
        () => {
          return "/custom-avatar.png";
        }
      );
    });

    await visit("/");
    await click("#toggle-current-user");

    assert
      .dom(".user-menu .icon-avatar img")
      .hasAttribute(
        "src",
        "/custom-avatar.png",
        "custom avatar URL is displayed"
      );
  });
});

/** Text as assistive technology gets it, without the parts hidden from it. */
function spokenText(element) {
  const copy = element.cloneNode(true);
  copy
    .querySelectorAll("[aria-hidden='true']")
    .forEach((node) => node.remove());
  return copy.textContent.replace(/\s+/g, " ").trim();
}

acceptance(
  "User Notifications | filter with new select controls",
  function (needs) {
    const FILTER = ".notifications-filter-trigger";
    let requestedFilters;

    needs.user();
    needs.settings({ enable_new_select_controls: true });
    needs.hooks.beforeEach(() => (requestedFilters = []));
    needs.pretender((server, helper) => {
      server.get("/notifications", (request) => {
        requestedFilters.push(request.queryParams.filter);
        return helper.response(
          cloneJSON(NotificationFixtures["/notifications"])
        );
      });
    });

    test("names the filter and shows the held value after its caption", async function (assert) {
      await visit("/u/eviltrout/notifications");

      assert
        .dom(FILTER)
        .hasAttribute("role", "combobox")
        .hasAria("label", i18n("user.user_notifications.filters.filter_by"));
      assert.dSelect(FILTER).hasValue("all");
      assert
        .dom(FILTER)
        .includesText(
          `${i18n("user.user_notifications.filters.filter_by")} ${i18n("user.user_notifications.filters.all")}`
        );
      assert.strictEqual(
        spokenText(document.querySelector(FILTER)),
        i18n("user.user_notifications.filters.all"),
        "the caption isn't read twice"
      );
    });

    test("lists all, read and unread, and checks the held one", async function (assert) {
      await visit("/u/eviltrout/notifications");
      await dSelect(FILTER).open();

      assert.dSelect(FILTER).hasOptions(["all", "read", "unread"]);
      assert.dSelect(FILTER).hasSelectedOption("all");
    });

    test("lists the picked notifications", async function (assert) {
      await visit("/u/eviltrout/notifications");
      await dSelect(FILTER).select("unread");

      assert.strictEqual(
        currentURL(),
        "/u/eviltrout/notifications?filter=unread"
      );
      assert.strictEqual(requestedFilters.at(-1), "unread");
      assert.dSelect(FILTER).hasValue("unread");
    });

    test("always holds a filter", async function (assert) {
      await visit("/u/eviltrout/notifications?filter=read");

      assert.dSelect(FILTER).hasValue("read");
      assert
        .dom(".d-select__clear", document.querySelector(FILTER))
        .doesNotExist("there is no clear button");

      await focus(FILTER);
      await triggerKeyEvent(FILTER, "keydown", "Backspace");

      assert.strictEqual(
        currentURL(),
        "/u/eviltrout/notifications?filter=read"
      );
      assert.dSelect(FILTER).hasValue("read");
    });
  }
);
