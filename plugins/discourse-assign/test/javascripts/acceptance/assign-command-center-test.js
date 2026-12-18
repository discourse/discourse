import {
  click,
  fillIn,
  find,
  triggerKeyEvent,
  visit,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import topicFixtures from "discourse/tests/fixtures/topic";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Assign | Command center", function (needs) {
  let assignCalls;
  let unassignCalled;

  needs.settings({
    assign_enabled: true,
    enable_command_center: true,
  });

  needs.user({
    id: 1,
    username: "eviltrout",
    admin: true,
    can_assign: true,
    can_assign_globally: true,
    can_send_private_messages: true,
  });

  needs.hooks.beforeEach(() => {
    assignCalls = [];
    unassignCalled = false;
  });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({
        users: [
          {
            id: 10,
            username: "alice",
            name: "Alice Example",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/a/8c91f0/{size}.png",
          },
        ],
        groups: [
          {
            id: 20,
            name: "team",
            full_name: "Core Team",
            mentionable_level: 99,
            messageable_level: 99,
            is_group_user: true,
          },
        ],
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

    server.get("/t/280.json", () => {
      const json = cloneJSON(topicFixtures["/t/280/1.json"]);
      json.can_assign = true;
      return helper.response(json);
    });

    server.get("/assign/suggestions", () =>
      helper.response({
        suggestions: [
          {
            id: 11,
            username: "bob",
            name: "Bob Suggestions",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/b/8c91f0/{size}.png",
          },
        ],
        groups: [{ name: "team", full_name: "Core Team" }],
      })
    );

    server.get("/assign/search", () =>
      helper.response({
        users: [
          {
            id: 12,
            username: "carol",
            name: "Carol Search",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/c/8c91f0/{size}.png",
          },
        ],
        groups: [],
      })
    );

    server.put("/assign/assign", (request) => {
      assignCalls.push(request.requestBody);
      return helper.response({ success: true });
    });

    server.put("/assign/unassign", () => {
      unassignCalled = true;
      return helper.response({ success: true });
    });
  });

  test("assigns and unassigns a topic via contextual submenu and actions", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-command-id="discourse-assign:assign-to"]')
      .exists("shows Assign topic to… action on topic page");
    assert
      .dom('[data-command-id="discourse-assign:assign-to-me"]')
      .exists("shows Assign topic to me action when unassigned");
    assert
      .dom('[data-command-id="discourse-assign:unassign"]')
      .doesNotExist("hides Unassign action before topic is assigned");

    await click('[data-command-id="discourse-assign:assign-to"]');
    await waitUntil(() =>
      find('[data-command-id="discourse-assign:assign-user:bob"]')
    );
    assert
      .dom('[data-command-id="discourse-assign:assign-group:team"]')
      .exists("loads group assignment suggestion from /assign/suggestions");

    await fillIn(".command-center__input", "carol");
    await waitUntil(() =>
      find('[data-command-id="discourse-assign:assign-user:carol"]')
    );
    await click('[data-command-id="discourse-assign:assign-user:carol"]');

    assert.strictEqual(assignCalls.length, 1, "submits PUT /assign/assign");
    assert.true(
      assignCalls[0].includes("username=carol"),
      "assigns selected user carol"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom('[data-command-id="discourse-assign:unassign"]')
      .exists("surfaces Unassign topic action after assigning");

    await click('[data-command-id="discourse-assign:unassign"]');
    assert.true(unassignCalled, "submits PUT /assign/unassign");
  });

  test("adds View assigned topics action to user and group entity submenus", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "@alice");

    await waitUntil(() => find('[data-command-id="user:alice"]'));
    await click('[data-command-id="user:alice"]');
    assert
      .dom('[data-command-id="discourse-assign:user-assigned:alice"]')
      .exists("adds View assigned topics to user entity submenu");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "@team");

    await waitUntil(() => find('[data-command-id="group:team"]'));
    await click('[data-command-id="group:team"]');
    assert
      .dom('[data-command-id="discourse-assign:group-assigned:team"]')
      .exists("adds View assigned topics to group entity submenu");
  });
});
