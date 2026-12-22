import {
  click,
  fillIn,
  find,
  triggerKeyEvent,
  visit,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("User Notes | Command center", function (needs) {
  let requestedUserIds;

  needs.settings({
    user_notes_enabled: true,
    enable_command_center: true,
  });

  needs.user({
    id: 1,
    username: "eviltrout",
    staff: true,
    admin: true,
    can_send_private_messages: true,
  });

  needs.hooks.beforeEach(() => {
    requestedUserIds = [];
  });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({
        users: [
          {
            id: 10,
            username: "alice",
            name: "Alice Notes",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/a/8c91f0/{size}.png",
          },
        ],
        groups: [],
      })
    );

    server.get("/search/query", () =>
      helper.response({
        posts: [],
        topics: [],
        users: [],
        categories: [],
        tags: [],
      })
    );

    server.get("/user_notes", (request) => {
      requestedUserIds.push(request.queryParams.user_id);
      return helper.response({
        extras: { username: "alice" },
        user_notes: [],
      });
    });
  });

  test("opens user notes modal from user entity submenu", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "@alice");

    await waitUntil(() => find('[data-command-id="user:alice"]'));
    await click('[data-command-id="user:alice"]');

    assert
      .dom('[data-command-id="user-notes:show:10"]')
      .exists("adds User notes action to user entity submenu for staff");

    await click('[data-command-id="user-notes:show:10"]');
    assert
      .dom(".user-notes-modal")
      .exists("opens User notes modal from Command Center");
    assert.deepEqual(
      requestedUserIds,
      ["10"],
      "fetches user notes for selected user"
    );
  });

  test("surfaces contextual User notes action on user profile page", async function (assert) {
    await visit("/u/eviltrout/summary");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom(
        '[data-group="contextual"] [data-command-id="user-notes:profile-notes"]'
      )
      .exists("shows contextual User notes action on user profile route");

    await click('[data-command-id="user-notes:profile-notes"]');
    assert
      .dom(".user-notes-modal")
      .exists("opens User notes modal for profile user");
  });

  test("surfaces contextual User notes action on user activity sub-route", async function (assert) {
    await visit("/u/eviltrout/activity");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom(
        '[data-group="contextual"] [data-command-id="user-notes:profile-notes"]'
      )
      .exists(
        "shows contextual User notes action on reset-namespace user sub-route"
      );

    await click('[data-command-id="user-notes:profile-notes"]');
    assert
      .dom(".user-notes-modal")
      .exists("opens User notes modal from user activity sub-route");
  });
});
