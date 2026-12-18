import {
  click,
  fillIn,
  find,
  triggerKeyEvent,
  visit,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import topicFixtures from "discourse/tests/fixtures/topic";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Boards | Command center", function (needs) {
  let checkMismatchesCalls;
  let createCardCalls;
  let deleteCardCalls;

  needs.settings({
    boards_enabled: true,
    enable_command_center: true,
  });

  needs.user({
    id: 1,
    username: "eviltrout",
    can_edit_any_boards: true,
    can_see_any_boards: true,
  });

  needs.hooks.beforeEach(() => {
    checkMismatchesCalls = [];
    createCardCalls = [];
    deleteCardCalls = [];
  });

  needs.pretender((server, helper) => {
    const roadmapBoard = {
      id: 1,
      name: "Roadmap",
      unicode_name: "Roadmap",
      slug: "roadmap",
      description_excerpt: "Product roadmap board",
      can_manage: true,
      columns: [
        {
          id: 11,
          unicode_title: "Next",
          title: "Next",
          icon: "table-columns",
          cards: [],
          topic_is_member: false,
        },
        {
          id: 12,
          unicode_title: "In Progress",
          title: "In Progress",
          icon: "table-columns",
          cards: [],
          topic_is_member: true,
          topic_card_id: 99,
        },
      ],
    };

    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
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
    server.get("/boards/api/boards.json", () =>
      helper.response({ boards: [roadmapBoard] })
    );
    server.get("/boards/api/boards/available", () =>
      helper.response({
        boards: [{ ...roadmapBoard, topic_is_member: true }],
      })
    );
    server.get("/boards/api/boards/1.json", () =>
      helper.response({
        board: roadmapBoard,
        columns: roadmapBoard.columns,
      })
    );
    server.get("/t/280.json", () =>
      helper.response(topicFixtures["/t/280/1.json"])
    );
    server.put("/boards/api/boards/1/check-constraint-mismatches", (req) => {
      checkMismatchesCalls.push(req.requestBody);
      return helper.response({
        categories_needed: [],
        tags_needed: [],
        constraints_need_fixing: false,
      });
    });
    server.post("/boards/api/boards/1/cards", (req) => {
      createCardCalls.push(req.requestBody);
      return helper.response({ card: { id: 100 } });
    });
    server.delete("/boards/api/boards/1/cards/99", (req) => {
      deleteCardCalls.push(req.url);
      return helper.response(204, {});
    });
  });

  test("surfaces View all boards and searches boards asynchronously", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-command-id="boards:all"]')
      .exists("shows View all boards global item");

    await fillIn(".command-center__input", "Roadmap");
    await waitUntil(() => find('[data-command-id="boards:board:1"]'));

    assert
      .dom('[data-command-id="boards:board:1"]')
      .exists("surfaces matching board from async search");
  });

  test("adds or removes topic cards on a board via nested submenu", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-command-id="boards:add-topic-to-board"]')
      .exists("shows Add topic to board… contextual item");

    await click('[data-command-id="boards:add-topic-to-board"]');
    await waitUntil(() => find('[data-command-id="boards:pick-board:1"]'));

    await click('[data-command-id="boards:pick-board:1"]');
    assert
      .dom('[data-command-id="boards:board:1:column:11"]')
      .exists("lists board columns in nested submenu");
    assert
      .dom('[data-command-id="boards:board:1:column:12"]')
      .exists("lists existing membership column in nested submenu");

    await click('[data-command-id="boards:board:1:column:11"]');
    assert.strictEqual(
      checkMismatchesCalls.length,
      1,
      "checks constraint mismatches before adding topic card"
    );
    assert.true(
      checkMismatchesCalls[0].includes("target_column_id=11"),
      "passes target_column_id to check-constraint-mismatches"
    );
    assert.strictEqual(
      createCardCalls.length,
      1,
      "creates board card when no constraint mismatch"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="boards:add-topic-to-board"]');
    await waitUntil(() => find('[data-command-id="boards:pick-board:1"]'));
    await click('[data-command-id="boards:pick-board:1"]');
    await click('[data-command-id="boards:board:1:column:12"]');

    assert.strictEqual(
      deleteCardCalls.length,
      1,
      "removes existing topic card when selecting active membership column"
    );
  });

  test("surfaces Configure board contextual action on board route", async function (assert) {
    await visit("/boards/roadmap/1");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-group="contextual"] [data-command-id="boards:configure:1"]')
      .exists("shows Configure board action for managers on board view");
  });
});
