import Component from "@glimmer/component";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import dUniqueId from "discourse/ui-kit/helpers/d-unique-id";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";

// Changes are whole lines, but the last line break only gets in the way of typing.
function lineEnding({ before_text, after_text }) {
  return (after_text || before_text).endsWith("\n") ? "\n" : "";
}

function withoutLineEnding(text, change) {
  return lineEnding(change) && text.endsWith("\n") ? text.slice(0, -1) : text;
}

export default class SuggestedEditItemEditor extends Component {
  get fields() {
    const { drafts } = this.args.review;
    return drafts.map(({ change, text }, index) => ({
      id: change.id,
      change,
      text: withoutLineEnding(text, change),
      isFirst: index === 0,
      partLabel:
        drafts.length > 1 &&
        i18n("discourse_suggested_edits.review.full_post.edit_part", {
          part: index + 1,
          total: drafts.length,
        }),
    }));
  }

  @action
  update(change, event) {
    const { value } = event.target;
    this.args.review.updateDraft(change, value && value + lineEnding(change));
  }

  <template>
    {{#let (dUniqueId) as |titleId|}}
      <div
        aria-labelledby={{titleId}}
        class="suggested-edit-item-editor"
        role="group"
      >
        <div class="suggested-edit-item-editor__title" id={{titleId}}>
          <span
            aria-hidden="true"
            class="suggested-edit-badge --selected"
          >{{@item.number}}</span>
          <strong>{{i18n
              "discourse_suggested_edits.review.full_post.editing"
              number=@item.number
            }}</strong>
          <span
            class="suggested-edit-item-editor__item-label"
          >{{@item.label}}</span>
        </div>

        <div class="suggested-edit-item-editor__fields">
          {{#each this.fields key="id" as |field|}}
            {{#let (dUniqueId) as |fieldId|}}
              {{#if field.partLabel}}
                <label for={{fieldId}}>{{field.partLabel}}</label>
              {{/if}}
              <textarea
                aria-labelledby={{unless field.partLabel titleId}}
                class="suggested-edit-item-editor__textarea"
                id={{fieldId}}
                value={{field.text}}
                {{on "input" (fn this.update field.change)}}
                {{(if field.isFirst dAutoFocus)}}
              ></textarea>
            {{/let}}
          {{/each}}
        </div>

        <div class="suggested-edit-item-editor__actions">
          <DButton
            class="btn-primary suggested-edit-item-editor__save"
            @action={{@review.saveEdit}}
            @disabled={{@disabled}}
            @label="discourse_suggested_edits.review.full_post.save_edit"
          />
          <DButton
            class="btn-default suggested-edit-item-editor__cancel"
            @action={{@onCancel}}
            @label="discourse_suggested_edits.review.cancel_edit"
          />
        </div>
      </div>
    {{/let}}
  </template>
}
