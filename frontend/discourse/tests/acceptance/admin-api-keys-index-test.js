import { click, currentURL, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - API keys index", function (needs) {
  needs.user({ admin: true });

  test("a deep-linked site default filter survives pagination and sorting until cleared", async function (assert) {
    let query;
    pretender.get("/admin/api/keys", ({ queryParams }) => {
      query = queryParams;
      const key = { scope_mode: "global", truncated_key: "abcd" };
      if (!query.uses_default) {
        return response({
          keys: [{ ...key, id: 3, description: "Custom IP key" }],
          total_rows_keys: 1,
        });
      }
      return response({
        keys: [{ ...key, id: query.offset ? 2 : 1, ip_access: "restricted" }],
        total_rows_keys: 2,
        load_more_keys: query.offset
          ? null
          : "/admin/api/keys?offset=1&uses_default=true",
      });
    });

    await visit("/admin/api/keys?uses_default=true");
    assert.deepEqual(query, { uses_default: "true" }, "filters the first page");
    assert
      .dom(".admin-api_keys__filter")
      .includesText(
        i18n("admin.api_keys.filtered_by_uses_default"),
        "shows the active filter"
      );

    await click(".admin-api_keys__load-more");
    assert.deepEqual(
      query,
      { offset: "1", uses_default: "true" },
      "requests the next filtered page"
    );
    assert
      .dom(".admin-api_keys__items tbody tr")
      .exists({ count: 2 }, "appends the second key");

    const lastUsed = findAll(".admin-api_keys__sort-button").find((button) =>
      button.textContent.includes(i18n("admin.api.last_used"))
    );
    await click(lastUsed);
    assert.deepEqual(
      query,
      { order: "last_used_at", uses_default: "true" },
      "sorting resets pagination but keeps the filter"
    );

    await click(".admin-api_keys__filter a");
    assert.strictEqual(
      currentURL(),
      "/admin/api/keys?order=last_used_at",
      "clears the filter from the URL"
    );
    assert.deepEqual(query, { order: "last_used_at" }, "keeps only the sort");
    assert
      .dom(".admin-api_keys__items")
      .includesText("Custom IP key", "shows unfiltered results");
  });
});
