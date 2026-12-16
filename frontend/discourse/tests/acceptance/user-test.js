import EmberObject from "@ember/object";
import {
  click,
  currentRouteName,
  currentURL,
  fillIn,
  settled,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { cloneJSON } from "discourse/lib/object";
import { FORMAT, timeShortcuts } from "discourse/lib/time-shortcut";
import userFixtures from "discourse/tests/fixtures/user-fixtures";
import pretender, {
  response as jsonResponse,
} from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  fakeTime,
  loggedInUser,
  publishToMessageBus,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

/**
 * Workaround for https://github.com/tildeio/router.js/pull/335
 */
async function visitWithRedirects(url) {
  try {
    await visit(url);
  } catch (error) {
    const { message } = error;
    if (message !== "TransitionAborted") {
      throw error;
    }
    await settled();
  }
}

acceptance("User Routes", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/u/eviltrout%2F..%2F..%2F.json", () =>
      helper.response(400, {})
    );
  });

  test("Invalid usernames", async function (assert) {
    try {
      await visit("/u/eviltrout%2F..%2F..%2F/summary");
    } catch (e) {
      if (e.message !== "TransitionAborted") {
        throw e;
      }
    }

    assert.strictEqual(currentRouteName(), "exception-unknown");
  });

  test("Unicode usernames", async function (assert) {
    await visit("/u/%E3%83%A9%E3%82%A4%E3%82%AA%E3%83%B3/summary");

    assert.strictEqual(currentRouteName(), "user.summary");
  });

  test("Invites", async function (assert) {
    await visit("/u/eviltrout/invited/pending");
    assert
      .dom(document.body)
      .hasClass("user-invites-page", "has the body class");
  });

  test("Invites - non-staff user viewing own page sees invite tabs", async function (assert) {
    updateCurrentUser({ admin: false, moderator: false });
    await visit("/u/eviltrout/invited/pending");
    assert
      .dom(".user-navigation.user-navigation-secondary")
      .exists("renders the invite tabs navigation");
  });

  test("Notifications", async function (assert) {
    await visit("/u/eviltrout/notifications");

    assert
      .dom(document.body)
      .hasClass("user-notifications-page", "has the body class");

    const links = [...document.querySelectorAll(".notification a")];

    assert
      .dom(links[2])
      .hasAttribute("href", /^\/u\/eviltrout\/notifications\/likes-received/);

    updateCurrentUser({ moderator: true, admin: false });

    await visit("/u/charlie/summary");

    assert
      .dom(".user-nav > .user-nav__notifications")
      .doesNotExist("does not have the notifications tab");

    updateCurrentUser({ moderator: false, admin: true });

    await visit("/u/charlie/summary");

    assert
      .dom(".user-nav > .user-nav__notifications")
      .exists("has the notifications tab");
  });

  test("Root URL - Viewing Self", async function (assert) {
    await visit("/u/eviltrout");
    assert
      .dom(document.body)
      .hasClass("user-activity-page", "has the body class");
    assert.strictEqual(
      currentRouteName(),
      "userActivity.index",
      "it defaults to activity"
    );
    assert.dom(".container.viewing-self").exists("has the viewing-self class");
  });

  test("Viewing Drafts", async function (assert) {
    await visit("/u/eviltrout/activity/drafts");
    assert.dom(".user-stream").exists("has drafts stream");
    assert
      .dom(".user-stream .user-stream-item-draft-actions")
      .exists("has draft action buttons");

    await click(".user-stream button.resume-draft:nth-of-type(1)");
    assert
      .dom(".d-editor-input")
      .exists("composer is visible after resuming a draft");
  });
});

acceptance("User Routes - names disabled", function (needs) {
  needs.user();
  needs.settings({ enable_names: false, prioritize_username_in_ux: false });
  needs.pretender((server, helper) => {
    const response = cloneJSON(userFixtures["/u/eviltrout.json"]);
    server.get("/u/eviltrout.json", () => helper.response(response));
  });

  test("does not display a name present in the profile payload", async function (assert) {
    await visit("/u/eviltrout");

    assert.dom(".user-profile-names .username").includesText("eviltrout");
    assert.dom(".user-profile-names .full-name").doesNotExist();
    assert.dom(".user-profile-names").doesNotIncludeText("Robin Ward");
  });
});

acceptance(
  "User Routes - Periods in current user's username",
  function (needs) {
    needs.user({ username: "e.il.rout" });

    test("Periods in current user's username don't act like wildcards", async function (assert) {
      await visit("/u/eviltrout");
      assert.dom(".user-profile-names .username").hasText(
        `eviltrout
                Robin Ward is an admin`,
        "eviltrout profile is shown"
      );

      await visit("/u/e.il.rout");
      assert.dom(".user-profile-names .username").hasText(
        `e.il.rout
                Robin Ward is an admin`,
        "e.il.rout profile is shown"
      );
    });
  }
);

acceptance("User Routes - Moderator viewing warnings", function (needs) {
  needs.user({
    username: "notEviltrout",
    moderator: true,
    staff: true,
    admin: false,
  });

  test("Messages - Warnings", async function (assert) {
    await visit("/u/eviltrout/messages/warnings");
    assert
      .dom(document.body)
      .hasClass("user-messages-page", "has the body class");
    assert.dom("div.alert-info").exists("has the permissions alert");
  });
});

acceptance("User - Saving user options", function (needs) {
  needs.user({
    admin: false,
    moderator: false,
    username: "eviltrout",
    id: 1,
    user_option: EmberObject.create({}),
  });

  needs.settings({
    disable_mailing_list_mode: false,
  });

  let putRequestData;

  needs.pretender((server, helper) => {
    server.put("/u/eviltrout.json", (request) => {
      putRequestData = helper.parsePostData(request.requestBody);
      return helper.response({ user: {} });
    });
  });

  needs.hooks.afterEach(() => {
    putRequestData = null;
  });

  test("saving user options", async function (assert) {
    await visit("/u/eviltrout/preferences/emails");
    await click(".pref-mailing-list-mode input[type='checkbox']");
    await click(".save-changes");

    assert.deepEqual(
      putRequestData,
      {
        digest_after_minutes: "10080",
        email_digests: "true",
        email_level: "1",
        email_messages_level: "0",
        mailing_list_mode: "true",
      },
      "sends a PUT request to update the specified user option"
    );

    await selectKit("#user-email-messages-level").expand();
    await selectKit("#user-email-messages-level").selectRowByValue(2); // never option
    await click(".save-changes");

    assert.deepEqual(
      putRequestData,
      {
        digest_after_minutes: "10080",
        email_digests: "true",
        email_level: "1",
        email_messages_level: "2",
        mailing_list_mode: "true",
      },
      "is able to save a different user_option on a subsequent request"
    );
  });
});

acceptance("User - Notification level dropdown visibility", function (needs) {
  needs.user({ username: "eviltrout", id: 1, ignored_ids: [] });

  needs.pretender((server, helper) => {
    server.get("/u/charlie.json", () => {
      const cloned = cloneJSON(userFixtures["/u/charlie.json"]);
      cloned.user.can_ignore_user = false;
      cloned.user.can_mute_user = false;
      return helper.response(200, cloned);
    });
  });

  test("Notification level button is not rendered for user who cannot mute or ignore another user", async function (assert) {
    await visit("/u/charlie");
    assert.dom(".user-notifications-dropdown").doesNotExist();
  });
});

acceptance(
  "User - Muting other user with notification level dropdown",
  function (needs) {
    needs.user({ username: "eviltrout", id: 1, ignored_ids: [] });

    needs.pretender((server, helper) => {
      server.get("/u/charlie.json", () => {
        const cloned = cloneJSON(userFixtures["/u/charlie.json"]);
        cloned.user.can_mute_user = true;
        return helper.response(200, cloned);
      });

      server.put("/u/charlie/notification_level.json", (request) => {
        let requestParams = new URLSearchParams(request.requestBody);
        // Ensure the correct `notification_level` param is sent to the server
        if (requestParams.get("notification_level") === "mute") {
          return helper.response(200, {});
        } else {
          return helper.response(422, {});
        }
      });
    });

    test("Notification level is set to normal and can be changed to muted", async function (assert) {
      await visit("/u/charlie");
      assert
        .dom(".user-notifications-dropdown")
        .exists("notification level dropdown is present");

      const dropdown = selectKit(".user-notifications-dropdown");
      await dropdown.expand();
      assert.strictEqual(dropdown.selectedRow().value(), "changeToNormal");

      await dropdown.selectRowByValue("changeToMuted");
      await dropdown.expand();
      assert.strictEqual(dropdown.selectedRow().value(), "changeToMuted");
    });
  }
);

acceptance(
  "User - Muting other user from the redesigned profile header with the new select controls",
  function (needs) {
    needs.user({ username: "eviltrout", id: 1, ignored_ids: [] });
    needs.settings({
      enable_new_select_controls: true,
      user_profile_redesign: true,
    });

    needs.pretender((server, helper) => {
      server.get("/u/charlie.json", () => {
        const cloned = cloneJSON(userFixtures["/u/charlie.json"]);
        cloned.user.can_mute_user = true;
        return helper.response(200, cloned);
      });

      server.put("/u/charlie/notification_level.json", (request) => {
        const level = new URLSearchParams(request.requestBody).get(
          "notification_level"
        );
        return helper.response(level === "mute" ? 200 : 422, {});
      });
    });

    test("the level is picked with the new select", async function (assert) {
      await visit("/u/charlie");

      assert.dom(".select-kit").doesNotExist("the old dropdown is gone");
      assert.dSelect(".user-notifications-dropdown").hasValue("normal");

      await dSelect(".user-notifications-dropdown").select("mute");

      assert.dSelect(".user-notifications-dropdown").hasValue("mute");
    });
  }
);

acceptance(
  "User - Ignoring other user with notification level dropdown",
  function (needs) {
    needs.user({ username: "eviltrout", id: 1, ignored_ids: [] });

    needs.pretender((server, helper) => {
      server.get("/u/charlie.json", () => {
        const cloned = cloneJSON(userFixtures["/u/charlie.json"]);
        cloned.user.can_ignore_user = true;
        return helper.response(200, cloned);
      });

      server.put("/u/charlie/notification_level.json", (request) => {
        let requestParams = new URLSearchParams(request.requestBody);
        // Ensure the correct `notification_level` param is sent to the server
        if (requestParams.get("notification_level") === "ignore") {
          return helper.response(200, {});
        } else {
          return helper.response(422, {});
        }
      });
    });
    test("Notification level can be changed to ignored", async function (assert) {
      await visit("/u/charlie");
      assert
        .dom(".user-notifications-dropdown")
        .exists("notification level dropdown is present");

      const notificationLevelDropdown = selectKit(
        ".user-notifications-dropdown"
      );
      await notificationLevelDropdown.expand();
      assert.strictEqual(
        notificationLevelDropdown.selectedRow().value(),
        "changeToNormal"
      );

      await notificationLevelDropdown.selectRowByValue("changeToIgnored");
      assert.dom(".ignore-duration-with-username-modal").exists();

      const durationDropdown = selectKit(
        ".ignore-duration-with-username-modal .future-date-input-selector"
      );
      await durationDropdown.expand();
      await durationDropdown.selectRowByIndex(0);
      await click(".d-modal__footer .btn-primary");
      await notificationLevelDropdown.expand();
      assert.strictEqual(
        notificationLevelDropdown.selectedRow().value(),
        "changeToIgnored"
      );
    });
  }
);

acceptance(
  "User - Notification level with the new select controls",
  function (needs) {
    const LEVEL = ".user-notifications-dropdown";
    const MODAL = ".ignore-duration-with-username-modal";
    const requests = [];

    needs.user({ username: "eviltrout", id: 1, ignored_ids: [] });
    needs.settings({ enable_new_select_controls: true });
    needs.hooks.beforeEach(() => requests.splice(0));
    needs.pretender((server, helper) => {
      server.get("/u/charlie.json", () => {
        const cloned = cloneJSON(userFixtures["/u/charlie.json"]);
        cloned.user.can_ignore_user = true;
        cloned.user.can_mute_user = true;
        return helper.response(200, cloned);
      });

      server.put("/u/charlie/notification_level.json", (request) => {
        requests.push(
          Object.fromEntries(new URLSearchParams(request.requestBody))
        );
        return helper.response(200, {});
      });
    });

    test("shows the held level and saves a picked one", async function (assert) {
      await visit("/u/charlie");

      assert.dSelect(LEVEL).hasValue("normal");
      assert.dom(`${LEVEL} .d-icon-bell`).exists();
      assert
        .dom(LEVEL)
        .hasAttribute("title", "Notifications from charlie: Normal")
        .hasAria("label", "Notifications from charlie, Normal");

      await dSelect(LEVEL).open();

      assert
        .dSelect(LEVEL)
        .hasOptionDescription(
          "mute",
          i18n("user.user_notifications.mute_option_title")
        );

      await dSelect(LEVEL).select("mute");

      assert.dSelect(LEVEL).hasValue("mute");
      assert.dom(`${LEVEL} .d-icon-bell-slash`).exists();
      assert.deepEqual(
        requests.map((request) => request.notification_level),
        ["mute"]
      );

      await dSelect(LEVEL).select("mute");

      assert.strictEqual(
        requests.length,
        1,
        "the held level isn't saved again"
      );
    });

    test("keeps the held level when saving fails", async function (assert) {
      pretender.put("/u/charlie/notification_level.json", () =>
        jsonResponse(422, { errors: ["No"] })
      );

      await visit("/u/charlie");
      await dSelect(LEVEL).select("mute");

      assert.dom(".dialog-body").includesText("No");
      assert.dSelect(LEVEL).hasValue("normal");
    });

    test("holds ignored only once the dialog is confirmed", async function (assert) {
      const timezone = loggedInUser().user_option.timezone;
      const clock = fakeTime("2100-05-03T08:00:00", timezone, true);

      try {
        await visit("/u/charlie");
        await dSelect(LEVEL).select("ignore");

        assert.dom(MODAL).exists();
        assert.dSelect(LEVEL).hasValue("normal", "not while asking");

        await click(`${MODAL} .modal-close`);

        assert.dSelect(LEVEL).hasValue("normal", "not once cancelled");
        assert.deepEqual(requests, []);

        await dSelect(LEVEL).select("ignore");
        await dSelect(`${MODAL} .future-date-input .d-select`).select(
          "tomorrow"
        );
        await click(".d-modal__footer .btn-primary");

        assert.dSelect(LEVEL).hasValue("ignore");
        assert.strictEqual(requests[0].notification_level, "ignore");
        assert.strictEqual(
          requests[0].expiring_at,
          timeShortcuts(timezone).tomorrow().time.locale("en").format(FORMAT)
        );

        await dSelect(LEVEL).select("ignore");

        assert.dom(MODAL).exists("asks again to change for how long");
      } finally {
        clock.restore();
      }
    });

    test("a saved level doesn't follow to another user", async function (assert) {
      await visit("/u/charlie");
      await dSelect(LEVEL).select("mute");

      pretender.get("/u/eviltrout.json", () => {
        const cloned = cloneJSON(userFixtures["/u/eviltrout.json"]);
        cloned.user.can_mute_user = true;
        return jsonResponse(cloned);
      });
      await visit("/u/eviltrout");

      assert.dSelect(LEVEL).hasValue("normal");
      await dSelect(LEVEL).open();
      assert.dSelect(LEVEL).hasNoOption("ignore");
    });
  }
);

acceptance("User - Invalid view_user_route setting", function (needs) {
  needs.settings({
    view_user_route: "X",
  });

  test("It defaults to summary", async function (assert) {
    const stub = sinon.stub(console, "error");

    await visit("/u/eviltrout");

    assert.strictEqual(currentRouteName(), "user.summary");
    assert.true(
      stub.calledWith(
        "Invalid value for view_user_route 'user.X'. Falling back to 'summary'."
      )
    );

    stub.restore();
  });
});

acceptance("User - view_user_route setting set to activity", function (needs) {
  needs.settings({
    view_user_route: "activity",
  });

  test("It defaults to summary", async function (assert) {
    await visit("/u/eviltrout");

    assert.strictEqual(currentRouteName(), "userActivity.index");
  });
});

acceptance("User - Valid view_user_route setting default", function () {
  test("It defaults to summary", async function (assert) {
    await visit("/u/eviltrout");

    assert.strictEqual(currentRouteName(), "user.summary");
  });
});

acceptance("User - Logout", function (needs) {
  needs.user({ username: "eviltrout" });

  test("Dialog works", async function (assert) {
    await visit("/u/eviltrout");
    await publishToMessageBus("/logout/19");

    assert.dom(".dialog-body").exists();
    assert
      .dom(".dialog-footer .btn-default")
      .doesNotExist("no cancel button present");
    assert
      .dom(".dialog-footer .btn-primary")
      .hasText(i18n("home"), "primary dialog button is present");

    await click(".dialog-overlay");
  });
});

acceptance("User - /my/ shortcuts for logged-in users", function (needs) {
  needs.user({ username: "eviltrout" });

  test("Redirects correctly", async function (assert) {
    await visitWithRedirects("/my/activity");
    assert.strictEqual(currentURL(), "/u/eviltrout/activity");

    await visitWithRedirects("/my/preferences/account");
    assert.strictEqual(currentURL(), "/u/eviltrout/preferences/account");
  });
});

acceptance("User - /my/ shortcuts for anon users", function () {
  test("Redirects correctly", async function (assert) {
    await visitWithRedirects("/my/activity");
    assert.strictEqual(currentURL(), "/login-preferences");

    await visitWithRedirects("/my/preferences/account");
    assert.strictEqual(currentURL(), "/login-preferences");
  });
});

acceptance("User - Invites - viewing another user", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    const eviltroutInvites = {
      invites: [],
      can_see_invite_details: true,
      counts: { pending: 0, expired: 0, redeemed: 0, total: 0 },
    };
    server.get("/u/charlie/invited.json", () =>
      helper.response(eviltroutInvites)
    );
  });

  test("shows redemption counts when a moderator cannot see another user's invite key", async function (assert) {
    updateCurrentUser({ admin: false, moderator: true });
    pretender.get("/u/charlie/invited.json", () =>
      jsonResponse({
        invites: [{ id: 123, redemption_count: 2, max_redemptions_allowed: 5 }],
        can_see_invite_details: true,
        counts: { pending: 1, expired: 0, redeemed: 0, total: 1 },
      })
    );

    await visit("/u/charlie/invited/pending");

    assert
      .dom(".invite-shortkey")
      .hasText(
        i18n("user.invited.invited_via_link_without_key", { count: 2, max: 5 }),
        "shows a persisted invite's redemption counts instead of generating link"
      );
    assert
      .dom(".invite-link-target")
      .doesNotExist("does not expose an invite link");
  });

  test("hides the create invite button when viewing another user's invited page", async function (assert) {
    await visit("/u/charlie/invited/pending");
    assert.dom(".invite-button").doesNotExist();
    assert.dom(".empty-state .empty-state__cta").doesNotExist();
  });

  test("shows the create invite button when viewing your own invited page", async function (assert) {
    await visit("/u/eviltrout/invited/pending");
    assert.dom(".invite-button").exists();
  });
});

acceptance("User - Hidden profile", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/u/hideme.json", () =>
      helper.response({
        user: {
          id: 1234,
          username: "hideme",
          name: null,
          avatar_template: "/letter_avatar_proxy/v4/letter/h/8edcca/{size}.png",
          profile_hidden: true,
          title: null,
          primary_group_name: null,
        },
      })
    );
  });

  test("does not render the invites tab", async function (assert) {
    await visit("/u/hideme");
    assert.dom(".user-nav__invites").doesNotExist();
  });
});

acceptance("Flag profile", function (needs) {
  needs.user({ admin: true });
  needs.settings({ flaggable_user_profiles: true });
  needs.pretender((server, helper) => {
    server.get("/u/charlie.json", () => {
      const profile = userFixtures["/u/charlie.json"];
      return helper.response({
        ...profile,
        user: { ...profile.user, available_profile_flag_ids: [4, 7, 8] },
      });
    });
  });

  test("submits a profile flag with an explanation", async function (assert) {
    const message = "Please review the links in this biography.";
    let submitted;
    pretender.post("/u/charlie/profile-flags", (request) => {
      submitted = new URLSearchParams(request.requestBody);
      return jsonResponse(201, { profile_flag: { id: 1 } });
    });

    await visit("/u/charlie/summary");
    await click(".flag-profile");
    assert.dom("#radio_off_topic").doesNotExist();
    await click("#radio_spam");
    assert.dom(".flag-modal__take-action").doesNotExist();
    assert.dom(".flag-modal__delete-spammer").doesNotExist();
    await click("#radio_notify_moderators");
    assert.dom(".flag-modal__create-flag").isDisabled();
    await fillIn(".flag-message", message);
    await click(".flag-modal__create-flag");
    assert.strictEqual(submitted.get("flag_type_id"), "7");
    assert.strictEqual(submitted.get("message"), message);
    assert.dom(".flag-profile").doesNotExist();
  });

  test("hides the button when the change is disabled", async function (assert) {
    this.siteSettings.flaggable_user_profiles = false;
    await visit("/u/charlie/summary");
    assert.dom(".flag-profile").doesNotExist();
  });
});
