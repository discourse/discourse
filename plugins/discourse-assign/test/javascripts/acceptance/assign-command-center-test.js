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
import groupFixtures from "discourse/tests/fixtures/group-fixtures";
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
      json.assignment_note = "Existing handoff note";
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

    server.get("/groups/discourse.json", () => {
      const json = cloneJSON(groupFixtures["/groups/discourse.json"]);
      json.group.can_show_assigned_tab = true;
      json.group.can_see_members = true;
      return helper.response(json);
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
    const userPayload = new URLSearchParams(assignCalls[0]);
    assert.strictEqual(
      userPayload.get("username"),
      "carol",
      "assigns selected user carol"
    );
    assert.strictEqual(
      userPayload.get("note"),
      "Existing handoff note",
      "preserves existing assignment note when assigning a user"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="discourse-assign:assign-to"]');
    await fillIn(".command-center__input", "carol");
    await waitUntil(() =>
      find('[data-command-id="discourse-assign:assign-user:carol"]')
    );
    await click('[data-command-id="discourse-assign:assign-user:carol"]');
    assert.strictEqual(
      assignCalls.length,
      1,
      "does not re-submit PUT /assign/assign for the already-assigned user"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="discourse-assign:assign-to"]');
    await waitUntil(() =>
      find('[data-command-id="discourse-assign:assign-group:team"]')
    );
    await click('[data-command-id="discourse-assign:assign-group:team"]');
    assert.strictEqual(
      assignCalls.length,
      2,
      "submits PUT /assign/assign for selected group"
    );
    const groupPayload = new URLSearchParams(assignCalls[1]);
    assert.strictEqual(
      groupPayload.get("group_name"),
      "team",
      "assigns selected group team"
    );
    assert.strictEqual(
      groupPayload.get("note"),
      "Existing handoff note",
      "preserves existing assignment note when assigning a group"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="discourse-assign:assign-to"]');
    await waitUntil(() =>
      find('[data-command-id="discourse-assign:assign-group:team"]')
    );
    await click('[data-command-id="discourse-assign:assign-group:team"]');
    assert.strictEqual(
      assignCalls.length,
      2,
      "does not re-submit PUT /assign/assign for the already-assigned group"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom('[data-command-id="discourse-assign:unassign"]')
      .exists("surfaces Unassign topic action after assigning");

    await click('[data-command-id="discourse-assign:unassign"]');
    assert.true(unassignCalled, "submits PUT /assign/unassign");
  });

  test("adds View assigned topics action to user entity submenu but not group search submenu", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "@alice");

    await waitUntil(() => find('[data-command-id="user:alice"]'));
    await click('[data-command-id="user:alice"]');
    assert
      .dom('[data-command-id="discourse-assign:user-assigned:alice"]')
      .exists("adds View assigned topics to user entity submenu");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    await fillIn(".command-center__input", "@team");

    await waitUntil(() => find('[data-command-id="group:team"]'));
    await click('[data-command-id="group:team"]');
    assert
      .dom('[data-command-id="discourse-assign:group-assigned:team"]')
      .doesNotExist(
        "does not add View assigned topics to group entity submenu"
      );
  });

  test("shows contextual View assigned topics action on group route when assignable tab is enabled", async function (assert) {
    await visit("/g/discourse");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom(
        '[data-group="contextual"] [data-command-id="discourse-assign:group-assigned:discourse"]'
      )
      .exists("shows contextual View assigned topics action on group route")
      .hasAttribute(
        "href",
        "/g/discourse/assigned/everyone",
        "links directly to group assigned topics"
      );
  });
});

acceptance("Assign | Command center - non-assignable group", function (needs) {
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
  });

  needs.pretender((server, helper) => {
    server.get("/groups/discourse.json", () => {
      const json = cloneJSON(groupFixtures["/groups/discourse.json"]);
      json.group.can_show_assigned_tab = false;
      json.group.can_see_members = true;
      return helper.response(json);
    });
  });

  test("hides contextual View assigned topics action when group cannot show assigned tab", async function (assert) {
    await visit("/g/discourse");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom(
        '[data-group="contextual"] [data-command-id="discourse-assign:group-assigned:discourse"]'
      )
      .doesNotExist(
        "hides View assigned topics when can_show_assigned_tab is false"
      );
  });
});
