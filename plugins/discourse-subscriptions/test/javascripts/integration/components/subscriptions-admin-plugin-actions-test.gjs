import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import DPageHeader from "discourse/ui-kit/d-page-header";
import { i18n } from "discourse-i18n";
import SubscriptionsAdminPluginActions from "discourse/plugins/discourse-subscriptions/discourse/components/subscriptions-admin-plugin-actions";

module(
  "Integration | Component | SubscriptionsAdminPluginActions",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.site.discourse_subscriptions_stripe_configured = true;
      this.siteSettings.discourse_subscriptions_campaign_enabled = false;
      this.siteSettings.discourse_subscriptions_campaign_product = "";
    });

    // parity: plugin-subscriptions.pbc.campaign-header-action
    test("one-click campaign creates the campaign after confirmation and opens the tab with its settings", async function (assert) {
      const router = this.owner.lookup("service:router");
      const transitionTo = sinon.stub(router, "transitionTo");
      let created = false;
      pretender.post("/s/admin/create-campaign", () => {
        created = true;
        return response({ success: "OK" });
      });

      await render(
        <template>
          <DPageHeader
            @headerActionComponent={{SubscriptionsAdminPluginActions}}
          />
          <DialogHolder />
        </template>
      );

      assert
        .dom(".d-page-action-button")
        .hasText(i18n("discourse_subscriptions.campaign.one_click_campaign"));

      await click(".d-page-action-button");
      assert.false(created, "asks for confirmation before creating");

      await click(".dialog-footer .btn-primary");
      assert.true(created, "posts to create-campaign");
      assert
        .dom(".dialog-body")
        .hasText(i18n("discourse_subscriptions.campaign.created"));

      await click(".dialog-footer .btn-primary");
      assert.true(
        transitionTo.calledWith(
          "adminFeatures.item.tab",
          "monetization",
          "subscriptions",
          "settings"
        ),
        "opens Subscriptions › Settings"
      );
    });
  }
);
