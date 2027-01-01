import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { setAdminIaRouter } from "discourse/admin/lib/admin-ia-routes";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import PreloadStore from "discourse/lib/preload-store";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const boolSetting = (setting, value) => ({ setting, value, type: "bool" });

module("Integration | Component | AdminFeatureToggle", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.lookup("service:current-user").set("admin", true);
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [boolSetting("chat_enabled", true)] })
    );
  });

  test("switches the feature's setting, asking before turning it off", async function (assert) {
    pretender.put("/admin/site_settings/chat_enabled", (request) => {
      assert.step(request.requestBody);
      return response({});
    });

    await render(
      <template>
        <DialogHolder />
        <AdminFeatureToggle @name="Chat" @setting="chat_enabled" />
      </template>
    );
    assert.dom(".d-toggle-switch__checkbox").hasAria("checked", "true");
    assert.dom(".admin-feature-toggle__state").hasText("On");

    await click(".d-toggle-switch__checkbox");
    assert.dom(".dialog-body").includesText("Turn off Chat?");
    assert.verifySteps([]);

    await click(".dialog-footer .btn-danger");
    assert.dom(".d-toggle-switch__checkbox").hasAria("checked", "false");
    assert.dom(".admin-feature-toggle__state").hasText("Off");
    assert.verifySteps(["chat_enabled=false"]);

    await click(".d-toggle-switch__checkbox");
    assert.verifySteps(["chat_enabled=true"], "turns on without asking");
  });

  test("loads again on the next page after a failure", async function (assert) {
    pretender.get("/admin/config/site_settings.json", () => response(500, {}));
    const page = <template>
      <DialogHolder />
      <AdminFeatureToggle @name="Chat" @setting="chat_enabled" />
    </template>;
    await render(page);
    assert.dom(".admin-feature-toggle").doesNotExist();

    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [boolSetting("chat_enabled", true)] })
    );
    await render(page);
    assert.dom(".admin-feature-toggle").exists();
  });

  test("comes back when the page it is on tries again", async function (assert) {
    pretender.get("/admin/config/site_settings.json", () => response(500, {}));
    let fails = true;
    const load = async () => {
      if (fails) {
        throw new Error("Not now");
      }
    };
    await render(
      <template>
        <DialogHolder />
        <AdminFeatureToggle @name="Chat" @setting="chat_enabled" />
        <AdminLoadedContent @load={{load}} />
      </template>
    );
    assert.dom(".admin-load-error").exists();
    assert.dom(".dialog-body").doesNotExist("nothing covers the page");

    fails = false;
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [boolSetting("chat_enabled", true)] })
    );
    await click(".admin-load-error .btn-primary");

    assert.dom(".admin-feature-toggle").exists();
  });

  test("turning it off names the settings that won't apply", async function (assert) {
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [
          {
            ...boolSetting("chat_enabled", true),
            dependents: [
              { setting: "chat_a", humanized_name: "Chat A" },
              { setting: "chat_b", humanized_name: "Chat B" },
            ],
          },
        ],
      })
    );

    await render(
      <template>
        <DialogHolder />
        <AdminFeatureToggle @name="Chat" @setting="chat_enabled" />
      </template>
    );
    await click(".d-toggle-switch__checkbox");

    assert
      .dom(".dialog-body")
      .includesText(
        "Turn off Chat? It stops working for everyone until you turn it back on. Chat A and Chat B won't apply until this is back on. Their values are kept."
      );
  });

  test("needs setup while the setting can't be turned on yet", async function (assert) {
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [boolSetting("oauth2_enabled", false)] })
    );
    pretender.get("/admin/features/setup.json", ({ queryParams }) => {
      assert.deepEqual(
        [queryParams["settings[]"] ?? queryParams.settings].flat(),
        ["oauth2_enabled"]
      );
      return response({
        needs_setup: { oauth2_enabled: "Set the client ID first." },
      });
    });

    await render(
      <template>
        <AdminFeatureToggle
          @name="OAuth2"
          @setting="oauth2_enabled"
          @setupUrl="/admin/setup-here"
        />
      </template>
    );

    assert.dom(".d-toggle-switch__checkbox").isDisabled();
    assert.dom(".admin-feature-toggle__state").doesNotExist();
    assert
      .dom(".admin-feature-toggle__setup")
      .hasText(i18n("admin.new_navigation.toggle.needs_setup"))
      .hasAttribute("href", "/admin/setup-here")
      .hasAttribute("title", "Set the client ID first.");
  });

  test("needing setup links to the setting's tab, or to All settings while the tab is left out", async function (assert) {
    PreloadStore.store("adminTabSettings", {
      "localization/site-texts": { common: ["oauth2_enabled"] },
    });
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [boolSetting("oauth2_enabled", false)] })
    );
    pretender.get("/admin/features/setup.json", () =>
      response({ needs_setup: { oauth2_enabled: "Set the client ID first." } })
    );
    const Toggle = <template>
      <AdminFeatureToggle @name="OAuth2" @setting="oauth2_enabled" />
    </template>;

    await render(<template><Toggle /></template>);
    assert
      .dom(".admin-feature-toggle__setup")
      .hasAttribute("href", "/admin/features/site/localization/site-texts");

    setAdminIaRouter({
      urlFor() {
        throw new Error("There is no such route");
      },
    });
    await render(<template><Toggle /></template>);
    assert
      .dom(".admin-feature-toggle__setup")
      .hasAttribute("href", "/admin/all-settings?filter=oauth2_enabled");
  });

  test("reverts when the update fails", async function (assert) {
    pretender.put("/admin/site_settings/chat_enabled", () =>
      response(422, { errors: ["nope"] })
    );

    await render(
      <template>
        <DialogHolder />
        <AdminFeatureToggle @name="Chat" @setting="chat_enabled" />
      </template>
    );
    await click(".d-toggle-switch__checkbox");
    await click(".dialog-footer .btn-danger");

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
