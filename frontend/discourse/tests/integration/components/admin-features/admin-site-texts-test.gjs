import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminSiteTexts from "discourse/admin/components/admin-site-texts";
import { TabQueryParams } from "discourse/tests/helpers/admin-ia-helpers";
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

  test("embedded, filter changes go to the caller", async function (assert) {
    const changes = [];
    const queryParams = {};
    const onChange = (params) => changes.push(params);

    await render(
      <template>
        <AdminSiteTexts
          @embedded={{true}}
          @onChangeQueryParams={{onChange}}
          @queryParams={{queryParams}}
        />
      </template>
    );
    assert.dom(".d-page-header").doesNotExist("the tab has the header");
    assert.dom(".d-page-subheader .btn").exists("Reseed stays available");

    await fillIn(".site-text-search", "hello");
    await click(".d-filter-controls__toggle-filters");
    await click("#toggle-outdated");

    assert.deepEqual(changes, [{ q: "hello" }, { outdated: true }]);
  });

  test("a failed search says so", async function (assert) {
    pretender.get("/admin/customize/site_texts", () => response(500, {}));
    const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");
    const queryParams = {};
    await render(
      <template><AdminSiteTexts @queryParams={{queryParams}} /></template>
    );

    assert.true(alert.calledOnce);
  });

  // parity: site-texts.filter.untranslated
  test("languages other than English can be filtered by untranslated texts", async function (assert) {
    this.siteSettings.admin_allow_filter_untranslated_text = true;
    const changes = [];
    const onChange = (params) => changes.push(params);
    const english = { locale: "en" };
    const french = { locale: "fr" };

    await render(
      <template>
        <AdminSiteTexts @embedded={{true}} @queryParams={{english}} />
      </template>
    );
    await click(".d-filter-controls__toggle-filters");
    assert.dom("#toggle-outdated").exists();
    assert.dom("#toggle-untranslated").doesNotExist();

    await render(
      <template>
        <AdminSiteTexts
          @embedded={{true}}
          @onChangeQueryParams={{onChange}}
          @queryParams={{french}}
        />
      </template>
    );
    await click(".d-filter-controls__toggle-filters");
    await click("#toggle-untranslated");
    assert.deepEqual(changes, [{ untranslated: true }]);
  });

  // parity: site-texts.filter.only-selected-locale
  test("can show only texts translated in the selected language", async function (assert) {
    const params = new TabQueryParams({ locale: "fr" });

    await render(
      <template>
        <AdminSiteTexts
          @embedded={{true}}
          @onChangeQueryParams={{params.change}}
          @queryParams={{params.values}}
        />
      </template>
    );
    await click(".d-filter-controls__toggle-filters");
    await click("#toggle-only-locale");

    assert.true(params.values.onlySelectedLocale);
    assert.strictEqual(this.requests.at(-1).only_selected_locale, "true");
  });
});
