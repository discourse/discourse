import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import { render, rerender } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import CampaignBanner from "discourse/plugins/discourse-subscriptions/discourse/components/campaign-banner";

module("Integration | Component | CampaignBanner", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.discourse_subscriptions_enabled = true;
    this.siteSettings.discourse_subscriptions_campaign_enabled = true;
    this.siteSettings.discourse_subscriptions_campaign_banner_location =
      "Sidebar";
    this.siteSettings.discourse_subscriptions_campaign_amount_raised = 50;
    this.site.show_campaign_banner = true;
    const router = getOwner(this).lookup("service:router");
    sinon.stub(router, "currentRouteName").value("discovery.latest");
  });

  test("stops loading when contributors fail to load", async function (assert) {
    this.siteSettings.discourse_subscriptions_campaign_show_contributors = true;
    pretender.get("/s/contributors", () => response(503, {}));

    await render(
      <template><CampaignBanner @connectorName="before-topic-list" /></template>
    );

    assert.dom(".spinner").doesNotExist();
  });

  test("keeps the sidebar body class when another banner replaces it", async function (assert) {
    const list = tracked(false);

    await render(
      <template>
        {{#if list.value}}
          <CampaignBanner @connectorName="before-topic-list" />
        {{else}}
          <CampaignBanner @connectorName="after-topic-footer-buttons" />
        {{/if}}
      </template>
    );
    list.value = true;
    await rerender();

    assert.dom(document.body).hasClass("subscription-campaign-sidebar");
  });
});
