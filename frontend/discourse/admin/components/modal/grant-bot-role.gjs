import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import {
  BOT_ROLE_TIMEFRAMES,
  botRoleText as t,
  botRoleUntil,
  grantBotRole,
} from "discourse/admin/lib/bot-roles";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";

export default class GrantBotRole extends Component {
  @service dialog;
  @service router;

  formData = {
    timeframe: this.args.model.state?.timeframe ?? "week",
    ends_at: this.args.model.state?.expires_at
      ? moment(this.args.model.state.expires_at).format("YYYY-MM-DDTHH:mm")
      : null,
    key_saved: false,
  };
  timeZone = Intl.DateTimeFormat().resolvedOptions().timeZone;

  get role() {
    return this.args.model.role;
  }

  get isAdmin() {
    return this.role === "admin";
  }

  get warnAboutKey() {
    return this.isAdmin && this.args.model.oneTimeKeyVisible;
  }

  get title() {
    const { changing, bot } = this.args.model;
    return t(
      changing ? `change_title.${this.role}` : `grant_title.${this.role}`,
      {
        username: bot.username,
      }
    );
  }

  get submitLabel() {
    return this.args.model.changing
      ? "admin.bot_roles.change"
      : `admin.bot_roles.grant.${this.role}`;
  }

  get timeframes() {
    const presets = { day: "day", week: "week", month: "month" };
    const now = moment.utc();
    return BOT_ROLE_TIMEFRAMES.map((value) => ({
      value,
      title: t(`timeframe.${value}`),
      description: presets[value]
        ? botRoleUntil(now.clone().add(1, presets[value]).toDate())
        : t(`timeframe_description.${value}`),
    }));
  }

  @action
  validate(data, { addError, removeError }) {
    if (data.timeframe === "custom" && !(new Date(data.ends_at) > new Date())) {
      addError("ends_at", { message: t("future_deadline") });
    } else {
      removeError("ends_at");
    }
    if (this.warnAboutKey && !data.key_saved) {
      addError("key_saved", { message: t("save_key_first") });
    } else {
      removeError("key_saved");
    }
  }

  @action
  async submit({ timeframe, ends_at }) {
    const { bot, returnTo, returnId, onUpdate } = this.args.model;
    try {
      const result = await grantBotRole(bot.id, this.role, {
        timeframe,
        expires_at:
          timeframe === "custom" ? new Date(ends_at).toISOString() : undefined,
        return_to: returnTo,
        return_id: returnId,
      });
      this.args.closeModal();
      if (result.nonce) {
        this.router.transitionTo("second-factor-auth", {
          queryParams: { nonce: result.nonce },
        });
      } else {
        if (result.email_confirmation_required) {
          this.dialog.alert(t("email_sent", { username: bot.username }));
        }
        await onUpdate();
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DModal
      class="grant-bot-role-modal"
      @closeModal={{@closeModal}}
      @inline={{@inline}}
      @title={{this.title}}
    >
      <:body>
        <Form
          @data={{this.formData}}
          @onSubmit={{this.submit}}
          @validate={{this.validate}}
          as |form data|
        >
          <form.Alert @icon="circle-info" @type="info">
            {{t (concat "consequence." this.role) username=@model.bot.username}}
            {{#if this.isAdmin}}
              {{#if @model.activeKeys}}<p>{{t
                    "key_consequence"
                    count=@model.activeKeys
                  }}</p>{{/if}}
              <p>{{t "prompt_injection"}}</p>
            {{/if}}
          </form.Alert>
          {{#if this.warnAboutKey}}
            <form.Alert @icon="triangle-exclamation" @type="warning">{{t
                "copy_key_warning"
              }}</form.Alert>
            <form.Field
              @name="key_saved"
              @title={{t "key_saved"}}
              @type="checkbox"
              as |field|
            >
              <field.Control />
            </form.Field>
          {{/if}}
          <form.Field
            @format="full"
            @name="timeframe"
            @showTitle={{false}}
            @title={{t "duration"}}
            @type="radio-group"
            @validation="required"
            as |field|
          >
            <field.Control @title={{field.title}} as |group|>
              {{#each this.timeframes as |timeframe|}}
                <group.Radio @value={{timeframe.value}} as |radio|>
                  <radio.Title>{{timeframe.title}}</radio.Title>
                  <radio.Description
                  >{{timeframe.description}}</radio.Description>
                </group.Radio>
              {{/each}}
            </field.Control>
          </form.Field>
          {{#if (eq data.timeframe "custom")}}
            <form.Field
              @description={{t "timezone" zone=this.timeZone}}
              @format="large"
              @name="ends_at"
              @title={{t "ends_at"}}
              @type="input"
              @validation="required"
              as |field|
            >
              <field.Control @type="datetime-local" />
            </form.Field>
          {{/if}}
          {{#if (eq data.timeframe "forever")}}
            <form.Alert @icon="triangle-exclamation" @type="warning">{{t
                (concat "forever_warning." this.role)
              }}</form.Alert>
          {{/if}}
          <p class="grant-bot-role-modal__hint">{{t
              (if this.isAdmin "confirm_hint" "immediate_hint")
            }}</p>
          <form.Actions>
            <form.Submit @label={{this.submitLabel}} />
            <DModalCancel @close={{@closeModal}} />
          </form.Actions>
        </Form>
      </:body>
    </DModal>
  </template>
}
