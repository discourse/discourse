import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import FutureDateInputSelectorExample from "discourse/plugins/styleguide/discourse/components/examples/atoms/dropdowns/future-date-input-selector";

module(
  "Styleguide | Integration | dropdown examples with the new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("the timeframe demo lists the timeframes", async function (assert) {
      await render(<template><FutureDateInputSelectorExample /></template>);

      assert.dom(".select-kit").doesNotExist();

      await dSelect(".d-select").open();

      assert.dSelect(".d-select").hasOption("custom");
    });
  }
);
