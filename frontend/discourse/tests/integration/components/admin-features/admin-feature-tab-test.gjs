import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const requestedNames = (query) =>
  [query["filter_names[]"] ?? query.filter_names].flat();

const setting = (name) => ({
  setting: name,
  description: `${name} description`,
  default: "",
  value: "",
  type: "string",
  category: "required",
});

module("Integration | Component | AdminFeatureTab", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) =>
      response({ site_settings: requestedNames(queryParams).map(setting) })
    );
  });

  test("shows common settings, with advanced ones behind a toggle", async function (assert) {
    const tab = { id: "logo", name: "Logo", hasSettings: true };
    const settings = {
      common: ["logo"],
      advanced: ["logo_small"],
      form: ["favicon"],
      legacy: ["old_logo"],
    };

    await render(
      <template>
        <AdminFeatureTab @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom("[data-setting='logo']").exists();
    assert.dom("[data-setting='logo_small']").doesNotExist();
    assert
      .dom(".admin-feature-tab__advanced-toggle")
      .hasText("Show 2 advanced settings");
    assert
      .dom(".admin-feature-tab__legacy")
      .includesText("1 legacy settings are hidden");

    await click(".admin-feature-tab__advanced-toggle");

    assert.dom("[data-setting='logo_small']").exists();
    assert.dom("[data-setting='favicon']").exists();
    assert
      .dom(".admin-feature-tab__advanced-toggle")
      .hasText("Hide 2 advanced settings");
  });

  test("links to today's page for what isn't a setting", async function (assert) {
    const tab = {
      id: "emoji",
      name: "Emoji",
      hasSettings: true,
      href: "/admin/customize/emojis",
    };
    const settings = { common: ["enable_emoji"] };

    await render(
      <template>
        <AdminFeatureTab @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-tab__page").hasText("Manage Emoji");
    assert
      .dom(".admin-feature-tab__page")
      .hasAttribute("href", "/admin/customize/emojis");
  });

  test("renders nothing extra for a tab with only common settings", async function (assert) {
    const tab = { id: "settings", name: "Settings", hasSettings: true };
    const settings = { common: ["title"] };

    await render(
      <template>
        <AdminFeatureTab @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert.dom(".admin-feature-tab__advanced").doesNotExist();
    assert.dom(".admin-feature-tab__legacy").doesNotExist();
  });
});
