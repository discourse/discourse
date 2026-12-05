import { Input } from "@ember/component";
import { fn, hash } from "@ember/helper";
import { on } from "@ember/modifier";
import withEventValue from "discourse/helpers/with-event-value";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { i18n } from "discourse-i18n";

export default <template>
  <h4>{{i18n "discourse_subscriptions.admin.plans.title"}}</h4>

  <form class="form-horizontal">
    <p>
      <label for="product">
        {{i18n "discourse_subscriptions.admin.products.product.name"}}
      </label>

      <input
        disabled
        name="product_name"
        type="text"
        value={{@controller.model.product.name}}
      />
    </p>

    <p>
      <label for="name">
        {{i18n "discourse_subscriptions.admin.plans.plan.nickname"}}
      </label>

      <input
        name="name"
        type="text"
        value={{@controller.model.plan.nickname}}
        {{on
          "input"
          (withEventValue (fn (mut @controller.model.plan.nickname)))
        }}
      />

      <div class="control-instructions">
        {{i18n "discourse_subscriptions.admin.plans.plan.nickname_help"}}
      </div>
    </p>

    <p>
      <label for="interval" id="plan-group-label">
        {{i18n "discourse_subscriptions.admin.plans.plan.group"}}
      </label>

      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelectGroup
          class="plan-group"
          @ariaLabelledBy="plan-group-label"
          @clearMode="button"
          @emit="names"
          @onChange={{fn (mut @controller.model.plan.metadata.group_name)}}
          @options={{@controller.model.groups}}
          @texts={{hash
            placeholder=(i18n
              "discourse_subscriptions.admin.plans.plan.no_group"
            )
          }}
          @value={{@controller.heldGroupName}}
        />
      {{else}}
        <ComboBox
          @content={{@controller.availableGroups}}
          @onChange={{fn (mut @controller.model.plan.metadata.group_name)}}
          @value={{@controller.selectedGroup}}
          @valueProperty="name"
        />
      {{/if}}

      <div class="control-instructions">
        {{i18n "discourse_subscriptions.admin.plans.plan.group_help"}}
      </div>
    </p>

    <p>
      <label for="amount" id="plan-amount-label">
        {{i18n "discourse_subscriptions.admin.plans.plan.amount"}}
      </label>

      {{#if @controller.planFieldDisabled}}
        <input
          class="plan-amount plan-currency"
          disabled
          type="text"
          value={{@controller.model.plan.currency}}
        />
      {{else}}
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if @controller.siteSettings.enable_new_select_controls}}
          <DSelect
            class="plan-currency-select"
            @ariaLabelledBy="plan-amount-label"
            @clearMode="never"
            @onChange={{fn (mut @controller.model.plan.currency)}}
            @options={{@controller.currencies}}
            @value={{@controller.model.plan.currency}}
          />
        {{else}}
          <ComboBox
            @content={{@controller.currencies}}
            @disabled={{@controller.planFieldDisabled}}
            @onChange={{fn (mut @controller.model.plan.currency)}}
            @value={{@controller.model.plan.currency}}
          />
        {{/if}}
      {{/if}}

      <input
        class="plan-amount"
        disabled={{@controller.planFieldDisabled}}
        name="name"
        type="text"
        value={{@controller.model.plan.amountDollars}}
        {{on
          "input"
          (withEventValue (fn (mut @controller.model.plan.amountDollars)))
        }}
      />
    </p>

    <p>
      <label for="recurring">
        {{i18n "discourse_subscriptions.admin.plans.plan.recurring"}}
      </label>

      {{#if @controller.planFieldDisabled}}
        <Input
          disabled
          name="recurring"
          @checked={{@controller.model.plan.isRecurring}}
          @type="checkbox"
        />
      {{else}}
        <Input
          name="recurring"
          @checked={{@controller.model.plan.isRecurring}}
          @type="checkbox"
          {{on "change" @controller.changeRecurring}}
        />
      {{/if}}
    </p>

    {{#if @controller.model.plan.isRecurring}}
      <p>
        <label for="interval" id="plan-interval-label">
          {{i18n "discourse_subscriptions.admin.plans.plan.interval"}}
        </label>

        {{#if @controller.planFieldDisabled}}
          <input disabled type="text" value={{@controller.selectedInterval}} />
        {{else}}
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if @controller.siteSettings.enable_new_select_controls}}
            <DSelect
              class="plan-interval"
              @ariaLabelledBy="plan-interval-label"
              @clearMode="never"
              @onChange={{fn (mut @controller.selectedInterval)}}
              @options={{@controller.availableIntervals}}
              @value={{@controller.selectedInterval}}
              @variant="static"
            />
          {{else}}
            <ComboBox
              @content={{@controller.availableIntervals}}
              @onChange={{fn (mut @controller.selectedInterval)}}
              @value={{@controller.selectedInterval}}
              @valueProperty="name"
            />
          {{/if}}
        {{/if}}
      </p>

      <p>
        <label for="trial">
          {{i18n "discourse_subscriptions.admin.plans.plan.trial"}}
          ({{i18n "discourse_subscriptions.optional"}})
        </label>

        <input
          name="trial"
          type="text"
          value={{@controller.model.plan.trial_period_days}}
          {{on
            "input"
            (withEventValue (fn (mut @controller.model.plan.trial_period_days)))
          }}
        />

        <div class="control-instructions">
          {{i18n "discourse_subscriptions.admin.plans.plan.trial_help"}}
        </div>
      </p>
    {{/if}}

    <p>
      <label for="active">
        {{i18n "discourse_subscriptions.admin.plans.plan.active"}}
      </label>
      <Input
        name="active"
        @checked={{@controller.model.plan.active}}
        @type="checkbox"
      />
    </p>
  </form>

  <section>
    <hr />

    <p class="control-instructions">
      {{i18n "discourse_subscriptions.admin.plans.operations.create_help"}}
    </p>

    <div class="pull-right">
      {{#if @controller.model.plan.isNew}}
        <DButton
          class="btn btn-primary"
          @action={{@controller.createPlan}}
          @icon="plus"
          @label="discourse_subscriptions.admin.plans.operations.create"
        />
      {{else}}
        <DButton
          class="btn btn-primary"
          @action={{@controller.updatePlan}}
          @icon="check"
          @label="discourse_subscriptions.admin.plans.operations.update"
        />
      {{/if}}
    </div>
  </section>
</template>
