import { click, fillIn, render, select } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminAllSettings from "discourse/admin/components/admin-all-settings";
import { setupTabSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const setting = (name, value = "", def = "") => ({
  setting: name,
  description: `${name} description`,
  value,
  default: def,
  type: "string",
  category: "required",
});

const group = (key) => `[data-group='${key}']`;
const toggle = (key) => `${group(key)} .admin-all-settings__group-toggle`;
const texts = (selector) =>
  [...document.querySelectorAll(selector)].map((el) => el.textContent.trim());

module("Integration | Component | AdminAllSettings", function (hooks) {
  setupRenderingTest(hooks);
  setupTabSettings(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.admin_new_navigation = true;
    pretender.get("/admin/site_settings.json", () =>
      response({
        site_settings: [
          setting("logo"),
          setting("digest_logo"),
          setting("title_prettify", "true", "true"),
          setting("allow_uppercase_posts", "true", "false"),
        ],
      })
    );
  });

  test("shows only group headings until one is opened, Legacy last", async function (assert) {
    await render(<template><AdminAllSettings /></template>);

    assert.deepEqual(texts(".admin-all-settings__section-title"), [
      "Appearance",
      i18n("admin.new_navigation.all_settings.outside_features"),
    ]);
    assert.deepEqual(texts(".admin-all-settings__group-name"), [
      "Branding",
      i18n("admin.new_navigation.all_settings.legacy"),
    ]);
    assert.dom(".row.setting").doesNotExist();
    assert.dom(toggle("branding")).hasAria("expanded", "false");

    await click(toggle("branding"));

    assert.dom(toggle("branding")).hasAria("expanded", "true");
    assert.deepEqual(
      texts(`${group("branding")} [data-subheading]`),
      ["Logo", "Advanced"],
      "under the feature's tabs"
    );
    assert
      .dom("[data-subheading='advanced'] + [data-setting='digest_logo']")
      .exists();
    assert.dom(`${group("legacy")} .row.setting`).doesNotExist();

    await click(toggle("branding"));
    assert.dom(".row.setting").doesNotExist();
  });

  test("a filter shows the matching groups, open", async function (assert) {
    await render(<template><AdminAllSettings /></template>);

    await fillIn(".d-filter-controls__input", "prettify");

    assert.dom(".admin-all-settings__group").exists({ count: 1 });
    assert
      .dom(`${group("legacy")} [data-setting='title_prettify']`)
      .exists("finds legacy settings in Legacy");

    await fillIn(".d-filter-controls__input", "nothing");

    assert.dom(".admin-all-settings__group").doesNotExist();
    assert.dom(".admin-all-settings__empty").exists();
  });

  test("shows only the overridden ones, until the filters are reset", async function (assert) {
    await render(<template><AdminAllSettings /></template>);

    await select(".d-filter-controls__dropdown", "overridden");
    assert.dom(".row.setting").exists({ count: 1 });
    assert.dom("[data-setting='allow_uppercase_posts']").exists();

    await click(".d-filter-controls__reset");
    assert.dom(".admin-all-settings__group").exists({ count: 2 });
    assert.dom(".row.setting").doesNotExist();
  });

  test("says when the settings can't load, not that there are none", async function (assert) {
    pretender.get("/admin/site_settings.json", () => response(500, {}));
    await render(<template><AdminAllSettings /></template>);

    assert.dom(".admin-load-error").exists();
    assert.dom(".admin-all-settings__empty").doesNotExist();
  });

  test("filters from two characters", async function (assert) {
    await render(<template><AdminAllSettings /></template>);

    await fillIn(".d-filter-controls__input", "l");

    assert.dom(".admin-all-settings__group").exists({ count: 2 });
    assert.dom(".row.setting").doesNotExist();
    assert.dom(".admin-all-settings__bulk").doesNotExist();

    await fillIn(".d-filter-controls__input", "pr");

    assert.dom(".admin-all-settings__group").exists({ count: 1 });
    assert.dom(`${group("legacy")} [data-setting='title_prettify']`).exists();
  });

  test("expands and collapses all matches", async function (assert) {
    await render(<template><AdminAllSettings /></template>);
    assert.dom(".admin-all-settings__bulk").doesNotExist();

    await fillIn(".d-filter-controls__input", "o");
    await fillIn(".d-filter-controls__input", "logo");
    await click(".admin-all-settings__collapse-all");

    assert.dom(".row.setting").doesNotExist();
    assert.dom(toggle("branding")).hasAria("expanded", "false");

    await click(".admin-all-settings__expand-all");
    assert.dom(`${group("branding")} [data-setting='logo']`).exists();

    await click(toggle("branding"));
    assert.dom(".row.setting").doesNotExist("toggles one group too");
  });

  test("reports the filter, so the page keeps it in the URL", async function (assert) {
    const onChangeFilter = (filter) => assert.step(filter);
    await render(
      <template>
        <AdminAllSettings
          @initialFilter="logo"
          @onChangeFilter={{onChangeFilter}}
        />
      </template>
    );
    await fillIn(".d-filter-controls__input", "prettify");

    assert.verifySteps(["logo", "prettify"]);
  });

  test("opens on the feature of the tab it came from", async function (assert) {
    await render(
      <template><AdminAllSettings @tab="branding/logo" /></template>
    );

    assert.dom(".admin-all-settings__group").exists({ count: 1 });
    assert.dom(`${group("branding")} [data-setting='logo']`).exists();
    assert
      .dom("[data-setting='digest_logo']")
      .doesNotExist("on the feature's Advanced tab");
  });
});
