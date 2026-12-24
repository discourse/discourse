import { Input } from "@ember/component";
import DButton from "discourse/ui-kit/d-button";
import DPageHeaderActions from "discourse/ui-kit/d-page-header-actions";
import { i18n } from "discourse-i18n";
import CreateCouponForm from "discourse/plugins/discourse-subscriptions/discourse/components/create-coupon-form";
import SubscriptionsStripeUnconfigured from "../../../components/subscriptions-stripe-unconfigured.gjs";

export default <template>
  {{#if @controller.model.unconfigured}}
    <SubscriptionsStripeUnconfigured />
  {{else}}
    {{#if @controller.model}}
      <table class="table discourse-patrons-table">
        <thead>
          <th>{{i18n "discourse_subscriptions.admin.coupons.code"}}</th>
          <th>{{i18n "discourse_subscriptions.admin.coupons.discount"}}</th>
          <th>{{i18n
              "discourse_subscriptions.admin.coupons.times_redeemed"
            }}</th>
          <th>{{i18n "discourse_subscriptions.admin.coupons.active"}}</th>
          <th>{{i18n "discourse_subscriptions.admin.coupons.actions"}}</th>
        </thead>
        <tbody>
          {{#each @controller.model as |coupon|}}
            <tr>
              <td>{{coupon.code}}</td>
              <td>{{coupon.discount}}</td>
              <td>{{coupon.times_redeemed}}</td>
              <td>
                <Input
                  @checked={{coupon.active}}
                  @type="checkbox"
                  {{on "click" (fn @controller.toggleActive coupon)}}
                />
              </td>
              <td>
                <DButton
                  class="btn-danger btn btn-icon btn-no-text"
                  @action={{fn @controller.deleteCoupon coupon}}
                  @icon="trash-can"
                />
              </td>
            </tr>
          {{/each}}
        </tbody>
      </table>
    {{/if}}

    {{#unless @controller.creating}}
      <DPageHeaderActions>
        <:default as |actions|>
          <actions.Primary
            class="create-coupon"
            @action={{@controller.openCreateForm}}
            @icon="plus"
            @label="discourse_subscriptions.admin.coupons.create"
          />
        </:default>
        <:inPlace>
          <DButton
            class="btn btn-icon btn-primary create-coupon"
            @action={{@controller.openCreateForm}}
            @icon="plus"
            @label="discourse_subscriptions.admin.coupons.create"
            @title="discourse_subscriptions.admin.coupons.create"
          />
        </:inPlace>
      </DPageHeaderActions>
    {{/unless}}

    {{#if @controller.creating}}
      <CreateCouponForm
        @cancel={{@controller.closeCreateForm}}
        @create={{@controller.createNewCoupon}}
      />
    {{/if}}
  {{/if}}
</template>
