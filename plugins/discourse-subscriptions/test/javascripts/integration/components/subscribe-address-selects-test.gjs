import EmberObject from "@ember/object";
import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import SubscribeUsStateSelect from "discourse/plugins/discourse-subscriptions/discourse/components/subscribe-us-state-select";
import SubscribeShow from "discourse/plugins/discourse-subscriptions/discourse/templates/subscribe/show";
import { stubStripe } from "discourse/plugins/discourse-subscriptions/helpers/stripe";

const COUNTRY = ".subscribe-address-country-select";
const STATE = ".subscribe-address-state-select";

module(
  "Integration | Component | subscription address selects",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      stubStripe();
      this.controller = getOwner(this).lookup("controller:subscribe.show");
      this.controller.set(
        "model",
        EmberObject.create({ product: { repurchaseable: true }, plans: [] })
      );
      this.controller.set("cardholderAddress", {
        country: null,
        state: null,
      });
      this.controller.changeCountry(null);
    });

    test("the District of Columbia is saved by its postal code", async function (assert) {
      let picked;
      const onChange = (value) => (picked = value);

      await render(
        <template><SubscribeUsStateSelect @onChange={{onChange}} /></template>
      );

      const states = selectKit(STATE);
      await states.expand();
      await states.selectRowByName("District of Columbia");

      assert.strictEqual(picked, "DC");
    });

    test("the new select controls pick the country and its state", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      const { controller } = this;

      await render(
        <template><SubscribeShow @controller={{controller}} /></template>
      );

      assert.dom(".select-kit").doesNotExist();
      assert.dSelect(COUNTRY).hasNoSelection();
      assert
        .dom(`${COUNTRY} [role='combobox']`)
        .hasAria(
          "label",
          i18n("discourse_subscriptions.subscribe.cardholder_address.country")
        );
      assert.dom(STATE).doesNotExist("other countries have a text field");

      await dSelect(COUNTRY).select("US");
      assert.strictEqual(controller.cardholderAddress.country, "US");
      assert
        .dom(`${STATE} [role='combobox']`)
        .hasAria(
          "label",
          i18n("discourse_subscriptions.subscribe.cardholder_address.state")
        );

      await dSelect(STATE).select("DC");
      assert.strictEqual(controller.cardholderAddress.state, "DC");
      assert.dSelect(STATE).hasLabel("District of Columbia");
    });

    test("the new select controls offer the provinces of Canada", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      const { controller } = this;

      await render(
        <template><SubscribeShow @controller={{controller}} /></template>
      );
      await dSelect(COUNTRY).select("CA");

      assert
        .dom(`${STATE} [role='combobox']`)
        .hasAria(
          "label",
          i18n("discourse_subscriptions.subscribe.cardholder_address.province")
        );

      await dSelect(STATE).select("QC");
      assert.strictEqual(controller.cardholderAddress.state, "QC");
      assert.dSelect(STATE).hasLabel("Quebec");
    });

    test("a state doesn't outlive its country", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      const { controller } = this;

      await render(
        <template><SubscribeShow @controller={{controller}} /></template>
      );
      await dSelect(COUNTRY).select("US");
      await dSelect(STATE).select("CA");
      await dSelect(COUNTRY).select("CA");

      assert.strictEqual(controller.cardholderAddress.state, null);
      assert.dSelect(STATE).hasNoSelection();
    });
  }
);
