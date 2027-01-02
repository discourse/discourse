import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureApiKeys from "discourse/admin/components/admin-feature-api-keys";
import { TabQueryParams } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureApiKeys", function (hooks) {
  setupRenderingTest(hooks);

  test("lists keys, sorting through the tab's query params", async function (assert) {
    pretender.get("/admin/api/keys", ({ queryParams }) => {
      assert.step(`${queryParams.order ?? "default"} ${queryParams.asc ?? ""}`);
      return response({
        keys: [{ id: 1, scope_mode: "global", truncated_key: "abcd" }],
        total_rows_keys: 1,
      });
    });

    const params = new TabQueryParams();
    await render(
      <template>
        <AdminFeatureApiKeys
          @onChangeQueryParams={{params.change}}
          @queryParams={{params.values}}
        />
      </template>
    );
    assert.dom(".admin-api_keys__items").exists();

    await click(".admin-api_keys__sort-button");
    assert.verifySteps(["default ", "created_at true"]);
    assert.deepEqual(params.values, { order: "created_at", asc: "true" });
  });

  test("loads filtered by the query params until Show all", async function (assert) {
    pretender.get("/admin/api/keys", ({ queryParams }) => {
      assert.step(queryParams.username ?? "all");
      return response({
        keys: [{ id: 1, scope_mode: "global", truncated_key: "abcd" }],
        total_rows_keys: 1,
      });
    });

    const params = new TabQueryParams({
      username: "bot",
      order: "last_used_at",
    });
    await render(
      <template>
        <AdminFeatureApiKeys
          @onChangeQueryParams={{params.change}}
          @queryParams={{params.values}}
        />
      </template>
    );
    assert.dom(".admin-api_keys__filter").includesText("bot");

    await click(".admin-api_keys__show-all");
    assert.verifySteps(["bot", "all"]);
    assert.dom(".admin-api_keys__filter").doesNotExist();
    assert.strictEqual(params.values.username, null);
    assert.strictEqual(params.values.order, "last_used_at", "keeps the sort");
  });

  test("an empty list shows its add action once", async function (assert) {
    pretender.get("/admin/api/keys", () =>
      response({ keys: [], total_rows_keys: 0 })
    );

    await render(<template><AdminFeatureApiKeys /></template>);

    assert.dom(".admin-api_keys__add-api_key").exists();
    assert.dom(".d-page-subheader").doesNotExist();
  });

  test("an empty filtered list keeps the subheader's add action", async function (assert) {
    pretender.get("/admin/api/keys", () =>
      response({ keys: [], total_rows_keys: 0 })
    );

    const params = new TabQueryParams({ username: "bot" });
    await render(
      <template>
        <AdminFeatureApiKeys @queryParams={{params.values}} />
      </template>
    );

    assert.dom(".admin-config-area-empty-list__cta-button").doesNotExist();
    assert.dom(".d-page-subheader .btn-primary").exists();
  });
});
