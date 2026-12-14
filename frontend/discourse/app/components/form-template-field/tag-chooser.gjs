import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action, set } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { uniqueItemsFromArray } from "discourse/lib/array-tools";
import { markFormTemplateAnswerEdited } from "discourse/lib/form-template-validation";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default class TagChooserField extends Component {
  @service composer;
  @service dialog;

  #changed = tracked(false);

  get required() {
    return this.args.validations?.required && !this.unavailableAnswer;
  }

  get unavailableAnswer() {
    if (!this.composer.model?.formSubmission || this.#changed.value) {
      return false;
    }
    const saved = this.args.value;
    const values = Array.isArray(saved) ? saved : [saved];
    return (
      saved?.length &&
      !this.formattedChoices.some(
        ({ name, display }) => values.includes(name) || values.includes(display)
      )
    );
  }

  get formattedChoices() {
    if (!this.args.choices) {
      return [];
    }

    const tagChoices = this.args.attributes?.tag_choices || {};

    return this.args.choices.map((tag) => ({
      id: tag.id,
      name: tag.name,
      display: tagChoices[tag.name]
        ? tagChoices[tag.name]
        : (tag.name || "").replace(/-/g, " ").toUpperCase(),
    }));
  }

  get filteredSelectedValues() {
    return this.tags.filter((tag) =>
      this.formattedChoices.some((choice) => choice.id === this._tagId(tag))
    );
  }

  get selectedTags() {
    return this.tags.filter((tag) =>
      this.args.choices.some((choice) => choice.id === this._tagId(tag))
    );
  }

  get tags() {
    return this.composer.get("model.tags") || [];
  }

  @action
  dropdownSyncWithComposerTags() {
    if (!this.args.onChange) {
      return;
    }

    if (this.selectedTags.length > 1) {
      // the composer mini tag chooser can allow multiple tags
      // so if the user chooses multiple tags directly in this component
      // we will display an error to prevent it
      this.dialog.alert(
        i18n("admin.form_templates.errors.multiple_tags_not_allowed", {
          tag_name: this.args.attributes.tag_group,
        })
      );

      const selectedTagIds = this.selectedTags.map((t) => this._tagId(t));
      const filteredTags = [
        ...this.tags.filter(
          (tag) => !selectedTagIds.includes(this._tagId(tag))
        ),
      ];

      // the next is needed because we already updated the tags in the same runloop
      // when the user selected a tag in the composer directly
      next(() => {
        set(this.composer.model, "tags", filteredTags);
        this.args.onChange([]);
      });
    } else {
      this.args.onChange(this.tags);
    }
  }

  @action
  syncWithComposerTags() {
    if (this.composer.model?.formSubmission && !this.#changed.value) {
      return;
    }
    if (this.args.attributes.multiple) {
      this.args.onChange?.(this.tags);
    } else {
      this.dropdownSyncWithComposerTags();
    }
  }

  @action
  handleSelectedValues(event) {
    const nameByDisplay = new Map(
      this.formattedChoices.map((choice) => [choice.display, choice.name])
    );

    return Array.from(event.target.selectedOptions)
      .map((option) => nameByDisplay.get(option.value))
      .filter(Boolean);
  }

  @action
  handleInput(event) {
    markFormTemplateAnswerEdited(event.target);
    this.#changed.value = true;
    const selectedTagNames = this.handleSelectedValues(event);
    const validTagNames = this.formattedChoices.map((choice) => choice.name);
    const filteredTagNames = selectedTagNames.filter((name) =>
      validTagNames.includes(name)
    );
    const existingSelectedTagIds = this.selectedTags.map((t) => this._tagId(t));

    const selectedTags = filteredTagNames.map((name) =>
      this.formattedChoices.find((choice) => choice.name === name)
    );

    set(
      this.composer.model,
      "tags",
      uniqueItemsFromArray([
        ...this.tags.filter(
          (tag) => !existingSelectedTagIds.includes(this._tagId(tag))
        ),
        ...selectedTags,
      ])
    );
  }

  @action
  isSelected(choice) {
    if (this.composer.model?.formSubmission && !this.#changed.value) {
      const { value } = this.args;
      const saved = Array.isArray(value) ? value : [value];
      return saved.includes(choice.name) || saved.includes(choice.display);
    }
    const tagId = choice.id;
    return this.filteredSelectedValues.some(
      (tag) => this._tagId(tag) === tagId
    );
  }

  _tagId(tag) {
    return typeof tag === "object" ? tag.id : null;
  }

  <template>
    <div
      class="control-group form-template-field"
      data-field-type="multi-select"
      {{didInsert this.syncWithComposerTags}}
      {{! not ideal but we would need a lot of re-architecturing to make the form dynamic }}
      {{didUpdate this.syncWithComposerTags this.composer.model.tags}}
    >
      {{#if @attributes.label}}
        <label class="form-template-field__label">
          {{@attributes.label}}
          {{#if this.required}}
            {{dIcon "asterisk" class="form-template-field__required-indicator"}}
          {{/if}}
        </label>
      {{/if}}

      {{#if @attributes.description}}
        <span class="form-template-field__description">
          {{trustHTML @attributes.description}}
        </span>
      {{/if}}

      <select
        class="form-template-field__multi-select"
        multiple={{@attributes.multiple}}
        name={{@id}}
        required={{if this.required "required" ""}}
        {{on "input" this.handleInput}}
      >
        {{#if (and this.unavailableAnswer (not @attributes.multiple))}}
          <option disabled selected value="">{{i18n
              "form_templates.unavailable_tag"
            }}</option>
          {{#if (and @attributes.none_label (not @validations.required))}}
            <option value="">{{@attributes.none_label}}</option>
          {{/if}}
        {{else if @attributes.none_label}}
          <option
            class="form-template-field__multi-select-placeholder"
            disabled={{and this.required (not this.selectedTags.length)}}
            selected={{if this.selectedTags.length "" "selected"}}
            value=""
          >{{@attributes.none_label}}</option>
        {{/if}}
        {{#each this.formattedChoices as |choice|}}
          <option
            selected={{this.isSelected choice}}
            value={{choice.display}}
          >{{choice.display}}</option>
        {{/each}}
      </select>
    </div>
  </template>
}
