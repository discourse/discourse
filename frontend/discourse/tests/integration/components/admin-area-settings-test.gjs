import { trackedObject } from "@ember/reactive/collections";
import { click, fillIn, findAll, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import I18n from "discourse-i18n";

const integerSetting = (name) => ({
  setting: name,
  description: "",
  type: "integer",
  value: "0",
  default: "0",
});

module("Integration | Component | AdminAreaSettings", function (hooks) {
  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [
          {
            setting: "silence_new_user_sensitivity",
            description:
              "The likelihood that a new user will be silenced based on spam flags",
            keywords: [],
            default: "3",
            value: "3",
            category: "spam",
            preview: null,
            secret: false,
            placeholder: null,
            mandatory_values: null,
            requires_confirmation: null,
            type: "enum",
            valid_values: [
              {
                name: "Disabled",
                value: 0,
              },
              {
                name: "Low",
                value: 9,
              },
              {
                name: "Medium",
                value: 6,
              },
              {
                name: "High",
                value: 3,
              },
            ],
            translate_names: false,
          },
          {
            setting: "num_users_to_silence_new_user",
            description:
              "If a new user's posts exceed the hide_post_sensitivity setting, and has spam flags from this many different users, hide all their posts and prevent future posting. 0 to disable.",
            keywords: [],
            default: "3",
            value: "4",
            category: "spam",
            preview: null,
            secret: false,
            placeholder: null,
            mandatory_values: null,
            requires_confirmation: null,
            type: "integer",
          },
        ],
      })
    );
  });
  setupRenderingTest(hooks);

  test("renders area settings and allows to filter", async function (assert) {
    const callback = () => {};
    await render(
      <template>
        <AdminAreaSettings
          @adminSettingsFilterChangedCallback={{callback}}
          @area="flags"
          @filter=""
        />
      </template>
    );

    assert.dom(".admin-site-settings-filter-controls").exists();
    assert.dom("[data-setting]").exists({ count: 2 });

    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "num"
    );
    assert.dom("[data-setting]").exists({ count: 1 });
  });

  test("groups unsectioned plugin settings under Other at the bottom", async function (assert) {
    const siteSettingsTranslations = I18n.lookup("admin.site_settings");
    const sections = sinon.stub(siteSettingsTranslations, "sections").value({
      ...siteSettingsTranslations.sections,
      test_general: "General",
      test_permissions: "Permissions",
    });
    const siteSettings = [
      ["test_first_ungrouped"],
      ["test_general_setting", "test_general"],
      ["test_second_ungrouped", ""],
      ["test_permissions_setting", "test_permissions"],
    ].map(([setting, section]) => ({
      setting,
      section,
      description: "",
      type: "integer",
      value: "0",
      default: "0",
    }));
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: siteSettings })
    );

    try {
      const callback = () => {};
      await render(
        <template>
          <AdminAreaSettings
            @adminSettingsFilterChangedCallback={{callback}}
            @plugin="test-plugin"
          />
        </template>
      );

      assert.deepEqual(
        findAll(
          ".admin-filtered-site-settings > [data-subheading], .admin-filtered-site-settings > [data-setting]"
        ).map(
          (element) => element.dataset.setting ?? element.textContent.trim()
        ),
        [
          "General",
          "test_general_setting",
          "Permissions",
          "test_permissions_setting",
          "Other",
          "test_first_ungrouped",
          "test_second_ungrouped",
        ],
        "named sections stay in order and Other contains the remaining settings"
      );

      await fillIn(
        ".admin-site-settings-filter-controls .d-filter-controls__input",
        "ungrouped"
      );
      assert
        .dom("[data-subheading]")
        .doesNotExist("section headings are hidden while filtering");
    } finally {
      sections.restore();
    }
  });

  test("renders an untitled list when every plugin setting is unsectioned", async function (assert) {
    const callback = () => {};
    await render(
      <template>
        <AdminAreaSettings
          @adminSettingsFilterChangedCallback={{callback}}
          @plugin="test-plugin"
        />
      </template>
    );

    assert
      .dom(".admin-filtered-site-settings > [data-setting]")
      .exists({ count: 2 }, "both settings render");
    assert
      .dom("[data-subheading]")
      .doesNotExist("the list has no section heading");
  });

  test("loads only the named settings when given @names", async function (assert) {
    let requested;
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) => {
      requested = [
        queryParams["filter_names[]"] ?? queryParams.filter_names,
      ].flat();
      return response({ site_settings: [] });
    });

    await render(
      <template><AdminAreaSettings @names={{array "title" "logo"}} /></template>
    );

    assert.deepEqual(requested, ["title", "logo"]);
  });

  test("says so when the settings can't load, and tries again", async function (assert) {
    pretender.get("/admin/config/site_settings.json", () => response(500, {}));
    await render(
      <template><AdminAreaSettings @names={{array "a"}} /></template>
    );
    assert.dom(".admin-load-error").exists();

    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [integerSetting("a")] })
    );
    await click(".admin-load-error .btn-primary");
    assert.dom("[data-setting='a']").exists();
  });

  test("loads other settings from scratch, also after a failure", async function (assert) {
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) => {
      const name = queryParams.filter_area;
      return name === "b"
        ? response(500, {})
        : response({ site_settings: [integerSetting(name)] });
    });
    const state = trackedObject({ area: "a" });
    await render(
      <template><AdminAreaSettings @area={{state.area}} /></template>
    );

    state.area = "b";
    await settled();
    assert.dom(".admin-load-error").exists();

    state.area = "c";
    await settled();
    assert.dom("[data-setting='c']").exists();
    assert.dom("[data-setting]").exists({ count: 1 });
  });
});
