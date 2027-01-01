import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import SiteSettingComponent from "discourse/admin/components/site-setting";
import SiteSettingNotices from "discourse/admin/components/site-settings/notices";
import SiteSetting from "discourse/admin/models/site-setting";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const parentWithDependents = () =>
  SiteSetting.create({
    setting: "enable_form_templates",
    humanized_name: "Enable form templates",
    type: "bool",
    value: "true",
    dependents: [
      { setting: "show_preview", humanized_name: "Show preview" },
      {
        setting: "preview_mode",
        humanized_name: "Preview mode",
        depends_on_values: ["true"],
      },
    ],
  });

module("Integration | Component | SiteSettingNotices", function (hooks) {
  setupRenderingTest(hooks);

  test("names the dependents an unsaved value leaves out of effect when asked", async function (assert) {
    const setting = parentWithDependents();
    setting.buffered.set("value", "false");

    await render(
      <template>
        <SiteSettingNotices @setting={{setting}} @showDependents={{true}} />
      </template>
    );

    assert
      .dom(".setting-dependents-notice__text")
      .hasText(
        "Show preview and Preview mode won't apply until this is back on. Their values are kept."
      );
    assert
      .dom(".setting-dependents-notice a:first-of-type")
      .hasAttribute(
        "href",
        "/admin/site_settings/category/all_results?filter=show_preview"
      );
  });

  test("says nothing about dependents without a pending change or when not asked", async function (assert) {
    const unchanged = parentWithDependents();
    const changed = parentWithDependents();
    changed.buffered.set("value", "false");

    await render(
      <template>
        <SiteSettingNotices @setting={{unchanged}} @showDependents={{true}} />
        <SiteSettingNotices @setting={{changed}} />
      </template>
    );

    assert.dom(".setting-dependents-notice").doesNotExist();
  });

  test("the settings list row keeps today's notices", async function (assert) {
    const setting = parentWithDependents();
    setting.buffered.set("value", "false");

    await render(
      <template><SiteSettingComponent @setting={{setting}} /></template>
    );

    assert.dom(".setting-dependents-notice").doesNotExist();
  });
});
