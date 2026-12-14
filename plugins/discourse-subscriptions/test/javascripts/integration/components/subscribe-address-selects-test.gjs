import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import SubscribeUsStateSelect from "discourse/plugins/discourse-subscriptions/discourse/components/subscribe-us-state-select";

module(
  "Integration | Component | subscription address selects",
  function (hooks) {
    setupRenderingTest(hooks);

    test("the District of Columbia is saved by its postal code", async function (assert) {
      let picked;
      const onChange = (value) => (picked = value);

      await render(
        <template><SubscribeUsStateSelect @onChange={{onChange}} /></template>
      );

      const states = selectKit(".subscribe-address-state-select");
      await states.expand();
      await states.selectRowByName("District of Columbia");

      assert.strictEqual(picked, "DC");
    });
  }
);
