import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import {
  acceptance,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const GENERATION_ID = "abc123";
const SAVED_SQL = "SELECT 1 AS saved_value";
const GENERATED_SQL = "SELECT 23 AS my_value";

acceptance("Edit Query - AI generation", function (needs) {
  needs.user();
  needs.settings({
    data_explorer_enabled: true,
    data_explorer_ai_queries_enabled: true,
    discourse_ai_enabled: true,
  });

  let previewParams;
  let updates;

  needs.hooks.beforeEach(() => {
    previewParams = null;
    updates = 0;
  });

  needs.pretender((server, helper) => {
    const query = {
      id: 2,
      sql: SAVED_SQL,
      name: "Saved query",
      description: "",
      param_info: [],
      group_ids: [],
      tags: ["custom"],
      automatic_tags: ["custom"],
      hidden: false,
      user_id: 1,
    };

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

    server.get("/admin/plugins/discourse-data-explorer/groups.json", () =>
      helper.response([])
    );

    server.get("/admin/plugins/discourse-data-explorer/schema.json", () =>
      helper.response({})
    );

    server.get("/admin/plugins/discourse-data-explorer/queries/tags.json", () =>
      helper.response([])
    );

    server.get("/admin/plugins/discourse-data-explorer/queries/2", () =>
      helper.response({ query })
    );

    server.put("/admin/plugins/discourse-data-explorer/queries/2", () => {
      updates += 1;
      return helper.response({ query: { ...query, sql: GENERATED_SQL } });
    });

    server.post(
      "/admin/plugins/discourse-data-explorer/queries/generate.json",
      () =>
        helper.response({ generation_id: GENERATION_ID, status: "generating" })
    );

    server.post(
      "/admin/plugins/discourse-data-explorer/queries/preview.json",
      (request) => {
        previewParams = new URLSearchParams(request.requestBody);
        return helper.response({
          success: true,
          errors: [],
          colrender: [],
          result_count: 1,
          columns: ["my_value"],
          rows: [[23]],
          duration: 1.2,
          default_limit: 1000,
        });
      }
    );
  });

  test("previews generated SQL without saving the query", async function (assert) {
    await visit("/admin/plugins/discourse-data-explorer/queries/2");
    await click(".query-results-modes input[value='table']");
    await fillIn("#query-ai-prompt-input", "show me a value");
    await click(".query-ai-prompt__regenerate");
    await publishToMessageBus(
      `/discourse-data-explorer/queries/ai-generation/${GENERATION_ID}`,
      { generation_id: GENERATION_ID, status: "complete", sql: GENERATED_SQL }
    );

    assert.strictEqual(
      previewParams.get("sql"),
      GENERATED_SQL,
      "the generated SQL is previewed"
    );
    assert
      .dom(".query-results")
      .includesText("23", "the preview results are shown");
    assert
      .dom(".query-ai-prompt__notice")
      .hasText(
        i18n("explorer.unsaved_result_notice"),
        "the results are marked as unsaved"
      );
    assert
      .dom(".query-run-split__primary")
      .hasText(i18n("explorer.saverun"), "saving is left to the admin");

    await click(".btn-discard-query");

    assert.strictEqual(updates, 0, "the query is never saved");
    assert
      .dom(".query-results")
      .doesNotExist("discarding removes the preview results");
    assert
      .dom(".query-ai-prompt__notice")
      .doesNotExist("discarding removes the notice");
  });
});
