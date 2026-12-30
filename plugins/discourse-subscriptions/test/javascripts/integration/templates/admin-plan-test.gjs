import EmberObject from "@ember/object";
import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import AdminPlan from "discourse/plugins/discourse-subscriptions/discourse/templates/admin-plugins/show/discourse-subscriptions-products/show/plans/show";

module("Integration | Template | subscription admin plan", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;
    this.controller = getOwner(this).lookup(
      "controller:adminPlugins.show.discourse-subscriptions-products.show.plans.show"
    );
    this.plan = EmberObject.create({
      isNew: true,
      isRecurring: true,
      interval: "month",
      currency: "USD",
      metadata: { group_name: null },
    });
    this.controller.set("model", {
      plan: this.plan,
      product: EmberObject.create({ id: "prod_1", name: "Night rider" }),
      groups: [
        { id: 41, name: "night_riders", full_name: "Night riders" },
        { id: 42, name: "stargazers" },
      ],
    });
  });

  test("picks the group by name, and none again", async function (assert) {
    const { controller, plan } = this;
    await render(<template><AdminPlan @controller={{controller}} /></template>);

    assert.dom(".select-kit").doesNotExist();
    assert
      .dom(dSelect(".plan-group").combobox())
      .hasAttribute(
        "placeholder",
        i18n("discourse_subscriptions.admin.plans.plan.no_group")
      );

    await dSelect(".plan-group").select("night_riders");
    assert.strictEqual(plan.metadata.group_name, "night_riders");
    assert.dSelect(".plan-group").hasLabel("Night riders");

    await dSelect(".plan-group").clear();
    assert.strictEqual(plan.metadata.group_name, null);
  });

  test("picks the currency and the interval", async function (assert) {
    const { controller, plan } = this;
    await render(<template><AdminPlan @controller={{controller}} /></template>);

    await dSelect(".plan-currency-select").select("EUR");
    assert.strictEqual(plan.currency, "EUR");

    assert.dSelect(".plan-interval").hasLabel("month");
    await dSelect(".plan-interval").select("year");
    assert.strictEqual(plan.interval, "year");

    for (const [select, label] of [
      [dSelect(".plan-group").combobox(), "plan-group-label"],
      [dSelect(".plan-currency-select").combobox(), "plan-amount-label"],
      [".plan-interval", "plan-interval-label"],
    ]) {
      assert.dom(select).hasAria("labelledby", new RegExp(label));
    }
  });

  test("an existing plan keeps its currency and interval as text", async function (assert) {
    const { controller, plan } = this;
    plan.set("isNew", false);
    await render(<template><AdminPlan @controller={{controller}} /></template>);

    assert.dom(".plan-group").exists("the group can still be changed");
    assert.dom(".plan-currency-select").doesNotExist();
    assert.dom(".plan-interval").doesNotExist();
  });
});
