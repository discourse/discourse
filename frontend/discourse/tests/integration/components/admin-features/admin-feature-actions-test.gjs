import { click, fillIn, find, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import CommandCenter from "discourse/static/command-center/components/command-center";
import {
  setupPluginFeatures,
  stubSiteSettings,
} from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const toggle = "[data-command-id='admin-feature-toggle:chat_enabled']";

module("Integration | Component | admin feature actions", function (hooks) {
  setupRenderingTest(hooks);
  setupPluginFeatures(hooks);

  hooks.beforeEach(function () {
    this.currentUser.admin = true;
    pretender.get("/u/search/users", () => response({ users: [], groups: [] }));
    pretender.get("/admin/search/all.json", () => response({}));
    stubSiteSettings([{ setting: "chat_enabled", value: true, type: "bool" }]);
  });

  test("turns a feature off from the command center, once confirmed", async function (assert) {
    pretender.put("/admin/site_settings/chat_enabled", (request) => {
      assert.step(request.requestBody);
      return response({});
    });

    await render(
      <template>
        <DialogHolder />
        <CommandCenter />
      </template>
    );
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
    assert.dom(".dialog-body").includesText("Turn off Chat?");
    assert.verifySteps([]);

    await click(".dialog-footer .btn-danger");
    assert.verifySteps(["chat_enabled=false"]);
  });

  test("enter opens the page a name finds, and only switches it when asked to", async function (assert) {
    pretender.get("/admin/search/all.json", () =>
      response({
        upcoming_changes: [
          { setting: "chat_threads", humanized_name: "Chat threads" },
        ],
      })
    );
    await render(<template><CommandCenter @initialScope="admin" /></template>);
    const first = async (query) => {
      await fillIn(".command-center__input", query);
      assert.dom(toggle).exists();
      return find("[data-command-id]").dataset.commandId;
    };

    assert.strictEqual(await first("chat"), "admin:feature:community/chat");
    assert.true(
      (await first("cha")).startsWith("admin:"),
      "a page or a change, not the switch"
    );
    assert.strictEqual(
      await first("turn off chat"),
      "admin-feature-toggle:chat_enabled"
    );
  });

  test("lists features for a query it opens with, once their index loads", async function (assert) {
    await render(<template><CommandCenter @initialQuery="smtp" /></template>);

    assert
      .dom("[data-command-id='admin:feature:advanced/email-settings']")
      .exists("found by main's keywords without typing again");
  });

  test("lists features in the new navigation's words, above today's pages", async function (assert) {
    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "chat");

    assert
      .dom("[data-command-id='admin:feature:community/chat']")
      .includesText("Community › Chat");

    await fillIn(".command-center__input", "badges");
    assert.dom("[data-command-id='admin:feature:engagement/badges']").exists();
    assert
      .dom("[data-command-id='admin:page:admin_badges']")
      .doesNotExist("today's page for the feature isn't listed twice");
  });
});
