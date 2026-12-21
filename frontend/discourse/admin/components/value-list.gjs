import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { Input } from "@ember/component";
import { action } from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import withEventValue from "discourse/helpers/with-event-value";
import {
  addUniqueValueToArray,
  removeValueFromArray,
  uniqueItemsFromArray,
} from "discourse/lib/array-tools";
import { makeArray } from "discourse/lib/helpers";
import { resettableTracked } from "discourse/lib/tracked-tools";
import { splitString } from "discourse/lib/utilities";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DReorderableList from "discourse/ui-kit/d-reorderable-list";
import DSelect from "discourse/ui-kit/select/d-select";
import { renderSelectText } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

const INDEX_KEY = "@index";
const identity = (value) => value;

/** Whether a list was given anything at all. */
function hasItems(list) {
  return makeArray(list).length > 0;
}

/** A value as the add field's record. */
function valueRecord(value) {
  const name = String(value).trim();
  return { id: name, name };
}

export default class ValueList extends Component {
  @service siteSettings;

  /** The text typed into the add field of a list without choices. */
  @tracked newValue = "";
  @resettableTracked choices = this.args.choices;

  /** @returns {string[]} */
  @cached
  get collection() {
    const { inputDelimiter, inputType, values } = this.args;
    if (inputType === "array") {
      return trackedArray(values);
    }
    return trackedArray(splitString(values, inputDelimiter || "\n"));
  }

  get noneKey() {
    return this.args.noneKey !== undefined
      ? this.args.noneKey
      : this.args.addKey;
  }

  get valueLabel() {
    return this.args.valueLabel ?? identity;
  }

  get filteredChoices() {
    return makeArray(this.choices).filter((i) => !this.collection.includes(i));
  }

  /** Whether the add field takes typed values, not just the offered choices. */
  get allowAny() {
    return this.args.allowAny ?? true;
  }

  get inputInvalid() {
    return isEmpty(this.newValue) || this.holdsDelimiter(this.newValue);
  }

  /** The choices the list doesn't hold, as the add field's records. A list never holds a blank value. */
  get addOptions() {
    return this.filteredChoices
      .filter((choice) => String(choice).trim())
      .map(valueRecord);
  }

  /** The add field's prompt, which also names it. */
  get addPrompt() {
    return i18n(this.noneKey || "admin.site_settings.simple_list.add_item");
  }

  get addTexts() {
    return { ariaLabel: this.addPrompt, placeholder: this.addPrompt };
  }

  /** A list that takes only its choices has no add field once it holds them all. */
  get canAdd() {
    return this.allowAny || this.addOptions.length > 0;
  }

  @action
  changeValue(index, event) {
    this.collection.splice(index, 1, event.target.value);
    this.#saveValues();
  }

  @action
  removeValue(value) {
    removeValueFromArray(this.collection, value);

    if (this.choices) {
      this.choices = uniqueItemsFromArray(this.choices.concat([value]));
    } else {
      this.choices = makeArray(value);
    }

    this.#saveValues();
  }

  @action
  selectChoice(choice) {
    addUniqueValueToArray(this.collection, choice);

    if (this.choices) {
      this.choices = this.choices.filter((item) => item.id !== choice);
    } else {
      this.choices = [];
    }

    this.#saveValues();
  }

  @action
  addValue(value) {
    if (this.inputInvalid) {
      return;
    }

    this.newValue = "";
    this.selectChoice(value);
  }

  /** A typed value is taken only when any is allowed, and never with the list's delimiter in it. */
  @action
  allowCreate(value) {
    return !this.holdsDelimiter(value);
  }

  @action
  holdsDelimiter(value) {
    return value.includes(this.args.inputDelimiter || "\n");
  }

  /** Enter in the text field adds its value, and must not also submit a form. */
  @action
  addOnEnter(event) {
    if (event.key === "Enter") {
      event.preventDefault();
      this.addValue(this.newValue);
    }
  }

  /**
   * Applies a committed move onto the collection and persists the new order.
   * Wrapping and announcements are the list's own.
   *
   * @param {import("discourse/ui-kit/d-reorderable-list/types").ReorderableMove<string>} move - The normalized move from the list.
   */
  @action
  handleMove(move) {
    this.collection.splice(0, this.collection.length, ...move.proposedToItems);
    this.#saveValues();
  }

  #saveValues() {
    this.args.onChange?.([...this.collection]);
  }

  <template>
    <div class="value-list" ...attributes>
      {{#if this.collection}}
        <DReorderableList
          class="values"
          @items={{this.collection}}
          @itemTag="div"
          @key={{INDEX_KEY}}
          @label={{this.valueLabel}}
          @onMove={{this.handleMove}}
          @onRemove={{this.removeValue}}
          @rowClass="value"
          @tag="div"
        >
          <:row as |value controls|>
            <Input
              class="value-input"
              title={{value}}
              @value={{value}}
              {{on "focusout" (fn this.changeValue controls.index)}}
            />
          </:row>
        </DReorderableList>
      {{/if}}

      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        {{! The original choices decide the field, so adding the last one doesn't swap it under the user. }}
        {{#if (hasItems @choices)}}
          {{#if this.canAdd}}
            <DSelect
              @allowCreate={{if this.allowAny this.allowCreate}}
              @createOption={{valueRecord}}
              @disabled={{@disabled}}
              @onChange={{this.selectChoice}}
              @options={{this.addOptions}}
              @texts={{this.addTexts}}
              @value={{null}}
            >
              <:empty as |state config|>
                {{#if state.appliedFilter}}
                  {{#if (this.holdsDelimiter state.appliedFilter)}}
                    {{i18n "admin.site_settings.compact_list.not_allowed"}}
                  {{else if this.allowAny}}
                    {{renderSelectText config "noResults"}}
                  {{else}}
                    {{i18n
                      "admin.site_settings.value_list.not_a_choice"
                      value=state.appliedFilter
                    }}
                  {{/if}}
                {{else}}
                  {{renderSelectText config "typeHint" (hash creates=true)}}
                {{/if}}
              </:empty>
            </DSelect>
          {{/if}}
        {{else}}
          <div class="simple-list-input">
            <input
              aria-label={{this.addPrompt}}
              autocapitalize="off"
              autocomplete="off"
              autocorrect="off"
              class="add-value-input"
              disabled={{@disabled}}
              placeholder={{this.addPrompt}}
              type="text"
              value={{this.newValue}}
              {{on "input" (withEventValue (fn (mut this.newValue)))}}
              {{on "keydown" this.addOnEnter}}
            />
            <DButton
              class="add-value-btn btn-default btn-small"
              @action={{fn this.addValue this.newValue}}
              @disabled={{or @disabled this.inputInvalid}}
              @icon="plus"
            />
          </div>
        {{/if}}
      {{else}}
        <ComboBox
          @content={{this.filteredChoices}}
          @nameProperty={{null}}
          @onChange={{this.selectChoice}}
          @options={{hash allowAny=true none=this.noneKey disabled=@disabled}}
          @valueProperty={{null}}
        />
      {{/if}}
    </div>
  </template>
}
