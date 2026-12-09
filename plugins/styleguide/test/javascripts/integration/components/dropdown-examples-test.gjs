import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import FutureDateInputSelectorExample from "discourse/plugins/styleguide/discourse/components/examples/atoms/dropdowns/future-date-input-selector";
import ListSettingExample from "discourse/plugins/styleguide/discourse/components/examples/atoms/dropdowns/list-setting";
import ListSettingNamePropertyExample from "discourse/plugins/styleguide/discourse/components/examples/atoms/dropdowns/list-setting-name-property";
import ModalSection from "discourse/plugins/styleguide/discourse/components/sections/organisms/modal";

module(
  "Styleguide | Integration | dropdown examples with the new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("the list setting demos keep what is picked", async function (assert) {
      await render(
        <template>
          <div class="formats"><ListSettingExample /></div>
          <div class="colors"><ListSettingNamePropertyExample /></div>
        </template>
      );

      await dSelect(".formats .d-select").remove("italic");

      assert.dSelect(".formats .d-select").hasValue("bold,strike,underline");

      await dSelect(".colors .d-select").remove("c89");

      assert.dSelect(".colors .d-select").hasName("Pink,Purple");
    });

    test("the timeframe demo lists the timeframes", async function (assert) {
      await render(<template><FutureDateInputSelectorExample /></template>);

      assert.dom(".select-kit").doesNotExist();

      await dSelect(".d-select").open();

      assert.dom("[role='option'][data-value='custom']").exists();
    });

    test("the dialog demo's options are picked from their values", async function (assert) {
      await render(<template><ModalSection /></template>);

      const flash = ".component-properties__row:last-child .d-select";
      assert.dom(flash).hasText("success");

      await dSelect(flash).select("warning");

      assert.dom(flash).hasText("warning");
    });
  }
);
