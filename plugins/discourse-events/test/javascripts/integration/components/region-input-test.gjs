import { hash } from "@ember/helper";
import EmberObject from "@ember/object";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";
import RegionInput from "discourse/plugins/discourse-events/discourse/components/region-input";
import Region from "discourse/plugins/discourse-events/discourse/connectors/user-custom-preferences/region";

module("Integration | Component | RegionInput", function (hooks) {
  setupRenderingTest(hooks);

  test("displaying the 'None' region option", async function (assert) {
    this.siteSettings.available_locales = [{ name: "English", value: "en" }];

    await render(
      <template><RegionInput @allowNoneRegion={{true}} /></template>
    );
    await selectKit().expand();

    assert
      .dom(".region-input ul li.select-kit-row:first-child")
      .hasText(
        "None",
        "it displays the 'None' option when allowNoneRegion is set to true"
      );
  });

  test("hiding the 'None' region option", async function (assert) {
    this.siteSettings.available_locales = [{ name: "English", value: "en" }];

    await render(
      <template><RegionInput @allowNoneRegion={{false}} /></template>
    );
    await selectKit().expand();

    assert
      .dom(".region-input ul li.select-kit-row:first-child")
      .hasText(
        "Argentina",
        "it does not display the 'None' option when allowNoneRegion is set to false"
      );
  });
});

module(
  "Integration | Component | region preference | new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("is named by its caption, offers None first and stores the picked region", async function (assert) {
      const model = EmberObject.create({ custom_fields: {} });

      await render(
        <template><Region @outletArgs={{hash model=model}} /></template>
      );

      assert
        .dom(".region-input[role='combobox'], .region-input [role='combobox']")
        .hasAria("labelledby", "user-holidays-region-label");

      await dSelect(".region-input").open();

      assert
        .dom(".d-select__option.--none")
        .hasText(i18n("discourse_events.region.none"));
      assert
        .dom(".d-select__content [role='option']:not(.--none)")
        .hasText(
          i18n("discourse_events.region.names.ar"),
          "regions are sorted by name"
        );

      await dSelect(".region-input").select("ca");

      assert.strictEqual(model.custom_fields["holidays-region"], "ca");
    });
  }
);
