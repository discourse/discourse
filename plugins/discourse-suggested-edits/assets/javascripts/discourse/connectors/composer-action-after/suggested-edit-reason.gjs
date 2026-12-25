import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";
import { SUGGEST_EDIT_ACTION } from "discourse/plugins/discourse-suggested-edits/discourse/lib/suggested-edits-api";

const MAX_REASON_LENGTH = 1000;

export default class SuggestedEditReason extends Component {
  @tracked inputRequestedFor = null;

  get model() {
    return this.args.outletArgs.model;
  }

  get shouldRender() {
    return this.model?.action === SUGGEST_EDIT_ACTION;
  }

  get inputRequested() {
    return this.inputRequestedFor === this.model;
  }

  get showInput() {
    return this.inputRequested || Boolean(this.reason);
  }

  get reason() {
    return this.model?.metaData?.reason || "";
  }

  @action
  showReasonInput() {
    this.inputRequestedFor = this.model;
  }

  @action
  onInput(event) {
    this.model.metaData.reason = event.target.value;
  }

  <template>
    {{#if this.shouldRender}}
      <span class="suggested-edit-reason">
        {{#if this.showInput}}
          <input
            aria-label={{i18n "discourse_suggested_edits.review.reason"}}
            class="suggested-edit-reason__input"
            maxlength={{MAX_REASON_LENGTH}}
            placeholder={{i18n
              "discourse_suggested_edits.composer.reason_placeholder"
            }}
            type="text"
            value={{this.reason}}
            {{on "input" this.onInput}}
            {{(if this.inputRequested dAutoFocus)}}
          />
        {{else}}
          <DButton
            class="suggested-edit-reason__link"
            @action={{this.showReasonInput}}
            @display="link"
            @icon="pen-to-square"
            @label="discourse_suggested_edits.composer.add_reason"
          />
        {{/if}}
      </span>
    {{/if}}
  </template>
}
