import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import type {
  ToastButtonAction,
  ToastComponentArgs,
  ToastData,
} from "discourse/float-kit/lib/constants";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

interface DDefaultToastSignature {
  Element: HTMLDivElement;
  Args:
    | ToastComponentArgs
    | {
        /** A standalone body can also render data supplied by a menu or tooltip. */
        data: ToastData;
        /** Dismisses the containing float. */
        close?: () => void;
        toast?: never;
      };
}

export default class DDefaultToast extends Component<DDefaultToastSignature> {
  get data() {
    return this.args.toast?.options.data ?? this.args.data ?? {};
  }

  get progress() {
    if (this.args.toast?.options.autoClose) {
      return this.args;
    }
  }

  get showCloseButton() {
    return this.args.toast ? this.args.isFront : Boolean(this.args.close);
  }

  @action
  handleAction(button: Partial<ToastButtonAction>) {
    this.args.close?.();
    button.onClick?.();
  }

  <template>
    <div
      class={{dConcatClass
        "fk-d-default-toast"
        (concat "-" (or this.data.theme "default"))
        (if this.data.theme (concat "fk-d-default-toast--" this.data.theme))
        (if
          this.progress.toast.options.showProgressBar
          "fk-d-default-toast--has-progress"
        )
      }}
      ...attributes
    >
      {{#if this.progress}}
        {{#if this.progress.toast.options.showProgressBar}}
          <div class="fk-d-default-toast__progress-wrapper">
            <div
              class="fk-d-default-toast__progress-bar"
              style={{this.progress.progressBarStyle}}
              {{on "animationend" this.progress.onProgressComplete}}
            ></div>
          </div>
        {{else}}
          <div
            class="fk-d-default-toast__progress-bar --hidden"
            style={{this.progress.progressBarStyle}}
            {{on "animationend" this.progress.onProgressComplete}}
          ></div>
        {{/if}}
      {{/if}}

      {{#if this.showCloseButton}}
        <DButton
          class="fk-d-default-toast__close-btn"
          @action={{@close}}
          @ariaLabel="close"
          @icon="xmark"
        />
      {{/if}}

      {{#if this.data.icon}}
        <div class="fk-d-default-toast__icon">
          {{dIcon this.data.icon}}
        </div>
      {{/if}}

      <div class="fk-d-default-toast__content">
        {{#if this.data.title}}
          <div class="fk-d-default-toast__title">
            {{this.data.title}}
          </div>
        {{/if}}

        {{#let (or this.data.message this.data.description) as |message|}}
          {{#if message}}
            <div
              class="fk-d-default-toast__description fk-d-default-toast__message"
            >
              {{#if this.data.isHtmlMessage}}
                {{trustHTML message}}
              {{else}}
                {{message}}
              {{/if}}
            </div>
          {{/if}}
        {{/let}}
      </div>

      {{#if this.data.action}}
        <DButton
          class="fk-d-default-toast__action-btn btn-primary btn-small"
          @action={{this.handleAction}}
          @actionParam={{this.data.action}}
          @translatedLabel={{this.data.action.label}}
        />
      {{else}}
        {{#each this.data.actions as |toastAction|}}
          {{#if toastAction.action}}
            <DButton
              class={{toastAction.class}}
              @action={{fn
                toastAction.action
                (hash data=this.data close=@close)
              }}
              @icon={{toastAction.icon}}
              @translatedLabel={{toastAction.label}}
            />
          {{/if}}
        {{/each}}
      {{/if}}

      {{#if this.data.cancel}}
        <DButton
          class="fk-d-default-toast__cancel-btn btn-small"
          @action={{this.handleAction}}
          @actionParam={{this.data.cancel}}
          @translatedLabel={{or this.data.cancel.label (i18n "cancel")}}
        />
      {{/if}}
    </div>
  </template>
}
