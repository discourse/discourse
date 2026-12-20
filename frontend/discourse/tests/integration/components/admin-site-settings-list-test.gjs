import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminSiteSettingsList from "discourse/admin/components/admin-site-settings-list";
import SiteSetting from "discourse/admin/models/site-setting";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const setting = (name) =>
  SiteSetting.create({
    setting: name,
    value: "1",
    default: "1",
    type: "integer",
  });

module("Integration | Component | AdminSiteSettingsList", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.groups = [
      { key: "untitled", siteSettings: [setting("first")] },
      { key: "named", name: "Named", siteSettings: [setting("second")] },
    ];
  });

  test("renders each group's rows under its subheading", async function (assert) {
    const groups = this.groups;
    await render(
      <template><AdminSiteSettingsList @groups={{groups}} /></template>
    );

    assert.dom(".row.setting").exists({ count: 2 });
    assert.dom("[data-subheading]").exists({ count: 1 });
    assert
      .dom(".admin-site-settings-list__subheading[data-subheading='named']")
      .hasText("Named");
  });

  test("FormKit rows get FormKit section headers", async function (assert) {
    const groups = this.groups;
    await render(
      <template>
        <AdminSiteSettingsList @formKitRows={{true}} @groups={{groups}} />
      </template>
    );

    assert.dom("[data-setting] form.form-kit").exists({ count: 2 });
    assert
      .dom(".form-kit__section-header[data-subheading='named']")
      .hasText("Named");
    assert.dom(".admin-site-settings-list__subheading").doesNotExist();
  });
});
