import { click, fillIn, render } from "@ember/test-helpers";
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

  test("saves only the changed settings, in one request", async function (assert) {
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
    await click(".admin-settings-form .form-kit__button[type='submit']");

    const params = new URLSearchParams(body);
    assert.strictEqual(params.get("settings[max_likes_per_day][value]"), "80");
    assert.false(params.has("settings[allow_restore][value]"));
  });

  test("keeps the values when the save fails", async function (assert) {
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
    await click(".admin-settings-form .form-kit__button[type='submit']");

    assert.dom(".dialog-body").includesText("too many");
    assert.dom("input[name='max_likes_per_day']").hasValue("80");
  });
});
