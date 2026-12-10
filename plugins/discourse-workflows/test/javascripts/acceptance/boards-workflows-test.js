import { click, fillIn, visit, waitUntil } from "@ember/test-helpers";
import { test } from "qunit";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const adminPath = "/admin/plugins/discourse-workflows";
const workflowPath = `${adminPath}/workflows/1`;
const createBoard = "action:create_board";
const genericAction = "action:create_board_column";
const loggedInGroup = AUTO_GROUPS.logged_in_users.id;
const permissionOption = (permission) =>
  `.d-access-control__permission-option[data-permission-id="${permission}"]`;

const aclSchema = {
  type: "object",
  required: true,
  ui: { control: "access_control", expression: false },
  control_options: {
    acl_target_type: "Boards::Board",
    acl_target_key: "Boards::Board",
    permissions: ["view", "edit", "manage"],
  },
};

function node(id, type, parameters = {}) {
  return {
    id,
    type,
    name: id,
    typeVersion: "1.0",
    parameters,
    position: { x: 0, y: 0 },
  };
}

async function addNode(type) {
  await click(".workflows-canvas__add-node-btn");
  await fillIn(
    ".workflows-node-panel__search-input",
    i18n(`discourse_workflows.nodes.${type}`)
  );
  await click(".workflows-node-panel__item-name");
}

acceptance("BoardsWorkflows", function (needs) {
  needs.user({ admin: true });
  needs.settings({
    enable_discourse_workflows: true,
    boards_enabled: true,
    boards_manage_board_allowed_groups: "1|2",
  });
  needs.site({
    access_control: {
      mandatory_acl: {
        "Boards::Board": [{ type: "group", id: 1, permission: "manage" }],
      },
      banned_acl: {
        "Boards::Board": [
          { type: "group", id: loggedInGroup, permission: "edit" },
        ],
      },
    },
  });

  let workflow;
  let savedNodes;
  needs.hooks.beforeEach(function () {
    savedNodes = undefined;
    workflow = {
      id: 1,
      name: "Board workflow",
      nodes: [node("trigger", "trigger:manual")],
      connections: {},
    };
  });

  needs.pretender((server, helper) => {
    server.get(`${adminPath}.json`, () =>
      helper.response({
        id: "discourse-workflows",
        name: "discourse-workflows",
        humanized_name: "Workflows",
        enabled: true,
      })
    );
    server.get(`${adminPath}/node-types.json`, () =>
      helper.response({
        node_types: [
          { name: "trigger:manual", version: "1.0" },
          {
            name: createBoard,
            version: "1.0",
            properties: { acl: aclSchema },
          },
          {
            name: genericAction,
            version: "1.0",
            properties: {
              acl: {
                ...aclSchema,
                control_options: { acl_target_type: "Example::Target" },
              },
            },
          },
        ],
      })
    );
    server.get(`${adminPath}/stats/1.json`, () => helper.response({}));
    server.get(`${adminPath}/workflow-tags.json`, () =>
      helper.response({ workflow_tags: [] })
    );
    server.get(`${workflowPath}.json`, () => helper.response({ workflow }));
    server.put(`${workflowPath}.json`, (request) => {
      const { workflow: changes } = JSON.parse(request.requestBody);
      savedNodes = changes.nodes;
      workflow = { ...workflow, ...changes };
      return helper.response({ workflow });
    });
    server.post(`${adminPath}/output-schemas.json`, () =>
      helper.response({ output_schemas: {} })
    );
  });

  test("saves the default ACL when adding a Create board node", async function (assert) {
    await visit(workflowPath);

    await addNode(createBoard);
    await waitUntil(() => savedNodes?.length === 2);
    assert.deepEqual(
      savedNodes[1].parameters.acl.map(({ id, permission }) => ({
        id,
        permission,
      })),
      [
        { id: 1, permission: "manage" },
        { id: 2, permission: "manage" },
        { id: loggedInGroup, permission: "view" },
      ],
      "uses the configured manager groups and adds logged-in viewers"
    );

    this.siteSettings.boards_manage_board_allowed_groups = `1|${loggedInGroup}`;
    await addNode(createBoard);
    await waitUntil(() => savedNodes?.length === 3);
    assert.deepEqual(
      savedNodes[2].parameters.acl.map(({ id, permission }) => ({
        id,
        permission,
      })),
      [
        { id: 1, permission: "manage" },
        { id: loggedInGroup, permission: "manage" },
      ],
      "does not duplicate logged-in users when they are managers"
    );

    await addNode(genericAction);
    await waitUntil(() => savedNodes?.length === 4);
    assert.false(
      Object.hasOwn(savedNodes[3].parameters, "acl"),
      "does not add board defaults to other nodes"
    );
  });

  test("keeps an explicit ACL and saves changes with board permissions", async function (assert) {
    workflow.nodes.push(
      node("board", createBoard, {
        acl: [{ type: "group", id: loggedInGroup, permission: "view" }],
      })
    );
    await visit(`${workflowPath}/nodes/board`);

    assert
      .dom('.d-access-control__row[data-row-id="1"]')
      .hasClass("--mandatory", "retains mandatory admin access");
    assert
      .dom('.d-access-control__row[data-row-id="2"]')
      .doesNotExist("does not add the default manager to an existing ACL");

    await fillIn(".workflows-access-control__groups input", "[41,42]");
    await waitUntil(() => savedNodes?.[1]?.parameters.acl?.entries);
    assert.deepEqual(
      savedNodes[1].parameters.acl.entries.map(({ id, permission }) => ({
        id,
        permission,
      })),
      [{ id: loggedInGroup, permission: "view" }],
      "saves an explicit viewer grant with management supplied by the mandatory ACL"
    );

    await click(
      `.d-access-control__row[data-row-id="${loggedInGroup}"] .d-access-control__permission`
    );
    assert
      .dom(permissionOption("manage"))
      .includesText(
        i18n("boards.manage.board_access_permission_manager"),
        "offers board management"
      );
    assert
      .dom(permissionOption("view"))
      .includesText(
        i18n("boards.manage.board_access_permission_viewer_description"),
        "uses the board viewer description"
      );
    assert
      .dom(permissionOption("edit"))
      .doesNotExist("omits permissions banned for logged-in users");
    await click(permissionOption("manage"));
    await click(
      ".workflows-access-control__permission .d-access-control__permission"
    );
    assert
      .dom(permissionOption("manage"))
      .includesText(
        i18n("boards.manage.board_access_permission_manager_description"),
        "offers the board manager permission for input groups"
      );
    assert
      .dom(permissionOption("view"))
      .includesText(
        i18n("boards.manage.board_access_permission_viewer_description"),
        "uses the board viewer description for input groups"
      );
    assert
      .dom(permissionOption("remove"))
      .doesNotExist("input groups cannot have the Remove permission");
    await click(permissionOption("manage"));

    await waitUntil(
      () => savedNodes?.[1]?.parameters.acl.permission === "manage"
    );
    const { acl } = savedNodes[1].parameters;
    assert.deepEqual(acl.group_ids, [41, 42], "saves the input groups");
    assert.strictEqual(
      acl.entries.find(({ id }) => id === loggedInGroup).permission,
      "manage",
      "saves the changed permission for logged-in users"
    );
  });

  test("uses the generic ACL renderer for another node type", async function (assert) {
    workflow.nodes.push(
      node("other", genericAction, {
        acl: [{ type: "group", id: loggedInGroup, permission: "view" }],
      })
    );
    await visit(`${workflowPath}/nodes/other`);
    await click(
      `.d-access-control__row[data-row-id="${loggedInGroup}"] .d-access-control__permission`
    );

    assert
      .dom(permissionOption("manage"))
      .doesNotExist("does not offer board management on the generic ACL");
  });
});
