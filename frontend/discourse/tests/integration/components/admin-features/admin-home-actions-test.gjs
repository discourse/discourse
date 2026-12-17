import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHomeActions from "discourse/admin/components/admin-home-actions";
import { setupPluginFeatures } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminHomeActions", function (hooks) {
  setupRenderingTest(hooks);
  setupPluginFeatures(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [{ setting: "chat_enabled", value: true, type: "bool" }],
      })
    );
  });

  test("turns a feature off and searches all settings", async function (assert) {
    pretender.put("/admin/site_settings/chat_enabled", (request) => {
      assert.step(request.requestBody);
      return response({});
    });

    await render(<template><AdminHomeActions @filter="chat" /></template>);

    assert
      .dom("[data-action-type='toggle']")
      .hasText(i18n("admin.new_navigation.home.turn_off", { name: "Chat" }));
    assert
      .dom("[data-action-type='search'] a")
      .hasAttribute("href", "/admin/all-settings?filter=chat");

    await click("[data-action-type='toggle'] button");
    assert.verifySteps(["chat_enabled=false"]);
    assert
      .dom("[data-action-type='toggle']")
      .hasText(i18n("admin.new_navigation.home.turn_on", { name: "Chat" }));
  });

  test("renders nothing without a filter", async function (assert) {
    await render(<template><AdminHomeActions @filter="" /></template>);

    assert.dom(".admin-home-actions").doesNotExist();
  });
});
