import { click, fillIn, find, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminSettingsForm from "discourse/admin/components/admin-settings-form";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const SETTINGS = [
  { setting: "max_likes_per_day", type: "integer", value: "50" },
  { setting: "allow_restore", type: "bool", value: "false" },
  { setting: "ga_universal_tracking_code", type: "string", value: "" },
].map((setting) => ({ ...setting, humanized_name: setting.setting }));

const SAVE = ".d-floating-control-bar .btn-primary";
const DISCARD = ".d-floating-control-bar .btn-default";

module("Integration | Component | AdminSettingsForm", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: SETTINGS })
    );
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

  test("dependent settings follow their parents' unsaved values", async function (assert) {
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [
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
        ].map((setting) => ({ ...setting, humanized_name: setting.setting })),
      })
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
        "[data-name='content_localization_language_switcher'] .admin-settings-form__depends-on"
      )
      .includesText("Content localization enabled");

    await click("[data-name='content_localization_enabled'] input");

    assert.dom("[data-name='content_localization_supported_locales']").exists();
    assert.dom(".admin-settings-form__depends-on").doesNotExist();
  });
});
