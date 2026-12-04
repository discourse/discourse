import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { Input } from "@ember/component";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import WatchedWord from "discourse/admin/models/watched-word";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { uniqueItemsFromArray } from "discourse/lib/array-tools";
import TagChooser from "discourse/select-kit/components/tag-chooser";
import WatchedWords from "discourse/select-kit/components/watched-words";
import DButton from "discourse/ui-kit/d-button";
import DTextField from "discourse/ui-kit/d-text-field";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectTag from "discourse/ui-kit/select/recipes/tags/d-select-tag";
import { renderSelectText } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/** The longest word the server stores; see `WatchedWord`'s length validation. */
const MAX_WORD_LENGTH = 100;

/** A word as the server stores it: trimmed, with each run of wildcards as one. */
function normalizeWord(word) {
  return (word ?? "").trim().replace(/\*+/g, "*");
}

/** A typed word or phrase as the picker's record. */
function wordRecord(word) {
  const name = word.trim();
  return { id: name, name };
}

function isTooLong(word) {
  return normalizeWord(word).length > MAX_WORD_LENGTH;
}

/** Whether a typed word can be saved. */
function isWord(word) {
  return normalizeWord(word).length > 0 && !isTooLong(word);
}

export default class WatchedWordForm extends Component {
  @service siteSettings;

  @tracked formSubmitted = false;
  @tracked isCaseSensitive = false;
  @tracked isHtml = false;
  @tracked replacement;
  @tracked replacementTags;

  /** @type {{ id?: number | string, name: string }[]} */
  @tracked selectedTags = [];

  /**
   * Every word the field has held since the form last saved, in the order each was first held,
   * so a removed one keeps its row and can be picked again.
   *
   * @type {string[]}
   */
  @tracked offered = [];

  /** @type {string[]} */
  @tracked words = [];

  // keyed by action so switching to another action's page hides it
  /** @type {{ text: string, actionKey: string } | null} */
  @tracked shownMessage = null;

  get message() {
    return this.shownMessage?.actionKey === this.args.actionKey
      ? this.shownMessage.text
      : null;
  }

  get submitDisabled() {
    return isEmpty(this.words);
  }

  get canReplace() {
    return this.args.actionKey === "replace";
  }

  get canTag() {
    return this.args.actionKey === "tag";
  }

  get canLink() {
    return this.args.actionKey === "link";
  }

  get wordOptions() {
    return uniqueItemsFromArray([...this.offered, ...this.words]).map(
      wordRecord
    );
  }

  get placeholderKey() {
    if (this.siteSettings.watched_words_regular_expressions) {
      return "admin.watched_words.form.placeholder_regexp";
    } else {
      return "admin.watched_words.form.placeholder";
    }
  }

  get isUniqueWord() {
    return !this.words.some((word) => this.existsAlready(word));
  }

  /**
   * Every word this action already watches, including any the page's search hides.
   *
   * @returns {{ word: string, action: string, case_sensitive: boolean }[]}
   */
  get #existingWords() {
    return (this.args.existingWords ?? []).filter(
      (content) => content.action === this.args.actionKey
    );
  }

  @action
  allowCreate(word) {
    return isWord(word) && !this.existsAlready(word);
  }

  /**
   * Whether the action already watches the word, matched as the server matches it: exactly for a
   * case-sensitive word, in any case otherwise.
   */
  @action
  existsAlready(word) {
    const typed = normalizeWord(word);
    if (!typed) {
      return false;
    }
    return this.#existingWords.some((content) =>
      content.case_sensitive
        ? content.word === typed
        : content.word.toLowerCase() === typed.toLowerCase()
    );
  }

  @action
  changeWords(words) {
    this.offered = uniqueItemsFromArray([
      ...this.offered,
      ...this.words,
      ...words,
    ]);
    this.words = words;
    if (!isEmpty(words)) {
      this.shownMessage = null;
    }
  }

  @action
  changeSelectedTags(tags) {
    this.selectedTags = tags;
    this.replacementTags = tags.map((t) =>
      typeof t.id === "number" ? { id: t.id, name: t.name } : { name: t.name }
    );
  }

  @action
  submitForm() {
    if (!this.isUniqueWord) {
      this.shownMessage = {
        text: i18n("admin.watched_words.form.exists"),
        actionKey: this.args.actionKey,
      };
      return;
    }

    if (!this.formSubmitted) {
      this.formSubmitted = true;

      const watchedWord = WatchedWord.create({
        words: this.words,
        replacement: this.canReplace || this.canLink ? this.replacement : null,
        replacementTags: this.canTag ? this.replacementTags : null,
        action: this.args.actionKey,
        isCaseSensitive: this.isCaseSensitive,
        isHtml: this.isHtml,
      });

      watchedWord
        .save()
        .then((result) => {
          this.offered = [];
          this.words = [];
          this.replacement = "";
          this.replacementTags = [];
          this.selectedTags = [];
          this.isCaseSensitive = false;
          this.isHtml = false;
          this.shownMessage = {
            text: i18n("admin.watched_words.form.success"),
            actionKey: this.args.actionKey,
          };
          if (result.words) {
            result.words.forEach((word) => {
              this.args.action(WatchedWord.create(word));
            });
          } else {
            this.args.action(result);
          }
        })
        .catch(popupAjaxError)
        .finally(() => {
          this.formSubmitted = false;
        });
    }
  }

  <template>
    <form class="watched-word-form" ...attributes>
      <div class="watched-word-input">
        <label for="watched-word">{{i18n
            "admin.watched_words.form.label"
          }}</label>
        {{! TODO (select-kit-replacement-cleanup) }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            class="watched-word-input-field"
            @allowCreate={{this.allowCreate}}
            @createOption={{wordRecord}}
            @disabled={{this.formSubmitted}}
            @id="watched-word"
            @identifier="watched-words"
            @multiple={{true}}
            @onChange={{this.changeWords}}
            @options={{this.wordOptions}}
            @texts={{hash placeholder=(i18n this.placeholderKey)}}
            @value={{this.words}}
          >
            <:empty as |state config|>
              {{#if (isTooLong state.query)}}
                {{i18n "admin.watched_words.form.too_long" max=MAX_WORD_LENGTH}}
              {{else if (this.existsAlready state.query)}}
                {{i18n "admin.watched_words.form.exists"}}
              {{else}}
                {{renderSelectText config "typeHint" (hash creates=true)}}
              {{/if}}
            </:empty>
          </DSelect>
        {{else}}
          {{! TODO (select-kit-replacement-cleanup) }}
          <WatchedWords
            @id="watched-words"
            @onChange={{this.changeWords}}
            @options={{hash
              filterPlaceholder=this.placeholderKey
              disabled=this.formSubmitted
            }}
            @value={{this.words}}
          />
        {{/if}}
      </div>

      {{#if this.canReplace}}
        <div class="watched-word-input">
          <label for="watched-replacement">{{i18n
              "admin.watched_words.form.replace_label"
            }}</label>
          <DTextField
            class="watched-word-input-field"
            @autocapitalize="off"
            @autocorrect="off"
            @disabled={{this.formSubmitted}}
            @id="watched-replacement"
            @placeholderKey="admin.watched_words.form.replace_placeholder"
            @value={{this.replacement}}
          />
        </div>
      {{/if}}

      {{#if this.canTag}}
        <div class="watched-word-input">
          <label for="watched-tag" id="watched-tag-label">{{i18n
              "admin.watched_words.form.tag_label"
            }}</label>
          {{! TODO (select-kit-replacement-cleanup) }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelectTag
              class="watched-word-input-field"
              @allowCreate={{true}}
              @ariaLabelledBy="watched-tag-label"
              @disabled={{this.formSubmitted}}
              @id="watched-tag"
              @ignoreRestrictions={{true}}
              @multiple={{true}}
              @onChange={{this.changeSelectedTags}}
              @value={{this.selectedTags}}
            />
          {{else}}
            {{! TODO (select-kit-replacement-cleanup) }}
            <TagChooser
              class="watched-word-input-field"
              @everyTag={{true}}
              @id="watched-tag"
              @onChange={{this.changeSelectedTags}}
              @options={{hash allowAny=true disabled=this.formSubmitted}}
              @tags={{this.selectedTags}}
            />
          {{/if}}
        </div>
      {{/if}}

      {{#if this.canLink}}
        <div class="watched-word-input">
          <label for="watched-link">{{i18n
              "admin.watched_words.form.link_label"
            }}</label>
          <DTextField
            class="watched-word-input-field"
            @autocapitalize="off"
            @autocorrect="off"
            @disabled={{this.formSubmitted}}
            @id="watched-link"
            @placeholderKey="admin.watched_words.form.link_placeholder"
            @value={{this.replacement}}
          />
        </div>
      {{/if}}

      <div class="watched-word-input">
        <label for="watched-case-sensitivity">{{i18n
            "admin.watched_words.form.case_sensitivity_label"
          }}</label>
        <label class="case-sensitivity-checkbox checkbox-label">
          <Input
            disabled={{this.formSubmitted}}
            @checked={{this.isCaseSensitive}}
            @type="checkbox"
          />
          {{i18n "admin.watched_words.form.case_sensitivity_description"}}
        </label>
      </div>

      {{#if this.canReplace}}
        <div class="watched-word-input">
          <label for="watched-html">{{i18n
              "admin.watched_words.form.html_label"
            }}</label>
          <label class="html-checkbox checkbox-label">
            <Input
              disabled={{this.formSubmitted}}
              @checked={{this.isHtml}}
              @type="checkbox"
            />
            {{i18n "admin.watched_words.form.html_description"}}
          </label>
        </div>
      {{/if}}

      <DButton
        class="btn-primary"
        type="submit"
        @action={{this.submitForm}}
        @disabled={{this.submitDisabled}}
        @label="admin.watched_words.form.add"
      />

      {{#if this.message}}
        <span class="success-message">{{this.message}}</span>
      {{/if}}
    </form>
  </template>
}
