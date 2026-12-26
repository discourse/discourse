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
    assert.strictEqual(
      currentURL(),
      "/admin/features/api-keys/api-keys?uses_default=true",
      "opens the API keys tab with the filter"
    );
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

    await click(".admin-api_keys__show-all");
    assert.strictEqual(
      currentURL(),
      "/admin/features/api-keys/api-keys?order=last_used_at",
      "clears the filter from the URL"
    );
    assert.deepEqual(query, { order: "last_used_at" }, "keeps only the sort");
    assert
      .dom(".admin-api_keys__items")
      .includesText("Custom IP key", "shows unfiltered results");
  });

  test("revoking a key reloads the first page of the site default filter", async function (assert) {
    const key = { scope_mode: "global", truncated_key: "abcd" };
    let keys = [
      { ...key, id: 1, description: "First active key" },
      { ...key, id: 2, description: "Next active key" },
    ];
    const filters = "uses_default=true&order=last_used_at&asc=true";
    let query;

    pretender.get("/admin/api/keys", ({ queryParams }) => {
      query = queryParams;
      const offset = Number(query.offset ?? 0);
      return response({
        keys: keys.slice(offset, offset + 1),
        total_rows_keys: keys.length,
        load_more_keys:
          offset + 1 < keys.length
            ? `/admin/api/keys?offset=${offset + 1}&${filters}`
            : null,
      });
    });
    pretender.post("/admin/api/keys/1/revoke", () => {
      const [revoked, ...remaining] = keys;
      keys = remaining;
      return response({
        api_key: { ...revoked, revoked_at: "2026-01-01T00:00:00Z" },
      });
    });

    const row = ".admin-api_keys__items tbody tr";
    await visit(`/admin/api/keys?${filters}`);
    assert.dom(row).exists({ count: 1 }, "only one key fits on the first page");
    assert.dom(row).includesText("First active key", "shows the first key");
    assert.dom(".admin-api_keys__load-more").exists("has another page");

    await click(`${row} .api_key-menu-trigger`);
    query = null;
    await click(".api_key-menu-content .btn-danger");

    assert.deepEqual(
      query,
      { uses_default: "true", order: "last_used_at", asc: "true" },
      "re-requests the first page with the same filter and sort"
    );
    assert.dom(row).exists({ count: 1 }, "replaces the old page");
    assert
      .dom(row)
      .includesText("Next active key", "shows the next active key");
    assert
      .dom(row)
      .doesNotIncludeText("First active key", "removes the revoked key");
    assert
      .dom(".admin-api_keys__load-more")
      .doesNotExist("has no remaining pages");
    assert.dom(".api_key-menu-content").doesNotExist("closes the revoke menu");
  });

  // parity: api-keys.list.restore
  // parity: api-keys.list.revoke.refused
  test("restores a key from the list, and says why one can't be revoked", async function (assert) {
    const key = {
      id: 1,
      scope_mode: "global",
      truncated_key: "abcd",
      description: "Old key",
      revoked_at: "2026-01-01T00:00:00Z",
    };
    pretender.get("/admin/api/keys", () =>
      response({ keys: [key], total_rows_keys: 1 })
    );
    pretender.post("/admin/api/keys/1/undo-revoke", () =>
      response({ api_key: { ...key, revoked_at: null } })
    );
    pretender.post("/admin/api/keys/1/revoke", () =>
      response(422, { errors: ["Not that one"] })
    );
    const row = ".admin-api_keys__items tbody tr";

    await visit("/admin/api/keys");
    assert.dom(row).includesText(i18n("admin.api.revoked"));
    await click(`${row} .api_key-menu-trigger`);
    await click(".api_key-menu-content li:first-child .btn");
    assert.dom(row).doesNotIncludeText(i18n("admin.api.revoked"));

    await click(`${row} .api_key-menu-trigger`);
    await click(".api_key-menu-content .btn-danger");
    assert.dom(".dialog-body").includesText("Not that one");
    assert.dom(row).doesNotIncludeText(i18n("admin.api.revoked"));
  });
});
