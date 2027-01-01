import {
  click,
  currentURL,
  fillIn,
  find,
  settled,
  triggerEvent,
  visit,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import { JSON_API_VERSION } from "discourse/data/handlers/json-api";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

function listDocument(id, name) {
  return {
    data: [
      {
        type: "queries",
        id,
        attributes: { name, description: "", tags: [] },
        relationships: { user: { data: null }, groups: { data: [] } },
      },
    ],
  };
}

acceptance("List Queries", function (needs) {
  needs.user();
  needs.settings({ data_explorer_enabled: true });

  let lastRequest, imported;

  needs.hooks.beforeEach(() => {
    lastRequest = null;
    imported = null;
  });

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/discourse-data-explorer.json", () =>
      helper.response({
        id: "discourse-data-explorer",
        name: "discourse-data-explorer",
        enabled: true,
        has_settings: true,
        humanized_name: "Data Explorer",
        is_discourse_owned: true,
        admin_route: {
          label: "explorer.title",
          location: "discourse-data-explorer",
          use_new_show_route: true,
        },
      })
    );
    server.get("/admin/plugins/discourse-data-explorer/queries/tags.json", () =>
      helper.response(["default", "staff"])
    );
    server.get("/admin/plugins/discourse-data-explorer/groups.json", () =>
      helper.response([])
    );
    server.get("/admin/plugins/discourse-data-explorer/schema.json", () =>
      helper.response({})
    );
    server.post("/admin/plugins/discourse-data-explorer/queries", (request) => {
      imported = new URLSearchParams(request.requestBody);
      return helper.response({
        query: { id: 12, name: "Imported", sql: "SELECT 1", param_info: [] },
      });
    });
    server.get("/admin/plugins/discourse-data-explorer/queries/12", () =>
      helper.response({
        query: { id: 12, name: "Imported", sql: "SELECT 1", param_info: [] },
      })
    );
    server.get("/api/data-explorer/queries", (request) => {
      lastRequest = request;
      return helper.response(listDocument("1", "Initial query"));
    });
  });

  test("requests the JSON:API endpoint with its version and sort", async function (assert) {
    await visit("/admin/plugins/discourse-data-explorer/queries");

    assert.strictEqual(
      lastRequest.requestHeaders["Api-Version"],
      JSON_API_VERSION
    );
    assert.deepEqual(lastRequest.queryParams.include, ["groups", "user"]);
    assert.strictEqual(lastRequest.queryParams.sort, "-lastRunAt");

    await click("#table-header-toggle-username");
    assert.strictEqual(lastRequest.queryParams.sort, "-user.username");

    await click("#table-header-toggle-username");
    assert.strictEqual(lastRequest.queryParams.sort, "user.username");
  });

  test("sends the tag filter and search as JSON:API filters", async function (assert) {
    await visit(
      "/admin/plugins/discourse-data-explorer/queries?tags=default,staff"
    );

    assert.deepEqual(lastRequest.queryParams["filter[tag]"], [
      "default",
      "staff",
    ]);

    await fillIn(".d-filter-controls__input", "likers");

    assert.deepEqual(lastRequest.queryParams["filter[tag]"], [
      "default",
      "staff",
    ]);
    assert.strictEqual(lastRequest.queryParams["filter[search]"], "likers");
  });

  // parity: plugin-data-explorer.browse-queries.tag-filter
  test("filters by the tags picked with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/admin/plugins/discourse-data-explorer/queries?tags=default");

    const tags = dSelect(".query-tag-filter");
    assert.dSelect(tags).hasChips(["default"], "the URL's tags are held");

    await tags.select("staff");
    assert.deepEqual(
      lastRequest.queryParams["filter[tag]"],
      ["default", "staff"],
      "the picked tags filter the queries"
    );

    await tags.remove("default");
    assert.deepEqual(lastRequest.queryParams["filter[tag]"], ["staff"]);
  });

  test("ignores an older tag-filter response that finishes last", async function (assert) {
    await visit("/admin/plugins/discourse-data-explorer/queries");

    const requests = [];
    pretender.get(
      "/api/data-explorer/queries",
      (request) => {
        requests.push(request);
        if (request.queryParams["filter[tag]"]?.includes("default")) {
          return response(listDocument("2", "Top 100 Likers"));
        }
        return response(listDocument("3", "Staff activity"));
      },
      true
    );

    const controller = this.owner.lookup(
      "controller:adminPlugins.show.explorer.index"
    );
    controller.onTagFilterChange([{ id: "default", name: "default" }]);
    controller.onTagFilterChange([{ id: "staff", name: "staff" }]);

    await waitUntil(() => requests.length === 2);
    pretender.resolve(requests[1]);
    await waitUntil(() =>
      find(".recent-queries tbody tr td")?.textContent.includes(
        "Staff activity"
      )
    );
    pretender.resolve(requests[0]);
    await settled();

    assert
      .dom(".recent-queries tbody tr td")
      .hasText(
        /^\s*Staff activity/,
        "the latest filter results remain visible"
      );
  });

  async function importFile(content) {
    await visit("/admin/plugins/discourse-data-explorer/queries");
    await triggerEvent(".d-page-subheader input[type='file']", "change", {
      files: [new File([content], "query.json", { type: "application/json" })],
    });
  }

  // parity: plugin-data-explorer.browse-queries.import
  test("importing a query opens it", async function (assert) {
    await importFile('{"query":{"id":5,"name":"Imported","sql":"SELECT 1"}}');
    await waitUntil(() => imported);
    await settled();

    assert.strictEqual(imported.get("query[sql]"), "SELECT 1");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/discourse-data-explorer/queries/12"
    );
  });

  // parity: plugin-data-explorer.browse-queries.import.refused
  test("says what is wrong with a file it can't import", async function (assert) {
    await importFile("not json");
    await waitFor(".dialog-body");
    assert
      .dom(".dialog-body")
      .hasText(i18n("explorer.import.unparseable_json"));
    await click(".dialog-footer .btn-primary");

    await importFile('{"name":"no query"}');
    await waitFor(".dialog-body");
    assert.dom(".dialog-body").hasText(i18n("explorer.import.wrong_json"));
    assert.strictEqual(imported, null);
  });

  // parity: plugin-data-explorer.browse-queries.reset-filters
  test("resetting clears the tags and the search", async function (assert) {
    await visit("/admin/plugins/discourse-data-explorer/queries?tags=default");
    pretender.get("/api/data-explorer/queries", (request) => {
      lastRequest = request;
      return response({ data: [] });
    });
    await fillIn(".d-filter-controls__input", "nothing");
    await click(".d-filter-controls__reset");

    assert.strictEqual(lastRequest.queryParams["filter[tag]"], undefined);
    assert.strictEqual(lastRequest.queryParams["filter[search]"], undefined);
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/discourse-data-explorer/queries"
    );
  });
});
