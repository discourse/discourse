import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminSiteTexts from "discourse/admin/components/admin-site-texts";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminSiteTexts", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.available_locales = [{ name: "English", value: "en" }];
    this.siteSettings.default_locale = "en";
    this.requests = [];
    pretender.get("/admin/customize/site_texts", (request) => {
      this.requests.push(request.queryParams);
      return response({
        site_texts: [{ id: "site.test", value: "Test", overridden: false }],
        extras: { has_more: false },
      });
    });
  });

  test("searches with the filters in the query params", async function (assert) {
    const queryParams = { q: "Test", overridden: "true", locale: "en" };
    const noop = () => {};

    await render(
      <template>
        <AdminSiteTexts
          @onChangeQueryParams={{noop}}
          @queryParams={{queryParams}}
        />
      </template>
    );

    assert.strictEqual(this.requests[0].q, "Test");
    assert.strictEqual(this.requests[0].overridden, "true");
    assert.dom(".d-page-header").exists();
    assert.dom(".site-text").exists();
  });

  test("filter changes go to the caller", async function (assert) {
    const changes = [];
    const queryParams = {};
    const onChange = (params) => changes.push(params);

    await render(
      <template>
        <AdminSiteTexts
          @onChangeQueryParams={{onChange}}
          @queryParams={{queryParams}}
        />
      </template>
    );

    await fillIn(".site-text-search", "hello");
    await click(".d-filter-controls__toggle-filters");
    await click("#toggle-outdated");

    assert.deepEqual(changes, [{ q: "hello" }, { outdated: true }]);
  });
});
