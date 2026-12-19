import {
  fillIn,
  find,
  triggerKeyEvent,
  visit,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import { applyValueTransformer } from "discourse/lib/transformer";
import groupFixtures from "discourse/tests/fixtures/group-fixtures";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";

acceptance("Data Explorer | Command center", function (needs) {
  let querySearchParams;

  needs.settings({
    data_explorer_enabled: true,
    enable_command_center: true,
  });

  needs.user({
    id: 1,
    username: "eviltrout",
    admin: true,
  });

  needs.hooks.beforeEach(() => {
    querySearchParams = [];
  });

  needs.pretender((server, helper) => {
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

    server.get("/api/data-explorer/queries", (request) => {
      querySearchParams.push(request.queryParams["filter[search]"]);
      return helper.response({
        data: [
          {
            id: "42",
            type: "queries",
            attributes: {
              name: "Top contributors",
              description: "Active posters this month",
            },
          },
        ],
      });
    });

    server.get("/groups/discourse.json", () => {
      const json = cloneJSON(groupFixtures["/groups/discourse.json"]);
      json.group.has_visible_data_explorer_queries = true;
      return helper.response(json);
    });
  });

  test("surfaces new query action, searches queries in default and admin scopes, and shows group reports", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "> new data explorer");

    assert
      .dom('[data-command-id="data-explorer:new-query"]')
      .exists("shows New Data Explorer query action for admins")
      .hasAttribute(
        "href",
        "/admin/plugins/discourse-data-explorer/queries/new",
        "links to new Data Explorer query page"
      );

    await fillIn(".command-center__input", "contributors");
    await waitUntil(() => find('[data-command-id="data-explorer:query:42"]'));

    assert.deepEqual(
      querySearchParams,
      ["contributors"],
      "sends filter[search] parameter to /api/data-explorer/queries"
    );
    assert
      .dom('[data-command-id="data-explorer:query:42"]')
      .hasAttribute(
        "href",
        "/admin/plugins/discourse-data-explorer/queries/42",
        "links to matching Data Explorer query"
      );

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    await visit("/admin");
    await triggerKeyEvent(document, "keydown", "/", metaModifier);
    await fillIn(".command-center__input", "T");

    await waitUntil(() => querySearchParams.length === 2);
    assert.strictEqual(
      querySearchParams[1],
      "T",
      "searches Data Explorer queries from single character in admin scope"
    );

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    await visit("/g/discourse");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom(
        '[data-group="contextual"] [data-command-id="data-explorer:group-reports:discourse"]'
      )
      .exists("shows contextual View group reports action on group route")
      .hasAttribute(
        "href",
        "/g/discourse/reports",
        "links directly to group reports"
      );

    const entityActions = applyValueTransformer(
      "command-center-entity-actions",
      [],
      {
        type: "group",
        entity: {
          id: 10,
          name: "team",
          fullName: "Core Team",
          has_visible_data_explorer_queries: true,
        },
        context: {
          siteSettings: { data_explorer_enabled: true },
        },
      }
    );
    assert.true(
      entityActions.some(
        (action) => action.id === "data-explorer:group-reports:team"
      ),
      "adds View group reports action in entity transformer when visible queries exist"
    );
  });
});
