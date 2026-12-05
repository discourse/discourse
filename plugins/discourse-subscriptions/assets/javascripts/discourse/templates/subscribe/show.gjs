import { Input } from "@ember/component";
import { fn, hash } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import { trustHTML } from "@ember/template";
import DButton from "discourse/ui-kit/d-button";
import dLoadingSpinner from "discourse/ui-kit/helpers/d-loading-spinner";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import LoginRequired from "../../components/login-required.gjs";
import PaymentOptions from "../../components/payment-options.gjs";
import SubscribeCaProvinceSelect from "../../components/subscribe-ca-province-select.js";
import SubscribeCard from "../../components/subscribe-card.gjs";
import SubscribeCountrySelect from "../../components/subscribe-country-select.js";
import SubscribeUsStateSelect from "../../components/subscribe-us-state-select.js";
import {
  caProvinceOptions,
  countryOptions,
  usStateOptions,
} from "../../lib/address-options.js";

export default <template>
  <div class="discourse-subscriptions-section-columns">
    <div class="section-column discourse-subscriptions-confirmation-billing">
      <h2>
        {{@controller.model.product.name}}
      </h2>

      <hr />

      <p>
        {{trustHTML @controller.model.product.description}}
      </p>
    </div>

    <div class="section-column">
      {{#if @controller.canPurchase}}
        <h2>
          {{i18n "discourse_subscriptions.subscribe.card.title"}}
        </h2>

        <hr />

        <PaymentOptions
          @onSelectPlan={{fn (mut @controller.selectedPlan)}}
          @plans={{@controller.model.plans}}
          @selectedPlan={{@controller.selectedPlan}}
        />

        <hr />

        <SubscribeCard @cardElement={{@controller.cardElement}} />

        {{#if @controller.loading}}
          {{dLoadingSpinner}}
        {{else if @controller.isAnonymous}}
          <LoginRequired />
        {{else}}
          <Input
            class="subscribe-name"
            name="cardholder_name"
            placeholder={{i18n
              "discourse_subscriptions.subscribe.cardholder_name"
            }}
            @type="text"
            @value={{@controller.cardholderName}}
          />
          <div class="address-fields">
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if @controller.siteSettings.enable_new_select_controls}}
              <DSelect
                class="subscribe-address-country-select"
                @onChange={{@controller.changeCountry}}
                @options={{(countryOptions)}}
                @texts={{hash
                  ariaLabel=(i18n
                    "discourse_subscriptions.subscribe.cardholder_address.country"
                  )
                  placeholder=(i18n
                    "discourse_subscriptions.subscribe.cardholder_address.country"
                  )
                }}
                @value={{@controller.cardholderAddress.country}}
                @valueField="value"
              />
            {{else}}
              <SubscribeCountrySelect
                @onChange={{@controller.changeCountry}}
                @value={{@controller.cardholderAddress.country}}
              />
            {{/if}}
            <Input
              class="subscribe-address-postal-code"
              name="cardholder_postal_code"
              placeholder={{i18n
                "discourse_subscriptions.subscribe.cardholder_address.postal_code"
              }}
              @type="text"
              @value={{@controller.cardholderAddress.postalCode}}
            />
          </div>
          <Input
            class="subscribe-address-line1"
            name="cardholder_line1"
            placeholder={{i18n
              "discourse_subscriptions.subscribe.cardholder_address.line1"
            }}
            @type="text"
            @value={{@controller.cardholderAddress.line1}}
          />
          <div class="address-fields">
            <Input
              class="subscribe-address-city"
              name="cardholder_city"
              placeholder={{i18n
                "discourse_subscriptions.subscribe.cardholder_address.city"
              }}
              @type="text"
              @value={{@controller.cardholderAddress.city}}
            />
            {{#if @controller.isCountryUS}}
              {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
              {{#if @controller.siteSettings.enable_new_select_controls}}
                <DSelect
                  class="subscribe-address-state-select"
                  @onChange={{@controller.changeState}}
                  @options={{(usStateOptions)}}
                  @texts={{hash
                    ariaLabel=(i18n
                      "discourse_subscriptions.subscribe.cardholder_address.state"
                    )
                    placeholder=(i18n
                      "discourse_subscriptions.subscribe.cardholder_address.state"
                    )
                  }}
                  @value={{@controller.cardholderAddress.state}}
                  @valueField="value"
                />
              {{else}}
                <SubscribeUsStateSelect
                  @onChange={{@controller.changeState}}
                  @value={{@controller.cardholderAddress.state}}
                />
              {{/if}}
            {{else if @controller.isCountryCA}}
              {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
              {{#if @controller.siteSettings.enable_new_select_controls}}
                <DSelect
                  class="subscribe-address-state-select"
                  @onChange={{@controller.changeState}}
                  @options={{(caProvinceOptions)}}
                  @texts={{hash
                    ariaLabel=(i18n
                      "discourse_subscriptions.subscribe.cardholder_address.province"
                    )
                    placeholder=(i18n
                      "discourse_subscriptions.subscribe.cardholder_address.province"
                    )
                  }}
                  @value={{@controller.cardholderAddress.state}}
                  @valueField="value"
                />
              {{else}}
                <SubscribeCaProvinceSelect
                  @onChange={{@controller.changeState}}
                  @value={{@controller.cardholderAddress.state}}
                />
              {{/if}}
            {{else}}
              <Input
                class="subscribe-address-state"
                name="cardholder_state"
                placeholder={{i18n
                  "discourse_subscriptions.subscribe.cardholder_address.state"
                }}
                @type="text"
                @value={{@controller.cardholderAddress.state}}
              />
            {{/if}}
          </div>

          <Input
            class="subscribe-promo-code"
            name="promo_code"
            placeholder={{i18n "discourse_subscriptions.subscribe.promo_code"}}
            @type="text"
            @value={{@controller.promoCode}}
          />

          <DButton
            class="btn btn-primary btn-payment"
            @action={{@controller.stripePaymentHandler}}
            @disabled={{@controller.loading}}
            @label="discourse_subscriptions.plans.payment_button"
          />
        {{/if}}
      {{else}}
        <h2>{{i18n "discourse_subscriptions.subscribe.already_purchased"}}</h2>

        <LinkTo
          class="btn btn-primary"
          @model={{@controller.currentUser.username}}
          @route="user.billing.subscriptions"
        >
          {{i18n "discourse_subscriptions.subscribe.go_to_billing"}}
        </LinkTo>
      {{/if}}
    </div>
  </div>
</template>
