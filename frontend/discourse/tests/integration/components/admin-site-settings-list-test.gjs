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

  test("renders each group's rows as FormKit rows under a FormKit section header", async function (assert) {
    const groups = this.groups;
    await render(
      <template><AdminSiteSettingsList @groups={{groups}} /></template>
    );

    assert.dom("[data-setting] form.form-kit").exists({ count: 2 });
    assert.dom("[data-subheading]").exists({ count: 1 });
    assert
      .dom(".form-kit__section-header[data-subheading='named']")
      .hasText("Named");
  });

  test("ranks its headings under a feature's when nested", async function (assert) {
    const groups = [
      {
        key: "named",
        name: "Named",
        siteSettings: [
          SiteSetting.create({
            setting: "third",
            value: "[]",
            default: "[]",
            type: "objects",
            objects_schema: { name: "item", properties: {} },
          }),
        ],
      },
    ];
    await render(
      <template>
        <AdminSiteSettingsList @groups={{groups}} @nested={{true}} />
      </template>
    );

    assert.dom("[data-subheading] h2").hasAria("level", "4");
    assert.dom("[data-setting] h3").hasAria("level", "5");
  });
});
