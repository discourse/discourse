import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const boolSetting = (setting, value) => ({ setting, value, type: "bool" });

module("Integration | Component | AdminFeatureToggle", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.lookup("service:current-user").set("admin", true);
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [boolSetting("chat_enabled", true)] })
    );
  });

  test("switches the feature's setting", async function (assert) {
    pretender.put("/admin/site_settings/chat_enabled", (request) => {
      assert.step(request.requestBody);
      return response({});
    });

    await render(
      <template>
        <AdminFeatureToggle @name="Chat" @setting="chat_enabled" />
      </template>
    );
    assert.dom(".d-toggle-switch__checkbox").hasAria("checked", "true");

    await click(".d-toggle-switch__checkbox");
    assert.dom(".d-toggle-switch__checkbox").hasAria("checked", "false");
    assert.verifySteps(["chat_enabled=false"]);
  });

  test("reverts when the update fails", async function (assert) {
    pretender.put("/admin/site_settings/chat_enabled", () =>
      response(422, { errors: ["nope"] })
    );

    await render(
      <template>
        <AdminFeatureToggle @name="Chat" @setting="chat_enabled" />
      </template>
    );
    await click(".d-toggle-switch__checkbox");

    assert.dom(".d-toggle-switch__checkbox").hasAria("checked", "true");
  });

  test("renders nothing when the site doesn't have the setting", async function (assert) {
    await render(
      <template>
        <AdminFeatureToggle @name="Solved" @setting="solved_enabled" />
        <AdminFeatureToggle @name="Branding" />
      </template>
    );

    assert.dom(".admin-feature-toggle").doesNotExist();
  });

  test("renders nothing for moderators, who can't change settings", async function (assert) {
    this.owner
      .lookup("service:current-user")
      .setProperties({ admin: false, moderator: true });

    await render(
      <template>
        <AdminFeatureToggle @name="Chat" @setting="chat_enabled" />
      </template>
    );

    assert.dom(".admin-feature-toggle").doesNotExist();
  });
});
