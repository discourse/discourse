import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import groupFixtures from "discourse/tests/fixtures/group-fixtures";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import notificationsTracking from "discourse/tests/helpers/notifications-tracking-helper";
import {
  acceptance,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Managing Group Interaction Settings", function (needs) {
  needs.user();
  needs.settings({ email_in: true });

  test("As an admin", async function (assert) {
    updateCurrentUser({
      moderator: false,
      admin: true,
      can_create_group: true,
    });

    await visit("/g/alternative-group/manage/interaction");

    assert
      .dom(".groups-form-mentionable-level")
      .exists("displays mentionable level selector");

    assert
      .dom(".groups-form-messageable-level")
      .exists("displays messageable level selector");

    assert
      .dom(".groups-form-incoming-email")
      .exists("displays incoming email input");

    assert
      .dom(".groups-form-default-notification-level")
      .exists("displays default notification level input");
  });

  test("As a group owner", async function (assert) {
    updateCurrentUser({
      moderator: false,
      admin: false,
      can_create_group: false,
    });

    await visit("/g/discourse/manage/interaction");

    assert
      .dom(".groups-form-mentionable-level")
      .exists("displays mentionable level selector");

    assert
      .dom(".groups-form-messageable-level")
      .exists("displays messageable level selector");

    assert
      .dom(".groups-form-incoming-email")
      .doesNotExist("does not display incoming email input");

    assert
      .dom(".groups-form-default-notification-level")
      .exists("displays default notification level input");
  });
});

acceptance("Managing Automatic Group Incoming Email", function (needs) {
  needs.user({ admin: true });
  needs.settings({ email_in: true });

  needs.pretender((server, helper) => {
    server.get("/groups/moderators.json", () => {
      const fixture = cloneJSON(groupFixtures["/groups/moderators.json"]);
      fixture.group.can_admin_group = true;
      return helper.response(fixture);
    });
    server.put("/groups/50", (request) => {
      const { group } = helper.parsePostData(request.requestBody);
      return helper.response(
        group.incoming_email === "moderators@example.com" ? 200 : 422,
        { success: "OK" }
      );
    });
  });

  test("admins can set an automatic group's incoming email", async function (assert) {
    await visit("/g/moderators/manage/interaction");

    assert.dom(".groups-form-incoming-email").exists();
    await fillIn("input[name='incoming_email']", "moderators@example.com");
    await click(".group-manage-save");

    assert.dom(".group-manage-save-button > span").hasText("Saved!");
  });
});

acceptance(
  "Managing Group Interaction Settings - Notification Levels",
  function (needs) {
    let savedGroups;

    needs.user({ admin: true });
    needs.hooks.beforeEach(() => (savedGroups = []));
    needs.pretender((server, helper) => {
      server.put("/groups/55", (request) => {
        savedGroups.push(helper.parsePostData(request.requestBody).group);
        return helper.response({ success: "OK" });
      });
    });

    test("For a group with a default_notification_level of 0", async function (assert) {
      await visit("/g/alternative-group/manage/interaction");

      assert.dom(".groups-form").exists("has the form");
      assert
        .notificationsTracking(".groups-form-default-notification-level")
        .hasSelectedLevelName("muted", "it selects Muted");
    });

    test("For a group with a null default_notification_level", async function (assert) {
      await visit("/g/discourse/manage/interaction");

      assert.dom(".groups-form").exists("has the form");
      assert
        .notificationsTracking(".groups-form-default-notification-level")
        .hasSelectedLevelName("watching", "it selects Watching");
    });

    test("For a group with a selected default_notification_level", async function (assert) {
      await visit("/g/support/manage/interaction");

      assert.dom(".groups-form").exists("has the form");
      assert
        .notificationsTracking(".groups-form-default-notification-level")
        .hasSelectedLevelName("tracking", "it selects Tracking");
    });

    test("saves the picked default_notification_level", async function (assert) {
      await visit("/g/support/manage/interaction");
      await notificationsTracking(
        ".groups-form-default-notification-level"
      ).selectLevelId(0);

      assert
        .notificationsTracking(".groups-form-default-notification-level")
        .hasSelectedLevelName("muted");

      await click(".group-manage-save");

      assert.strictEqual(savedGroups.length, 1);
      assert.strictEqual(savedGroups[0].default_notification_level, "0");
    });
  }
);

acceptance(
  "Managing Group Interaction Settings - Notification Levels - new select controls",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ enable_new_select_controls: true });

    const LEVEL = ".groups-form-default-notification-level";

    test("shows the group's level and saves the picked one", async function (assert) {
      let saved;
      pretender.put("/groups/57", (request) => {
        saved = new URLSearchParams(request.requestBody);
        return response({ success: true });
      });

      await visit("/g/alternative-group/manage/interaction");

      assert.dSelect(LEVEL).hasValue("0");
      assert
        .dom(`${LEVEL} [role='combobox'], ${LEVEL}[role='combobox']`)
        .hasAria("labelledby", /groups-form-notification-level-label/);

      await dSelect(LEVEL).select(3);

      assert
        .dSelect(LEVEL)
        .hasLabel(i18n("groups.notifications.watching.title"));

      await click(".group-manage-save");

      assert.strictEqual(saved.get("group[default_notification_level]"), "3");
    });

    test("a group without a level shows watching", async function (assert) {
      await visit("/g/discourse/manage/interaction");

      assert.dSelect(LEVEL).hasValue("3");
    });
  }
);
