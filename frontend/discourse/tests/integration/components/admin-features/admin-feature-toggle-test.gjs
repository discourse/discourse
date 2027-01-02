import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { actionItems } from "discourse/admin/lib/admin-ia-actions";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { withPluginApi } from "discourse/lib/plugin-api";
import {
  addAdminFeature,
  stubSiteSettings,
} from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const boolSetting = (setting, value) => ({ setting, value, type: "bool" });

module("Integration | Component | AdminFeatureToggle", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.lookup("service:current-user").set("admin", true);
    stubSiteSettings([boolSetting("chat_enabled", true)]);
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

  test("a setting the site can't change locks the switch and says why", async function (assert) {
    stubSiteSettings([
      {
        ...boolSetting("chat_enabled", false),
        disabled: true,
        upsell: { plan: "pro" },
      },
    ]);
    withPluginApi((api) =>
      api.renderInOutlet(
        "site-setting-after-label",
        <template>
          <span class="plan">{{@outletArgs.setting.upsell.plan}}</span>
        </template>
      )
    );

    await render(
      <template>
        <AdminFeatureToggle @name="Chat" @setting="chat_enabled" />
      </template>
    );

    assert.dom(".d-toggle-switch__checkbox").isDisabled();
    assert.dom(".admin-feature-toggle .plan").hasText("pro");
    assert.deepEqual(
      actionItems(
        "turn on",
        this.owner.lookup("service:admin-feature-toggles")
      ).map((item) => item.id),
      ["admin-all-settings:turn on"],
      "nor does the command center offer it"
    );
  });

  test("a setting that depends on the feature follows its switch", async function (assert) {
    const store = this.owner.lookup("service:admin-site-setting-store");
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.chat_enabled = false;
    stubSiteSettings([boolSetting("chat_enabled", false)]);
    pretender.put("/admin/site_settings/chat_enabled", () => response({}));
    const dependent = {
      setting: "chat_allow_uploads",
      depends_on: ["chat_enabled"],
      depends_on_upcoming_change_values: { chat_enabled: false },
    };

    await render(
      <template>
        <AdminFeatureToggle @name="Chat" @setting="chat_enabled" />
      </template>
    );
    assert.true(store.isNotInEffect(dependent));

    await click(".d-toggle-switch__checkbox");
    assert.false(store.isNotInEffect(dependent));
    assert.true(siteSettings.chat_enabled);
  });

  test("loads again on the next page after a failure", async function (assert) {
    pretender.get("/admin/config/site_settings.json", () => response(500, {}));
    const page = <template>
      <DialogHolder />
      <AdminFeatureToggle @name="Chat" @setting="chat_enabled" />
    </template>;
    await render(page);
    assert.dom(".admin-feature-toggle").doesNotExist();

    stubSiteSettings([boolSetting("chat_enabled", true)]);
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
    stubSiteSettings([boolSetting("chat_enabled", true)]);
    await click(".admin-load-error .btn-primary");

    assert.dom(".admin-feature-toggle").exists();
  });

  test("turning it off names the settings that won't apply", async function (assert) {
    stubSiteSettings([
      {
        ...boolSetting("chat_enabled", true),
        dependents: [
          { setting: "chat_a", humanized_name: "Chat A" },
          { setting: "chat_b", humanized_name: "Chat B" },
        ],
      },
    ]);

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
    stubSiteSettings([boolSetting("oauth2_enabled", false)]);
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

    assert.dom(".d-toggle-switch").doesNotExist("instead of the switch");
    assert
      .dom(".admin-feature-toggle__setup")
      .hasText(i18n("admin.new_navigation.toggle.needs_setup"))
      .hasAttribute("href", "/admin/setup-here");
    assert
      .dom(".admin-feature-toggle__setup .d-pill")
      .hasAttribute("title", "Set the client ID first.");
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

  test("switches a feature that is an upcoming change for the audience it allows", async function (assert) {
    addAdminFeature({
      section: "spaces",
      item: { id: "boards", name: "Boards", upcomingChange: "boards_enabled" },
      tabs: [{ id: "boards", name: "Boards" }],
    });
    pretender.get("/admin/config/upcoming-changes", ({ queryParams }) => {
      assert.step(queryParams.filter_statuses);
      return response({
        upcoming_changes: [
          {
            setting: "boards_enabled",
            upcoming_change: {
              enabled_for: "no_one",
              allow_enabled_for: ["everyone"],
            },
          },
        ],
      });
    });
    pretender.put("/admin/config/upcoming-changes/toggle", (request) => {
      assert.step(request.requestBody);
      return response({ success: "OK" });
    });

    await render(
      <template>
        <DialogHolder />
        <AdminFeatureToggle @name="Boards" @setting="boards_enabled" />
      </template>
    );
    assert.dom(".admin-feature-toggle__state").hasText("Off");

    await click(".d-toggle-switch__checkbox");
    assert.dom(".admin-feature-toggle__state").hasText("On");

    await click(".d-toggle-switch__checkbox");
    await click(".dialog-footer .btn-danger");
    assert.dom(".admin-feature-toggle__state").hasText("Off");
    assert.verifySteps([
      "experimental,alpha,beta,stable",
      JSON.stringify({
        enabled: true,
        setting_name: "boards_enabled",
        group_names: [],
      }),
      JSON.stringify({ enabled: false, setting_name: "boards_enabled" }),
    ]);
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
