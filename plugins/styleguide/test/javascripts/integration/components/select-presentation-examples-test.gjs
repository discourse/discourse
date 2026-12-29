import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import FieldsSelectExample from "discourse/plugins/styleguide/discourse/components/examples/molecules/select/content/fields";
import SettingsOverFieldsSelectExample from "discourse/plugins/styleguide/discourse/components/examples/molecules/select/content/settings-over-fields";
import HeldMarkSelectExample from "discourse/plugins/styleguide/discourse/components/examples/molecules/select/extensions/held-mark";
import markSiteDefault from "discourse/plugins/styleguide/discourse/components/examples/molecules/select/extensions/held-mark-extension";

const t = (key, options) => i18n(`styleguide.sections.select.${key}`, options);

module(
  "Styleguide | Integration | select presentation examples",
  function (hooks) {
    setupRenderingTest(hooks);

    test("fields draw each order's name, glyph and summary", async function (assert) {
      await render(<template><FieldsSelectExample /></template>);
      const orders = dSelect();
      await orders.open();

      assert.true(orders.option("top").label.includes(t("sort_orders.top")));
      assert
        .dSelect(orders)
        .hasOptionIcon("top", "arrow-up", "the icon field draws the glyph");
      assert
        .dSelect(orders)
        .hasOptionDescription(
          "top",
          t("sort_orders.top_summary"),
          "the description field draws the line"
        );

      await orders.select("replies");
      assert
        .dSelect(orders)
        .hasIcon("far-comment", "the trigger draws the held order's glyph");
    });

    test("settings win over the fields for the recommended order only", async function (assert) {
      await render(<template><SettingsOverFieldsSelectExample /></template>);
      const orders = dSelect();
      await orders.open();

      assert
        .dom(orders.optionElement("top"))
        .includesText(
          t("content.settings_recommended", { name: t("sort_orders.top") })
        );
      assert
        .dSelect(orders)
        .hasOptionIcon(
          "top",
          "star",
          "the icon setting replaces the field's glyph"
        );
      assert
        .dSelect(orders)
        .hasOptionDescription(
          "top",
          t("content.settings_recommended_description"),
          "the description setting replaces the summary"
        );
      assert
        .dSelect(orders)
        .hasOptionIcon("latest", "far-clock", "other orders keep their fields");
      assert
        .dSelect(orders)
        .hasOptionDescription("latest", t("sort_orders.latest_summary"));
    });

    test("a plugin's mark reaches the closed trigger and survives a search", async function (assert) {
      withPluginApi((api) => markSiteDefault(api));
      await render(<template><HeldMarkSelectExample /></template>);

      assert
        .dSelect()
        .hasIcon(
          "star",
          "the held default carries the mark before the list opens"
        );

      await dSelect().search("top");
      assert
        .dSelect()
        .hasIcon("star", "the trigger keeps the mark while searching");

      await dSelect().select("top");
      assert.dSelect().hasNoIcon("an unmarked order shows no mark");
    });
  }
);
