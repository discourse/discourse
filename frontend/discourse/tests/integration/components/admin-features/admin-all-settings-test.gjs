import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminAllSettings from "discourse/admin/components/admin-all-settings";
import PreloadStore from "discourse/lib/preload-store";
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
const subheadings = () =>
  [...document.querySelectorAll("[data-subheading]")].map((h) =>
    h.textContent.trim()
  );

const headingLevels = () =>
  [...document.querySelectorAll("h1, h2, h3, h4, h5")].map((h) =>
    Number(h.ariaLevel ?? h.tagName[1])
  );

module("Integration | Component | AdminAllSettings", function (hooks) {
  setupRenderingTest(hooks);
  setupTabSettings(hooks);

  hooks.beforeEach(function () {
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

    assert.deepEqual(
      [...document.querySelectorAll(".admin-all-settings__section-title")].map(
        (h) => h.textContent.trim()
      ),
      [
        "Appearance",
        i18n("admin.new_navigation.all_settings.outside_features"),
      ],
      "groups outside the features sit under Other"
    );
    assert.dom(".admin-all-settings__group").exists({ count: 2 });
    assert
      .dom(
        ".admin-all-settings__section:last-child .admin-all-settings__group:last-child"
      )
      .hasAttribute("data-group", "legacy");
    assert
      .dom(`${toggle("legacy")} .admin-all-settings__group-count`)
      .hasText(
        i18n("admin.new_navigation.all_settings.setting_count", { count: 2 })
      );
    assert.dom(".row.setting").doesNotExist();
    assert.dom(toggle("logo")).hasAria("expanded", "false");

    await click(toggle("logo"));

    assert.dom(toggle("logo")).hasAria("expanded", "true");
    assert.dom(`${group("logo")} [data-setting='logo']`).exists();
    assert.dom(`${group("legacy")} .row.setting`).doesNotExist();

    await click(toggle("logo"));
    assert.dom(".row.setting").doesNotExist();
  });

  test("a filter shows the matching groups, open", async function (assert) {
    await render(<template><AdminAllSettings /></template>);

    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "prettify"
    );

    assert.dom(".admin-all-settings__group").exists({ count: 1 });
    assert
      .dom(`${group("legacy")} [data-setting='title_prettify']`)
      .exists("finds legacy settings in Legacy");

    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "nothing"
    );

    assert.dom(".admin-all-settings__group").doesNotExist();
    assert.dom(".admin-all-settings__empty").exists();
  });

  test("says when the settings can't load, not that there are none", async function (assert) {
    pretender.get("/admin/site_settings.json", () => response(500, {}));
    await render(<template><AdminAllSettings /></template>);

    assert.dom(".admin-load-error").exists();
    assert.dom(".admin-all-settings__empty").doesNotExist();
  });

  test("filters from two characters", async function (assert) {
    await render(<template><AdminAllSettings /></template>);

    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "l"
    );

    assert.dom(".admin-all-settings__group").exists({ count: 2 });
    assert.dom(".row.setting").doesNotExist();
    assert.dom(".admin-all-settings__bulk").doesNotExist();

    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "pr"
    );

    assert.dom(".admin-all-settings__group").exists({ count: 1 });
    assert.dom(`${group("legacy")} [data-setting='title_prettify']`).exists();
  });

  test("reports the filter, so the page keeps it in the URL", async function (assert) {
    let reported;
    const onChangeFilter = (filter) => (reported = filter);
    await render(
      <template>
        <AdminAllSettings
          @initialFilter="logo"
          @onChangeFilter={{onChangeFilter}}
        />
      </template>
    );

    assert
      .dom(".admin-site-settings-filter-controls .d-filter-controls__input")
      .hasValue("logo", "restores the filter from the URL");
    assert.dom(`${group("logo")} [data-setting='logo']`).exists();

    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "prettify"
    );
    assert.strictEqual(reported, "prettify");
  });

  test("expands and collapses all matches", async function (assert) {
    await render(<template><AdminAllSettings /></template>);
    assert.dom(".admin-all-settings__bulk").doesNotExist();

    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "o"
    );
    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "logo"
    );
    await click(".admin-all-settings__collapse-all");

    assert.dom(".row.setting").doesNotExist();
    assert.dom(toggle("logo")).hasAria("expanded", "false");

    await click(".admin-all-settings__expand-all");
    assert.dom(`${group("logo")} [data-setting='logo']`).exists();

    await click(toggle("logo"));
    assert.dom(".row.setting").doesNotExist("toggles one group too");
  });

  test("opens on the feature of the tab it came from", async function (assert) {
    await render(<template><AdminAllSettings @tab="logo/logo" /></template>);

    assert.dom(".admin-all-settings__group").exists({ count: 1 });
    assert.dom(`${group("logo")} [data-setting='logo']`).exists();
    assert
      .dom(`${group("logo")} [data-setting='digest_logo']`)
      .doesNotExist("on the feature's Advanced tab");
    assert
      .dom(".admin-all-settings__back.back-button")
      .includesText("Logo", "BackButton, named after the feature");
  });

  test("a feature's settings sit under its tabs, then Advanced; legacy ones in Legacy", async function (assert) {
    PreloadStore.store("adminTabSettings", {
      "about-your-site/community": { common: ["title"] },
      "about-your-site/legal": { common: ["tos_url"] },
      "about-your-site/site-admin": {
        common: ["global_notice"],
        advanced: ["svg_icon_subset"],
        legacy: ["old_about"],
      },
    });
    pretender.get("/admin/site_settings.json", () =>
      response({
        site_settings: [
          "old_about",
          "svg_icon_subset",
          "global_notice",
          "tos_url",
          "title",
        ].map((name) => setting(name)),
      })
    );

    await render(<template><AdminAllSettings /></template>);

    assert.dom(".admin-all-settings__group").exists({ count: 2 });
    await click(toggle("about-your-site"));

    assert.deepEqual(subheadings(), [
      "Community",
      "Legal",
      "Site admin",
      "Advanced",
    ]);
    assert
      .dom("[data-subheading='advanced'] + [data-setting='svg_icon_subset']")
      .exists();
    assert.deepEqual(
      headingLevels(),
      [2, 3, 4, 4, 4, 4, 2, 3],
      "section, feature and tab headings nest"
    );

    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "about"
    );

    assert.dom(".admin-all-settings__group").exists({ count: 1 });
    assert.deepEqual(
      subheadings(),
      ["About your site"],
      "Legacy names the feature a setting belongs to"
    );
  });
});
