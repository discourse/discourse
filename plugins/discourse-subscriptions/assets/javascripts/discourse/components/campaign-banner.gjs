import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { later } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { ajax } from "discourse/lib/ajax";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import formatCurrency from "../helpers/format-currency.js";

const SIDEBAR_BODY_CLASS = "subscription-campaign-sidebar";

export default class CampaignBanner extends Component {
  @service currentUser;
  @service keyValueStore;
  @service router;
  @service site;
  @service siteSettings;

  @tracked contributors = [];
  @tracked dismissed = false;
  @tracked loading = false;

  constructor() {
    super(...arguments);

    // add background-image url to stylesheet
    if (this.backgroundImageUrl) {
      const backgroundUrl = `url(${this.backgroundImageUrl}`.replace(/\\/g, "");
      if (
        document.documentElement.style.getPropertyValue(
          "--campaign-background-image"
        ) !== backgroundUrl
      ) {
        document.documentElement.style.setProperty(
          "--campaign-background-image",
          backgroundUrl
        );
      }
    }

    if (this.isSidebar && this.shouldShow && this.site.desktopView) {
      document.body.classList.add(SIDEBAR_BODY_CLASS);
    } else {
      document.body.classList.remove(SIDEBAR_BODY_CLASS);
    }

    // makes sure to only play animation once, & not repeat on reload
    if (this.isGoalMet) {
      const successAnimationKey = this.keyValueStore.get(
        "campaign_success_animation"
      );

      if (!successAnimationKey) {
        later(() => {
          this.keyValueStore.set({
            key: "campaign_success_animation",
            value: Date.now(),
          });
          document.body.classList.add("success-animation-off");
        }, 7000);
      } else {
        document.body.classList.add("success-animation-off");
      }
    }

    if (
      this.currentUser &&
      this.showContributors &&
      this.siteSettings.discourse_subscriptions_enabled &&
      this.siteSettings.discourse_subscriptions_campaign_enabled
    ) {
      this.loading = true;
      ajax("/s/contributors", { method: "get" }).then((result) => {
        this.contributors = result;
        this.loading = false;
      });
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    document.body.classList.remove(SIDEBAR_BODY_CLASS);
  }

  get dropShadowColor() {
    return this.siteSettings
      .discourse_subscriptions_campaign_banner_shadow_color;
  }

  get backgroundImageUrl() {
    return this.siteSettings.discourse_subscriptions_campaign_banner_bg_image;
  }

  get isSidebar() {
    return (
      this.siteSettings.discourse_subscriptions_campaign_banner_location ===
      "Sidebar"
    );
  }

  get subscribers() {
    return this.siteSettings.discourse_subscriptions_campaign_subscribers;
  }

  get subscriberGoal() {
    return (
      this.siteSettings.discourse_subscriptions_campaign_type === "Subscribers"
    );
  }

  get currency() {
    return this.siteSettings.discourse_subscriptions_currency;
  }

  get amountRaised() {
    return this.siteSettings.discourse_subscriptions_campaign_amount_raised;
  }

  get goalTarget() {
    return this.siteSettings.discourse_subscriptions_campaign_goal;
  }

  get product() {
    return this.siteSettings.discourse_subscriptions_campaign_product;
  }

  get pricingTableEnabled() {
    return this.siteSettings.discourse_subscriptions_pricing_table_enabled;
  }

  get showContributors() {
    return this.siteSettings.discourse_subscriptions_campaign_show_contributors;
  }

  get bannerInfoStyle() {
    if (!this.backgroundImageUrl) {
      return "";
    }

    return `background-image: linear-gradient(
        0deg,
        rgba(var(--secondary-rgb), 0.75) 0%,
        rgba(var(--secondary-rgb), 0.75) 100%),
        var(--campaign-background-image);
      background-size: cover;
      background-repeat: no-repeat;`;
  }

  get shouldShow() {
    const routeName = this.router.currentRouteName;
    if (!routeName) {
      return false;
    }
    // do not show on admin or subscriptions pages
    const showOnRoute =
      routeName !== "discovery.s" &&
      !routeName.split(".")[0].includes("admin") &&
      routeName.split(".")[0] !== "subscribe" &&
      routeName.split(".")[0] !== "subscriptions";

    if (!this.site.show_campaign_banner) {
      return false;
    }

    // make sure not to render above main container when inside a topic
    if (
      this.args.connectorName === "above-main-container" &&
      routeName.includes("topic")
    ) {
      return false;
    }

    return (
      showOnRoute &&
      this.currentUser &&
      this.siteSettings.discourse_subscriptions_campaign_enabled &&
      this.visible
    );
  }

  get visible() {
    const dismissedBannerKey = this.keyValueStore.get(
      "dismissed_campaign_banner"
    );
    const threeMonths = 2628000000 * 3;

    const bannerDismissedTime = new Date(dismissedBannerKey);
    const now = Date.now();

    return (
      (!dismissedBannerKey || now - bannerDismissedTime > threeMonths) &&
      !this.dismissed
    );
  }

  get subscribeRoute() {
    if (this.pricingTableEnabled) {
      return "subscriptions";
    }
    return "subscribe";
  }

  get isGoalMet() {
    const currentVolume = this.subscriberGoal
      ? this.subscribers
      : this.amountRaised;
    return currentVolume >= this.goalTarget;
  }

  @action
  dismissBanner() {
    this.dismissed = true;
    this.keyValueStore.set({
      key: "dismissed_campaign_banner",
      value: Date.now(),
    });
    document.body.classList.remove(SIDEBAR_BODY_CLASS);
  }

  <template>
    <div class={{if this.isGoalMet "goal-met"}} ...attributes>
      {{#if this.shouldShow}}
        <div
          class="campaign-banner"
          style={{trustHTML
            (concat "box-shadow: 5px 5px #" this.dropShadowColor)
          }}
        >
          <DButton class="close" @action={{this.dismissBanner}} @icon="xmark" />

          <div
            class="campaign-banner-info"
            style={{trustHTML this.bannerInfoStyle}}
          >
            {{#if this.isGoalMet}}
              <h2 class="campaign-banner-info-header">
                {{i18n "discourse_subscriptions.campaign.success_title"}}
              </h2>

              <p class="campaign-banner-info-description">
                {{i18n "discourse_subscriptions.campaign.success_body"}}
              </p>
            {{else}}
              <h2 class="campaign-banner-info-header">
                {{i18n "discourse_subscriptions.campaign.title"}}
              </h2>

              <p class="campaign-banner-info-description">
                {{i18n "discourse_subscriptions.campaign.body"}}
              </p>

              {{#if this.product}}
                <LinkTo
                  class="btn btn-primary campaign-banner-info-button"
                  @disabled={{this.product.subscribed}}
                  @model={{this.product}}
                  @route="subscribe.show"
                >
                  {{dIcon "far-heart"}}
                  {{dIcon "heart" class="hover-heart"}}
                  {{i18n "discourse_subscriptions.campaign.button"}}
                </LinkTo>
              {{else}}
                <LinkTo
                  class="btn btn-primary campaign-banner-info-button"
                  @route={{this.subscribeRoute}}
                >
                  {{dIcon "far-heart"}}
                  {{dIcon "heart" class="hover-heart"}}
                  {{i18n "discourse_subscriptions.campaign.button"}}
                </LinkTo>
              {{/if}}
            {{/if}}
          </div>

          <div class="campaign-banner-progress">
            {{#if this.isGoalMet}}
              <div class="fireworks">
                <div class="before"></div>
                <div class="after"></div>
              </div>

              <div class="campaign-banner-progress-success"></div>

              {{#if this.subscriberGoal}}
                <p class="campaign-banner-progress-description">
                  {{trustHTML
                    (i18n
                      "discourse_subscriptions.campaign.goal_comparison"
                      current=this.subscribers
                      goal=this.goalTarget
                    )
                  }}
                  {{i18n "discourse_subscriptions.campaign.subscribers"}}
                </p>
              {{else}}
                <p class="campaign-banner-progress-description">
                  {{trustHTML
                    (i18n
                      "discourse_subscriptions.campaign.goal_comparison"
                      current=(formatCurrency this.currency this.amountRaised)
                      goal=(formatCurrency this.currency this.goalTarget)
                    )
                  }}
                  {{i18n "discourse_subscriptions.campaign.raised"}}
                </p>

                {{#if this.showContributors}}
                  <DConditionalLoadingSpinner
                    @condition={{this.loading}}
                    @size="small"
                  >
                    <div class="campaign-banner-progress-users">
                      <p class="campaign-banner-progress-users-title">
                        <strong>
                          {{i18n
                            "discourse_subscriptions.campaign.recent_contributors"
                          }}
                        </strong>
                      </p>

                      <div class="campaign-banner-progress-users-avatars">
                        {{#each this.contributors as |contributor|}}
                          {{dAvatar
                            contributor
                            avatarTemplatePath="avatar_template"
                            usernamePath="username"
                            namePath="name"
                            imageSize="small"
                          }}
                        {{/each}}
                      </div>
                    </div>
                  </DConditionalLoadingSpinner>
                {{/if}}
              {{/if}}
            {{else}}
              {{#if this.subscriberGoal}}
                <progress
                  class="campaign-banner-progress-bar"
                  max={{this.siteSettings.discourse_subscriptions_campaign_goal}}
                  value={{this.subscribers}}
                ></progress>

                <p class="campaign-banner-progress-description">
                  {{trustHTML
                    (i18n
                      "discourse_subscriptions.campaign.goal_comparison"
                      current=this.subscribers
                      goal=this.goalTarget
                    )
                  }}
                  {{i18n "discourse_subscriptions.campaign.subscribers"}}
                </p>
              {{else}}
                <progress
                  class="campaign-banner-progress-bar"
                  max={{this.siteSettings.discourse_subscriptions_campaign_goal}}
                  value={{this.amountRaised}}
                ></progress>

                <p class="campaign-banner-progress-description">
                  {{trustHTML
                    (i18n
                      "discourse_subscriptions.campaign.goal_comparison"
                      current=(formatCurrency this.currency this.amountRaised)
                      goal=(formatCurrency this.currency this.goalTarget)
                    )
                  }}
                  {{i18n "discourse_subscriptions.campaign.raised"}}
                </p>
              {{/if}}

              {{#if this.showContributors}}
                <DConditionalLoadingSpinner
                  @condition={{this.loading}}
                  @size="small"
                >
                  <div class="campaign-banner-progress-users">
                    <p class="campaign-banner-progress-users-title">
                      <strong>
                        {{i18n
                          "discourse_subscriptions.campaign.recent_contributors"
                        }}
                      </strong>
                    </p>

                    <div class="campaign-banner-progress-users-avatars">
                      {{#each this.contributors as |contributor|}}
                        {{dAvatar
                          contributor
                          avatarTemplatePath="avatar_template"
                          usernamePath="username"
                          namePath="name"
                          imageSize="small"
                        }}
                      {{/each}}
                    </div>
                  </div>
                </DConditionalLoadingSpinner>
              {{/if}}
            {{/if}}
          </div>
        </div>
      {{/if}}
    </div>
  </template>
}
