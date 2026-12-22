import { tracked } from "@glimmer/tracking";
import {
  click,
  fillIn,
  find,
  render,
  select,
  settled,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminConfigAreasAboutContactInformation from "discourse/admin/components/admin-config-area-cards/about/contact-information";
import AdminConfigAreasAboutExtraGroups from "discourse/admin/components/admin-config-area-cards/about/extra-groups";
import AdminConfigAreasAboutTranslatableGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/translatable-general-settings";
import AdminSettingsForm from "discourse/admin/components/admin-settings-form";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

const SETTINGS = [
  { setting: "max_likes_per_day", type: "integer", value: "50" },
  { setting: "allow_restore", type: "bool", value: "false" },
  { setting: "ga_universal_tracking_code", type: "string", value: "" },
].map((setting) => ({ ...setting, humanized_name: setting.setting }));

function stubSiteSettings(settings) {
  pretender.get("/admin/config/site_settings.json", () =>
    response({ site_settings: settings })
  );
}

const ABOUT_SETTINGS = [
  { setting: "title", type: "string", value: "My forum" },
  { setting: "site_description", type: "string", value: "" },
  { setting: "extended_site_description", type: "string", value: "" },
  { setting: "about_page_extra_groups", type: "group_list", value: "10" },
  {
    setting: "about_page_extra_groups_order",
    type: "enum",
    value: "alphabetically",
    choices: ["alphabetically", "order of creation"],
  },
  { setting: "about_page_hidden_groups", type: "group_list", value: "" },
  { setting: "community_owner", type: "string", value: "" },
  { setting: "site_contact_group_name", type: "group", value: "11" },
].map((setting) => ({ ...setting, humanized_name: setting.setting }));

const SAVE = ".d-floating-control-bar .btn-primary";
const DISCARD = ".d-floating-control-bar .btn-default";

module("Integration | Component | AdminSettingsForm", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner
      .lookup("service:site")
      .set("user_themes", [{ theme_id: 5, default: true, name: "Horizon" }]);
    stubSiteSettings(SETTINGS);
    this.names = SETTINGS.map(({ setting }) => setting);
    this.groups = [
      {
        id: "general",
        heading: "admin.config_areas.about.general_settings",
        settings: ["max_likes_per_day"],
      },
    ];
  });

  test("puts grouped settings in titled cards and the rest in a last card", async function (assert) {
    await render(
      <template>
        <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
      </template>
    );

    assert
      .dom(".admin-settings-form__card .admin-config-area-card__title")
      .hasText("General settings");
    assert.dom(".admin-settings-form__card").exists({ count: 2 });
    assert
      .dom("[data-group='general'] [data-name='max_likes_per_day']")
      .exists();
    assert
      .dom(
        ".admin-settings-form__card:last-of-type [data-name='allow_restore']"
      )
      .exists();
    assert
      .dom(".admin-config-area-card__toggle-button")
      .doesNotExist("cards are static, never collapsible");
    assert
      .dom(".form-kit__container-optional")
      .doesNotExist("fields aren't marked (optional)");
  });

  test("a short value keeps a compact control under a full-width label", async function (assert) {
    await render(
      <template><AdminSettingsForm @names={{this.names}} /></template>
    );

    assert.dom("[data-name='max_likes_per_day']").hasClass("--medium");
    assert
      .dom("[data-name='max_likes_per_day'] .form-kit__container-title")
      .hasClass("--max");
    assert.dom("[data-name='ga_universal_tracking_code']").hasClass("--max");
    assert
      .dom(
        "[data-name='ga_universal_tracking_code'] .form-kit__container-title"
      )
      .doesNotHaveClass("--max", "a full-width control sets no label width");
  });

  test("cards fill the form and space their fields like FormKit", async function (assert) {
    await render(
      <template>
        <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
      </template>
    );

    const card = find("[data-group='general']");
    const content = card.querySelector(".admin-config-area-card__content");
    const form = find(".admin-settings-form");
    assert.strictEqual(
      card.getBoundingClientRect().width,
      form.getBoundingClientRect().width,
      "a card is as wide as the form, not its widest control"
    );
    assert.strictEqual(getComputedStyle(content).display, "flex");
    assert.strictEqual(
      getComputedStyle(content).rowGap,
      getComputedStyle(form).rowGap,
      "fields are spaced like the form's own"
    );
  });

  test("loads the new settings when it moves to another tab's", async function (assert) {
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) => {
      const requested = [
        queryParams["filter_names[]"] ?? queryParams.filter_names,
      ].flat();
      return response({
        site_settings: SETTINGS.filter(({ setting }) =>
          requested.includes(setting)
        ),
      });
    });
    const names = tracked(["max_likes_per_day"]);
    await render(
      <template><AdminSettingsForm @names={{names.value}} /></template>
    );

    names.value = ["allow_restore"];
    await settled();

    assert.dom("[data-name='allow_restore']").exists();
    assert.dom("[data-name='max_likes_per_day']").doesNotExist();
  });

  test("another tab's settings load after a tab's couldn't", async function (assert) {
    pretender.get("/admin/config/site_settings.json", () => response(500, {}));
    const names = tracked(["max_likes_per_day"]);
    await render(
      <template><AdminSettingsForm @names={{names.value}} /></template>
    );
    assert.dom(".admin-load-error").exists();

    stubSiteSettings(
      SETTINGS.filter(({ setting }) => setting === "allow_restore")
    );
    names.value = ["allow_restore"];
    await settled();

    assert.dom(".admin-load-error").doesNotExist();
    assert.dom("[data-name='allow_restore']").exists();
  });

  test("loads another tab's settings when it moves before a tab's are there", async function (assert) {
    const withSetting = (name) =>
      response({
        site_settings: SETTINGS.filter(({ setting }) => setting === name),
      });
    let answer;
    pretender.get(
      "/admin/config/site_settings.json",
      () => new Promise((resolve) => (answer = resolve))
    );
    const names = tracked(["max_likes_per_day"]);
    const rendered = render(
      <template><AdminSettingsForm @names={{names.value}} /></template>
    );
    await waitUntil(() => answer);

    pretender.get("/admin/config/site_settings.json", () =>
      withSetting("allow_restore")
    );
    names.value = ["allow_restore"];
    answer(withSetting("max_likes_per_day"));
    await rendered;
    await settled();

    assert.dom("[data-name='allow_restore']").exists();
  });

  test("a setting edited in its own editor keeps its row and Edit button", async function (assert) {
    stubSiteSettings([
      {
        setting: "dsa_community_rules",
        humanized_name: "dsa_community_rules",
        type: "objects",
        value: "[]",
        schema: { name: "Community rule", properties: {} },
      },
    ]);

    await render(
      <template>
        <AdminSettingsForm @names={{array "dsa_community_rules"}} />
      </template>
    );

    assert
      .dom(".admin-settings-form__card [data-setting='dsa_community_rules']")
      .exists();
    assert
      .dom("[data-setting='dsa_community_rules'] .setting-value-edit-button")
      .exists();
    assert.dom("[data-name='dsa_community_rules']").doesNotExist();
  });

  test("a themeable or server-locked setting can't be edited", async function (assert) {
    stubSiteSettings([
      { ...SETTINGS[0], themeable: true },
      { ...SETTINGS[1], disabled: true },
      SETTINGS[2],
    ]);

    await render(
      <template><AdminSettingsForm @names={{this.names}} /></template>
    );

    assert.dom("[data-name='max_likes_per_day'] input").isDisabled();
    assert.dom("[data-name='allow_restore'] input").isDisabled();
    assert
      .dom("[data-name='ga_universal_tracking_code'] input")
      .isNotDisabled();
  });

  test("a card's own component renders other settings as the cards do", async function (assert) {
    stubSiteSettings([{ ...SETTINGS[1], disabled: true }]);
    const OwnFields = <template>
      <p class="own-field">Own</p>
      {{#each @settings as |setting|}}
        <@field @setting={{setting}} />
      {{/each}}
    </template>;
    const groups = [
      {
        heading: "admin.config_areas.about.general_settings",
        settings: ["allow_restore"],
        component: OwnFields,
      },
    ];

    await render(
      <template>
        <AdminSettingsForm
          @groups={{groups}}
          @names={{array "allow_restore"}}
        />
      </template>
    );

    assert.dom(".admin-settings-form__card .own-field").exists();
    assert.dom("[data-name='allow_restore'] input").isDisabled();
  });

  test("saves the changed settings from the Save bar, in one request", async function (assert) {
    const bodies = [];
    pretender.put("/admin/site_settings/bulk_update.json", (request) => {
      bodies.push(new URLSearchParams(request.requestBody));
      return response({});
    });

    await render(
      <template>
        <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
      </template>
    );
    await fillIn("input[name='max_likes_per_day']", "80");
    await click("[data-name='allow_restore'] input");
    await click(SAVE);

    assert.strictEqual(bodies.length, 1, "one request");
    assert.strictEqual(
      bodies[0].get("settings[max_likes_per_day][value]"),
      "80"
    );
    assert.strictEqual(bodies[0].get("settings[allow_restore][value]"), "true");
    assert.false(
      bodies[0].has("settings[ga_universal_tracking_code][value]"),
      "only changed settings are sent"
    );
    assert.dom(SAVE).doesNotExist("nothing left to save");
  });

  test("undoing an edit leaves nothing to save", async function (assert) {
    await render(
      <template><AdminSettingsForm @names={{this.names}} /></template>
    );
    await fillIn("input[name='max_likes_per_day']", "80");
    assert.dom(SAVE).exists();

    await fillIn("input[name='max_likes_per_day']", "50");
    assert.dom(SAVE).doesNotExist();
  });

  test("editing keeps the same field in place", async function (assert) {
    await render(
      <template>
        <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
      </template>
    );
    const input = find("input[name='max_likes_per_day']");
    await fillIn(input, "80");

    assert.strictEqual(find("input[name='max_likes_per_day']"), input);
    assert.dom(SAVE).exists();
  });

  test("discarding puts the saved value back in the form", async function (assert) {
    await render(
      <template>
        <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
      </template>
    );
    await fillIn("input[name='max_likes_per_day']", "80");
    await click(DISCARD);

    assert.dom("input[name='max_likes_per_day']").hasValue("50");
    assert.dom(SAVE).doesNotExist();
  });

  test("keeps the edit when the save fails", async function (assert) {
    pretender.put("/admin/site_settings/bulk_update.json", () =>
      response(422, { errors: ["max_likes_per_day: too many"] })
    );

    await render(
      <template>
        <DialogHolder />
        <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
      </template>
    );
    await fillIn("input[name='max_likes_per_day']", "80");
    await click(SAVE);

    assert.dom(".dialog-body").includesText("too many");
    assert.dom("input[name='max_likes_per_day']").hasValue("80");
  });

  test("a required setting isn't saved while empty", async function (assert) {
    stubSiteSettings([
      {
        setting: "title",
        humanized_name: "title",
        type: "string",
        value: "My forum",
      },
    ]);
    const groups = [
      {
        heading: "admin.config_areas.about.general_settings",
        settings: ["title"],
        required: ["title"],
      },
    ];

    await render(
      <template>
        <AdminSettingsForm @groups={{groups}} @names={{array "title"}} />
      </template>
    );
    await fillIn("input[name='title']", "");

    assert.dom(SAVE).doesNotExist();
  });

  test("a hidden dependent shows once its parent's unsaved value allows it", async function (assert) {
    stubSiteSettings(
      [
        {
          setting: "content_localization_enabled",
          type: "bool",
          value: "false",
        },
        {
          setting: "content_localization_supported_locales",
          type: "string",
          value: "",
          depends_on: ["content_localization_enabled"],
          depends_behavior: "hidden",
        },
      ].map((setting) => ({ ...setting, humanized_name: setting.setting }))
    );
    const names = [
      "content_localization_enabled",
      "content_localization_supported_locales",
    ];

    await render(<template><AdminSettingsForm @names={{names}} /></template>);

    assert
      .dom("[data-name='content_localization_supported_locales']")
      .doesNotExist("hidden until its parent is on");

    await click("[data-name='content_localization_enabled'] input");

    assert.dom("[data-name='content_localization_supported_locales']").exists();
  });

  test("an inline dependent follows its parent, in the parent's card", async function (assert) {
    stubSiteSettings([
      {
        setting: "default_homepage",
        type: "enum",
        value: "latest",
        valid_values: [
          { name: "Latest", value: "latest" },
          { name: "Chat", value: "chat" },
        ],
      },
      { setting: "short_title", type: "string", value: "" },
      {
        setting: "homepage_channel",
        type: "string",
        value: "",
        depends_on: ["default_homepage"],
        depends_on_values: { default_homepage: ["chat"] },
        depends_behavior: "hidden",
        dependent_setting_display: "inline",
      },
    ]);
    this.names = ["default_homepage", "short_title", "homepage_channel"];
    this.groups = [
      {
        id: "general",
        heading: "admin.config_areas.about.general_settings",
        settings: ["default_homepage", "short_title"],
      },
    ];
    await render(
      <template>
        <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
      </template>
    );
    const fields = () =>
      [...document.querySelectorAll("[data-group='general'] [data-name]")].map(
        (field) => field.dataset.name
      );

    assert.dom(".admin-settings-form__card").exists({ count: 1 });
    assert.deepEqual(fields(), ["default_homepage", "short_title"]);

    await select("[data-name='default_homepage'] select", "chat");

    assert.deepEqual(fields(), [
      "default_homepage",
      "homepage_channel",
      "short_title",
    ]);
  });

  test("a changed setting links to its history", async function (assert) {
    stubSiteSettings([{ ...SETTINGS[0], has_history: true }, SETTINGS[1]]);

    await render(
      <template>
        <AdminSettingsForm
          @names={{array "max_likes_per_day" "allow_restore"}}
        />
      </template>
    );

    assert
      .dom("[data-name='max_likes_per_day'] .admin-settings-form__history")
      .hasAttribute("href", /staff_action_logs.*max_likes_per_day/);
    assert
      .dom("[data-name='allow_restore'] .admin-settings-form__history")
      .doesNotExist();
  });

  test("a setting shows the settings list's notices", async function (assert) {
    stubSiteSettings([
      { ...SETTINGS[0], themeable: true },
      {
        ...SETTINGS[1],
        depends_on: ["login_required"],
        depends_on_humanized_names: ["Login required"],
      },
      {
        ...SETTINGS[2],
        upcoming_change_default_override_metadata: {
          change_setting_name: "enable_simple_forms",
        },
      },
    ]);

    await render(
      <template><AdminSettingsForm @names={{this.names}} /></template>
    );

    assert
      .dom("[data-name='max_likes_per_day'] .setting-theme-warning__text")
      .includesText("Horizon", "a themeable setting names its theme");
    assert
      .dom("[data-name='allow_restore'] .setting-depends-on-notice__text a")
      .hasText("Login required", "a dependent links to its parent")
      .hasAttribute("href", /filter=login_required/);
    assert
      .dom(
        "[data-name='ga_universal_tracking_code'] .setting-upcoming-change-warning__text a"
      )
      .hasAttribute("href", /enable_simple_forms/);
    assert
      .dom("[data-name='max_likes_per_day'] .setting-depends-on-notice")
      .doesNotExist("only dependents name their parents");
  });

  test("turning a parent off names its dependents and mutes the shown ones", async function (assert) {
    stubSiteSettings(
      [
        {
          setting: "enable_form_templates",
          type: "bool",
          value: "true",
          dependents: [
            { setting: "show_preview", humanized_name: "Show preview" },
            { setting: "max_length", humanized_name: "Max length" },
          ],
        },
        {
          setting: "show_preview",
          type: "string",
          value: "on",
          depends_on: ["enable_form_templates"],
          depends_on_humanized_names: ["Enable form templates"],
        },
      ].map((setting) => ({ ...setting, humanized_name: setting.setting }))
    );
    const names = ["enable_form_templates", "show_preview"];

    await render(<template><AdminSettingsForm @names={{names}} /></template>);

    assert
      .dom("[data-name='show_preview']")
      .doesNotHaveClass("--not-in-effect");
    assert.dom(".setting-depends-on-notice").doesNotExist();
    assert.dom(".setting-dependents-notice").doesNotExist();

    await click("[data-name='enable_form_templates'] input");

    assert
      .dom("[data-name='enable_form_templates'] .setting-dependents-notice")
      .hasText(
        "Show preview and Max length won't apply until this is back on. Their values are kept."
      );

    assert
      .dom("[data-name='show_preview']")
      .hasClass("--not-in-effect")
      .doesNotHaveAttribute("data-disabled");
    assert
      .dom("[data-name='show_preview'] .setting-depends-on-notice a")
      .hasText("Enable form templates");
    assert.dom("[data-name='show_preview'] input").isNotDisabled();
  });

  test("a setting waits for the job that applies it to existing records", async function (assert) {
    const channel = "/site_setting/default_categories_test/process";
    stubSiteSettings([
      { setting: "default_categories_test", type: "string", value: "" },
      SETTINGS[2],
    ]);

    const names = ["default_categories_test", "ga_universal_tracking_code"];

    await render(<template><AdminSettingsForm @names={{names}} /></template>);

    const field = "[data-name='default_categories_test']";
    assert.dom(`${field} .desc.site-setting`).doesNotExist();
    assert.dom(`${field} input`).isNotDisabled();

    await publishToMessageBus(channel, { status: "enqueued" });
    assert
      .dom(`${field} .desc.site-setting`)
      .hasTextContaining("Update in progress");
    assert.dom(`${field} input`).isDisabled("can't change while it runs");
    assert
      .dom("[data-name='ga_universal_tracking_code'] .desc.site-setting")
      .doesNotExist("only the setting with the job");

    await publishToMessageBus(channel, {
      status: "enqueued",
      progress: "10/100",
    });
    assert.dom(`${field} .desc.site-setting`).hasTextContaining("10/100");

    await publishToMessageBus(channel, { status: "completed" });
    assert
      .dom(`${field} .desc.site-setting`)
      .hasTextContaining("Update completed");
    assert.dom(`${field} input`).isNotDisabled();
  });

  module("About's cards", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      stubSiteSettings(ABOUT_SETTINGS);
      this.bulkUpdates = [];
      pretender.put("/admin/site_settings/bulk_update.json", (request) => {
        this.bulkUpdates.push(new URLSearchParams(request.requestBody));
        return response({});
      });
      this.owner.lookup("service:site").groups = [
        { id: 10, name: "support" },
        { id: 11, name: "design" },
        { id: 12, name: "moderators" },
      ];
      this.groups = [
        {
          id: "about",
          heading: "admin.new_navigation.settings_form.groups.about",
          settings: ["title", "site_description", "extended_site_description"],
          component: AdminConfigAreasAboutTranslatableGeneralSettings,
          required: ["title"],
        },
        {
          id: "team",
          heading: "admin.new_navigation.settings_form.groups.team",
          settings: [
            "about_page_extra_groups",
            "about_page_extra_groups_order",
            "about_page_hidden_groups",
          ],
          component: AdminConfigAreasAboutExtraGroups,
        },
        {
          id: "contact",
          heading: "admin.new_navigation.settings_form.groups.contact",
          settings: ["community_owner", "site_contact_group_name"],
          component: AdminConfigAreasAboutContactInformation,
        },
      ];
      this.names = ["title"];
    });

    test("group choosers round-trip group ids through the Save bar", async function (assert) {
      await render(
        <template>
          <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
        </template>
      );
      const extraGroups = selectKit(
        "[data-name='about_page_extra_groups'] .group-chooser"
      );
      const contactGroup = selectKit(
        "[data-name='site_contact_group_name'] .group-chooser"
      );

      assert.strictEqual(extraGroups.header().value(), "10");
      assert.strictEqual(contactGroup.header().value(), "11");
      assert
        .dom("[data-group='team'] [data-name='about_page_hidden_groups']")
        .exists("a setting the card has no field for");

      await extraGroups.expand();
      await extraGroups.selectRowByValue(11);
      await contactGroup.expand();
      await contactGroup.deselectItemByValue(11);
      await contactGroup.selectRowByValue(12);
      await click(SAVE);

      assert.strictEqual(
        this.bulkUpdates[0].get("settings[about_page_extra_groups][value]"),
        "10|11"
      );
      assert.strictEqual(
        this.bulkUpdates[0].get("settings[site_contact_group_name][value]"),
        "12"
      );
      assert.dom(SAVE).doesNotExist("nothing left to save");
    });

    test("a hidden About setting saves through the Save bar", async function (assert) {
      await render(
        <template>
          <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
        </template>
      );
      await fillIn("input[name='community_owner']", "Jane Doe");
      await click(SAVE);

      assert.strictEqual(
        this.bulkUpdates[0].get("settings[community_owner][value]"),
        "Jane Doe"
      );
    });

    test("translations save on their own, without the Save bar", async function (assert) {
      this.siteSettings.default_locale = "en";
      this.siteSettings.content_localization_enabled = true;
      this.siteSettings.content_localization_supported_locales = "ja";
      this.siteSettings.available_locales = [
        { name: "English", value: "en" },
        { name: "日本語", value: "ja" },
      ];
      pretender.get("/admin/config/about/localizations.json", () =>
        response({ localizations: { title: { value: "日本語" } } })
      );
      let saved;
      pretender.put("/admin/config/about/localizations.json", (request) => {
        saved = parsePostData(request.requestBody);
        return response({});
      });

      await render(
        <template>
          <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
        </template>
      );
      await select(".admin-config-area-about__locale-selector-dropdown", "ja");

      assert.dom("input[name='about_translation.title']").hasValue("日本語");

      await fillIn("input[name='about_translation.title']", "コミュニティ");

      assert.dom(SAVE).doesNotExist("not a setting");

      await click(".admin-config-area-about__save-translation");

      assert.strictEqual(saved.locale, "ja");
      assert.strictEqual(saved.general_settings.name, "コミュニティ");
      assert.strictEqual(this.bulkUpdates.length, 0);
    });
  });
});
