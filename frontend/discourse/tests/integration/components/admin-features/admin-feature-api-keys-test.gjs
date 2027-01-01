import { find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureApiKeys from "discourse/admin/components/admin-feature-api-keys";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const FILTERED = { username: "bot" };

module("Integration | Component | AdminFeatureApiKeys", function (hooks) {
  setupRenderingTest(hooks);

  test("the header leaves adding a key to a list without any", async function (assert) {
    pretender.get("/admin/api/keys", () =>
      response({ keys: [], total_rows_keys: 0 })
    );

    await render(
      <template>
        <div class="header"></div>
        <AdminFeatureApiKeys />
      </template>
    );
    this.owner.lookup("service:page-header-actions").slot = find(".header");
    await settled();

    assert.dom(".header .admin-api-keys__add").doesNotExist();
    assert.dom(".admin-api_keys__add-api_key").exists();
  });

  test("the header has it when only the filter leaves none", async function (assert) {
    pretender.get("/admin/api/keys", () =>
      response({ keys: [], total_rows_keys: 0 })
    );

    await render(
      <template>
        <div class="header"></div>
        <AdminFeatureApiKeys @queryParams={{FILTERED}} />
      </template>
    );
    this.owner.lookup("service:page-header-actions").slot = find(".header");
    await settled();

    assert.dom(".header .admin-api-keys__add").exists();
    assert.dom(".admin-api_keys__add-api_key").doesNotExist();
  });
});
