import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import CommandCenter from "discourse/static/command-center/components/command-center";
import { setupPluginFeatures } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const toggle = "[data-command-id='admin-feature-toggle:chat_enabled']";

module("Integration | Component | admin feature actions", function (hooks) {
  setupRenderingTest(hooks);
  setupPluginFeatures(hooks);

  hooks.beforeEach(function () {
    this.currentUser.admin = true;
    this.siteSettings.admin_new_navigation = true;
    pretender.get("/u/search/users", () => response({ users: [], groups: [] }));
    pretender.get("/admin/search/all.json", () => response({}));
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [{ setting: "chat_enabled", value: true, type: "bool" }],
      })
    );
  });

  test("turns a feature off from the command center", async function (assert) {
    pretender.put("/admin/site_settings/chat_enabled", (request) => {
      assert.step(request.requestBody);
      return response({});
    });

    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "chat");

    assert
      .dom(toggle)
      .includesText(
        i18n("admin.new_navigation.actions.turn_off", { name: "Chat" })
      );
    assert
      .dom("[data-command-id='admin-all-settings:chat']")
      .exists("offers to search all settings");

    await click(toggle);
    assert.verifySteps(["chat_enabled=false"]);
  });

  test("offers nothing without the change", async function (assert) {
    this.siteSettings.admin_new_navigation = false;

    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "chat");

    assert.dom(toggle).doesNotExist();
  });
});
