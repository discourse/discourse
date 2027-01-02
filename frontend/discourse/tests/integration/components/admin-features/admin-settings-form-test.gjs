import { tracked } from "@glimmer/tracking";
import {
  click,
  fillIn,
  find,
  render,
  select,
  settled,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminConfigAreasAboutExtraGroups from "discourse/admin/components/admin-config-area-cards/about/extra-groups";
import AdminConfigAreasAboutTranslatableGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/translatable-general-settings";
import AdminSettingsForm from "discourse/admin/components/admin-settings-form";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { withPluginApi } from "discourse/lib/plugin-api";
import { stubSiteSettings } from "discourse/tests/helpers/admin-ia-helpers";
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
];

const SAVE = ".d-floating-control-bar .btn-primary";
const DISCARD = ".d-floating-control-bar .btn-default";

module("Integration | Component | AdminSettingsForm", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    stubSiteSettings(SETTINGS);
    this.names = SETTINGS.map(({ setting }) => setting);
    this.groups = [
      {
        heading: "admin.new_navigation.settings_form.groups.daily_limits",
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
      .hasText("Daily limits");
    assert.dom(".admin-settings-form__card").exists({ count: 2 });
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

  test("a plugin can say why a setting is locked", async function (assert) {
    stubSiteSettings([
      { ...SETTINGS[1], disabled: true, upsell: { plan: "pro" } },
    ]);
    withPluginApi((api) => {
      const Plan = <template>
        <i class="plan">{{@outletArgs.setting.upsell.plan}}</i>
      </template>;
      api.renderInOutlet("site-setting-after-label", Plan);
      api.renderInOutlet("site-setting-after-description", Plan);
    });
    const names = [SETTINGS[1].setting];

    await render(<template><AdminSettingsForm @names={{names}} /></template>);

    assert
      .dom("[data-name='allow_restore'] .plan")
      .exists({ count: 2 })
      .hasText("pro");
  });

  test("a themeable or server-locked setting can't be edited", async function (assert) {
    this.owner
      .lookup("service:site")
      .set("user_themes", [{ theme_id: 5, default: true, name: "Horizon" }]);
    stubSiteSettings([
      { ...SETTINGS[0], themeable: true },
      { ...SETTINGS[1], disabled: true },
      SETTINGS[2],
    ]);

    await render(
      <template><AdminSettingsForm @names={{this.names}} /></template>
    );

    assert.dom("[data-name='max_likes_per_day'] input").isDisabled();
    assert
      .dom("[data-name='max_likes_per_day'] .setting-theme-warning a")
      .hasAttribute("href", /themes\/5$/);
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
        heading: "admin.new_navigation.settings_form.groups.daily_limits",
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

  test("saves the changed settings from the changes banner, in one request", async function (assert) {
    let body;
    pretender.put("/admin/site_settings/bulk_update.json", (request) => {
      body = request.requestBody;
      return response({});
    });

    await render(
      <template>
        <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
      </template>
    );
    await fillIn("input[name='max_likes_per_day']", "80");
    await click(SAVE);

    const params = new URLSearchParams(body);
    assert.strictEqual(params.get("settings[max_likes_per_day][value]"), "80");
    assert.false(params.has("settings[allow_restore][value]"));
    assert.dom(SAVE).doesNotExist("nothing left to save");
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

  test("a card shows once one of its settings does", async function (assert) {
    stubSiteSettings([
      ...SETTINGS,
      {
        setting: "restore_note",
        humanized_name: "restore_note",
        type: "string",
        value: "",
        depends_on: ["allow_restore"],
        depends_on_humanized_names: ["allow_restore"],
        depends_behavior: "hidden",
      },
    ]);
    const names = ["allow_restore", "restore_note"];
    const groups = [{ id: "notes", settings: ["restore_note"] }];

    await render(
      <template>
        <AdminSettingsForm @groups={{groups}} @names={{names}} />
      </template>
    );

    assert.dom("[data-group='notes']").doesNotExist();

    await click("[data-name='allow_restore'] input");

    assert.dom("[data-group='notes'] [data-name='restore_note']").exists();
  });

  test("dependent settings follow their parents' unsaved values", async function (assert) {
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
          depends_on_humanized_names: ["Content localization enabled"],
          depends_behavior: "hidden",
        },
        {
          setting: "content_localization_language_switcher",
          type: "string",
          value: "",
          depends_on: ["content_localization_enabled"],
          depends_on_humanized_names: ["Content localization enabled"],
        },
      ].map((setting) => ({ ...setting, humanized_name: setting.setting }))
    );
    const names = [
      "content_localization_enabled",
      "content_localization_supported_locales",
      "content_localization_language_switcher",
    ];

    await render(<template><AdminSettingsForm @names={{names}} /></template>);

    assert
      .dom("[data-name='content_localization_supported_locales']")
      .doesNotExist("hidden until its parent is on");
    assert
      .dom(
        "[data-name='content_localization_language_switcher'] .setting-depends-on-notice a"
      )
      .hasText("Content localization enabled")
      .hasAttribute(
        "href",
        "/admin/site_settings/category/all_results?filter=content_localization_enabled"
      );

    await click("[data-name='content_localization_enabled'] input");

    assert.dom("[data-name='content_localization_supported_locales']").exists();
    assert.dom(".setting-depends-on-notice").doesNotExist();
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

    assert.dom(".setting-dependents-notice").doesNotExist();
    assert.dom("[data-name='show_preview']").hasNoClass("--not-in-effect");

    await click("[data-name='enable_form_templates'] input");

    assert
      .dom("[data-name='enable_form_templates'] .setting-dependents-notice")
      .hasText(
        "Show preview and Max length won't apply until this is back on. Their values are kept."
      );
    assert
      .dom(".setting-dependents-notice a:last-of-type")
      .hasAttribute(
        "href",
        "/admin/site_settings/category/all_results?filter=max_length"
      );
    assert
      .dom("[data-name='show_preview']")
      .hasClass("--not-in-effect")
      .doesNotHaveAttribute("data-disabled");
    assert
      .dom("[data-name='show_preview'] .setting-depends-on-notice")
      .hasText("Not in effect: needs Enable form templates, which is off.");
    assert.dom("[data-name='show_preview'] input").isNotDisabled();
  });

  module("notices from the settings list", function () {
    const renderOne = async (setting) => {
      stubSiteSettings([{ humanized_name: setting.setting, ...setting }]);
      const names = [setting.setting];
      await render(<template><AdminSettingsForm @names={{names}} /></template>);
    };

    // parity: settings.pbc.job-status
    test("a setting applied by a job shows its progress and waits for it", async function (assert) {
      await renderOne({
        setting: "default_categories_watching",
        type: "string",
        value: "",
      });

      await publishToMessageBus(
        "/site_setting/default_categories_watching/process",
        { status: "enqueued", progress: "10/100" }
      );

      assert.dom(".job.site-setting").includesText("10/100");
      assert.dom("input[name='default_categories_watching']").isDisabled();

      await publishToMessageBus(
        "/site_setting/default_categories_watching/process",
        { status: "completed" }
      );

      assert.dom("input[name='default_categories_watching']").isNotDisabled();
    });

    // parity: settings.simple-form.upcoming-change-default
    test("a default changed by an upcoming change says so", async function (assert) {
      await renderOne({
        setting: "max_likes_per_day",
        type: "integer",
        value: "50",
        upcoming_change_default_override_metadata: {
          change_setting_name: "some_change",
          old_default: "30",
          new_default: "50",
        },
      });

      assert
        .dom(".setting-upcoming-change-warning a")
        .hasAttribute("href", /changeNamesFilter=some_change/);
    });

    // parity: settings.simple-form.history
    test("a changed setting links to its history", async function (assert) {
      await renderOne({
        setting: "max_likes_per_day",
        type: "integer",
        value: "50",
        has_history: true,
      });

      assert
        .dom(".admin-settings-form__history")
        .hasAttribute("href", /staff_action_logs.*max_likes_per_day/);
    });
  });

  module("a group with its own fields", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      pretender.get("/admin/config/site_settings.json", ({ queryParams }) => {
        this.requested = [
          queryParams["filter_names[]"] ?? queryParams.filter_names,
        ].flat();
        return response({ site_settings: ABOUT_SETTINGS });
      });
      this.bulkUpdates = [];
      pretender.put("/admin/site_settings/bulk_update.json", (request) => {
        this.bulkUpdates.push(new URLSearchParams(request.requestBody));
        return response({});
      });
      this.owner.lookup("service:site").groups = [
        { id: 10, name: "support" },
        { id: 11, name: "design" },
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
          description: "admin.config_areas.about.team_description",
          settings: [
            "about_page_extra_groups",
            "about_page_extra_groups_order",
            "about_page_hidden_groups",
          ],
          component: AdminConfigAreasAboutExtraGroups,
        },
      ];
      this.names = ["title"];
    });

    test("renders them in its card, under its description", async function (assert) {
      await render(
        <template>
          <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
        </template>
      );

      assert.true(this.requested.includes("about_page_hidden_groups"));
      assert
        .dom("[data-group='team'] .admin-config-area-card__description")
        .hasText("Groups listed on the About page, and staff it leaves out.");
      assert
        .dom("[data-group='team'] [data-name='about_page_extra_groups_order']")
        .exists();
      assert
        .dom("[data-group='about'] input[name='title']")
        .hasValue("My forum");
    });

    test("group lists round-trip through the changes banner as ids", async function (assert) {
      await render(
        <template>
          <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
        </template>
      );
      const chooser = selectKit(
        "[data-name='about_page_extra_groups'] .group-chooser"
      );
      assert.strictEqual(chooser.header().value(), "10");

      await chooser.expand();
      await chooser.selectRowByValue(11);
      await click(SAVE);

      assert.strictEqual(
        this.bulkUpdates[0].get("settings[about_page_extra_groups][value]"),
        "10|11"
      );
      assert.dom(SAVE).doesNotExist("nothing left to save");
    });

    // parity: about.extra-groups.empty-setting-holds-saves-no, about.extra-groups.group-picked-empty-setting-saved
    test("an empty group list holds no groups, and one picked is saved alone", async function (assert) {
      this.owner.lookup("service:site").groups = [
        { id: 0, name: "everyone" },
        { id: 11, name: "design" },
      ];
      pretender.get("/admin/config/site_settings.json", () =>
        response({
          site_settings: ABOUT_SETTINGS.map((s) =>
            s.setting === "about_page_extra_groups" ? { ...s, value: "" } : s
          ),
        })
      );
      await render(
        <template>
          <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
        </template>
      );
      const chooser = selectKit(
        "[data-name='about_page_extra_groups'] .group-chooser"
      );
      assert.strictEqual(chooser.header().value(), null);

      await chooser.expand();
      await chooser.selectRowByValue(11);
      await click(SAVE);

      assert.strictEqual(
        this.bulkUpdates[0].get("settings[about_page_extra_groups][value]"),
        "11"
      );
    });

    // parity: about.save.refused
    test("a refused save says why and keeps what was typed", async function (assert) {
      pretender.put("/admin/site_settings/bulk_update.json", () =>
        response(422, { errors: ["Not like this"] })
      );
      const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");
      await render(
        <template>
          <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
        </template>
      );
      await fillIn("input[name='title']", "Renamed forum");
      await click(SAVE);

      assert.true(String(alert.firstCall?.args[0]).includes("Not like this"));
      assert.dom("input[name='title']").hasValue("Renamed forum");
      assert.dom(SAVE).exists("the change can still be saved");
    });

    test("a required setting isn't saved while empty", async function (assert) {
      await render(
        <template>
          <AdminSettingsForm @groups={{this.groups}} @names={{this.names}} />
        </template>
      );
      await fillIn("input[name='title']", "");

      assert.dom("[data-name='title'] .form-kit__errors").exists();
      assert.dom(SAVE).doesNotExist();
    });

    test("translations save on their own, without the changes banner", async function (assert) {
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
      await click(".admin-config-area-about__save-translation");

      assert.dom(SAVE).doesNotExist();
      assert.strictEqual(saved.locale, "ja");
      assert.strictEqual(saved.general_settings.name, "コミュニティ");
    });
  });
});
