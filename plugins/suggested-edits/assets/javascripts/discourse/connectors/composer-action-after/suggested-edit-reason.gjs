import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import DTextField from "discourse/ui-kit/d-text-field";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";
import { SUGGEST_EDIT_ACTION } from "discourse/plugins/suggested-edits/discourse/lib/suggested-edits-api";

const MAX_REASON_LENGTH = 1000;

export default class SuggestedEditReason extends Component {
  #inputState = tracked(null);

  get model() {
    return this.args.outletArgs.model;
  }

  get shouldRender() {
    return this.model?.action === SUGGEST_EDIT_ACTION;
  }

  get inputState() {
    const state = this.#inputState.value;
    return state?.model === this.model ? state : null;
  }

  get showInput() {
    return this.inputState?.open ?? Boolean(this.model.metaData.originalReason);
  }

  @action
  toggleInput() {
    this.#inputState.value = { model: this.model, open: !this.showInput };
  }

  @action
  onKeyDown(event) {
    if (event.key === "Escape" && !event.isComposing) {
      event.preventDefault();
      event.stopPropagation();
      this.toggleInput();
    }
  }

  <template>
    {{#if this.shouldRender}}
      <span class="suggested-edit-reason">
        {{#if this.showInput}}
          <DTextField
            aria-label={{i18n "suggested_edits.review.reason"}}
            class="suggested-edit-reason__input"
            @maxLength={{MAX_REASON_LENGTH}}
            @placeholderKey="suggested_edits.composer.reason_placeholder"
            @value={{this.model.metaData.reason}}
            {{on "keydown" this.onKeyDown}}
            {{(if this.inputState dAutoFocus)}}
          />
          <DButton
            class="suggested-edit-reason__close btn-transparent btn-small"
            @action={{this.toggleInput}}
            @ariaLabel="suggested_edits.composer.done_editing_reason"
            @icon="check"
            @title="suggested_edits.composer.done_editing_reason"
          />
        {{else}}
          <DButton
            class="suggested-edit-reason__link"
            @action={{this.toggleInput}}
            @display="link"
            @icon="suggested-edits"
            @label={{if
              this.model.metaData.reason
              "suggested_edits.composer.edit_reason"
              "suggested_edits.composer.add_reason"
            }}
            {{(if this.inputState dAutoFocus)}}
          />
        {{/if}}
      </span>
    {{/if}}
  </template>
}
