import { assert } from "@ember/debug";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { isBlank } from "@ember/utils";
import FKBaseControl from "discourse/form-kit/components/fk/control/base";
import FKSelectNative, {
  NO_VALUE_OPTION,
} from "discourse/form-kit/components/fk/control/select-native";
import deprecated from "discourse/lib/deprecated";
import { makeArray } from "discourse/lib/helpers";
import { SELECT_CONTROLS_UPGRADE_URL } from "discourse/lib/select-kit-modify-class-deprecation";
import MultiSelect from "discourse/select-kit/components/multi-select";
import DSelect from "discourse/ui-kit/select/d-select";
import { recordOf, selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/** The option settings a native select can draw, or leave out without losing anything. */
const NATIVE_SETTINGS = ["disabled", "divider"];

export default class FKControlSelect extends FKBaseControl {
  @service siteSettings;

  get markupIncludeNone() {
    if (isBlank(this.args.field.value)) {
      return true;
    }
    return this.args.includeNone ?? !this.args.field.required;
  }

  get includeNone() {
    return !this.args.multiple && this.markupIncludeNone;
  }

  get markupNonePlaceholder() {
    return (
      this.args.nonePlaceholder ||
      i18n(
        this.markupValue == null || this.markupValue === NO_VALUE_OPTION
          ? "select_placeholder"
          : "none_placeholder"
      )
    );
  }

  /** Whether a single field may be left with no value. */
  get optional() {
    return (
      !this.args.multiple &&
      Boolean(this.args.includeNone ?? !this.args.field.required)
    );
  }

  /** Whether leaving the field empty is a choice with a name, so the list offers it. */
  get namesNone() {
    return this.args.nonePlaceholder != null || this.args.includeNone === true;
  }

  get clearMode() {
    if (this.args.clearMode) {
      return this.args.clearMode;
    }
    if (this.optional && !this.namesNone) {
      return "button";
    }
    return this.args.multiple || this.optional ? "keyboard" : "never";
  }

  get noneOption() {
    return this.optional && this.namesNone && this.clearMode === "keyboard";
  }

  get nonePlaceholder() {
    return (
      this.args.nonePlaceholder ??
      i18n(isBlank(this.value) ? "select_placeholder" : "none_placeholder")
    );
  }

  get valueField() {
    return this.args.valueField ?? "id";
  }

  get labelField() {
    return this.args.labelField ?? "name";
  }

  get options() {
    return this.args.options ?? [];
  }

  get legacyOptions() {
    const options = this.options.map((entry) => {
      const option = selectOption(entry);
      return {
        id: option.record[this.valueField],
        name: option.record[this.labelField],
        disabled: option.disabled,
      };
    });
    if (this.args.multiple) {
      for (const value of this.value) {
        if (!options.some((option) => String(option.id) === String(value))) {
          options.push({ id: value, name: String(value) });
        }
      }
    }
    return options;
  }

  /** The rollout switch only gates data representable by the old controls. */
  get useDSelect() {
    const args = this.args;
    return (
      this.siteSettings.enable_new_select_controls ||
      !Array.isArray(this.options) ||
      !!args.load ||
      !!args.allowCreate ||
      !!args.iconField ||
      !!args.descriptionField ||
      !!args.groupBy ||
      typeof args.extraOptions === "function" ||
      !!args.extraOptions?.length ||
      this.options.some((entry) =>
        Object.keys(selectOption(entry).settings).some(
          (key) => !NATIVE_SETTINGS.includes(key)
        )
      )
    );
  }

  get useRecipe() {
    assert(
      "FormKit select: curry texts on @recipe instead of passing @nonePlaceholder.",
      !this.args.recipe || this.args.nonePlaceholder === undefined
    );
    return (
      this.siteSettings.enable_new_select_controls ||
      this.args.options === undefined
    );
  }

  /** A held value outside the list is its own label where values can be typed. */
  get createUnresolvedRecord() {
    return this.args.allowCreate ? this.typedRecord : undefined;
  }

  get value() {
    const value = this.args.field.value;
    if (this.args.multiple) {
      return (value ?? []).map((entry) => this.#ownValue(entry));
    }
    const ownValue = this.#ownValue(value);
    return isBlank(ownValue) && !this.#hasValue(ownValue) ? null : ownValue;
  }

  get markupValue() {
    return this.args.field.value === "" ? null : this.args.field.value;
  }

  @action
  markupOptions(Option) {
    deprecated(
      "Pass @options or @recipe to FormKit select instead of yielding Option.",
      {
        id: "discourse.legacy-select.form-kit-option-yield",
        since: "2026.12",
        url: SELECT_CONTROLS_UPGRADE_URL,
      }
    );
    return { Option };
  }

  @action
  typedRecord(value) {
    const text = String(value).trim();
    return { [this.valueField]: text, [this.labelField]: text };
  }

  @action
  handleChange(value, records) {
    const fromRecipe = this.args.recipe && this.useRecipe;

    if (this.args.multiple) {
      assert(
        "FormKit select: a @multiple recipe must report an array.",
        !fromRecipe || Array.isArray(value)
      );
      const values = makeArray(value);
      return this.args.field.set(
        fromRecipe
          ? values
          : values.map((entry) => this.#changedValue(entry, records))
      );
    }

    if (value == null || fromRecipe) {
      return this.args.field.set(value ?? null);
    }

    return this.args.field.set(this.#changedValue(value, records));
  }

  /** Loaded sources can resolve held ids to records with a different value type. */
  #changedValue(value, records) {
    const record = (Array.isArray(records) ? records : [records]).find(
      (item) =>
        item?.[this.valueField] != null &&
        String(item[this.valueField]) === String(value)
    );
    return record ? record[this.valueField] : this.#ownValue(value);
  }

  #hasValue(value) {
    return (
      Array.isArray(this.options) &&
      this.options.some(
        (entry) =>
          recordOf(entry)[this.valueField] != null &&
          String(recordOf(entry)[this.valueField]) === String(value)
      )
    );
  }

  #ownValue(value) {
    if (value == null || !Array.isArray(this.options)) {
      return value;
    }
    const match = this.options.find(
      (entry) =>
        recordOf(entry)[this.valueField] != null &&
        String(recordOf(entry)[this.valueField]) === String(value)
    );
    return match ? recordOf(match)[this.valueField] : value;
  }

  <template>
    {{#unless @field.showTitle}}
      <span hidden id={{@field.labelId}}>{{@field.title}}</span>
    {{/unless}}
    {{#if (has-block)}}
      <FKSelectNative
        aria-describedby={{@field.describedBy}}
        aria-invalid={{if @field.error "true"}}
        aria-labelledby={{@field.labelId}}
        class="form-kit__control-select"
        disabled={{@field.disabled}}
        id={{@field.id}}
        name={{@field.name}}
        ...attributes
        @includeNone={{this.markupIncludeNone}}
        @nonePlaceholder={{this.markupNonePlaceholder}}
        @onChange={{@field.set}}
        @value={{this.markupValue}}
        as |select|
      >
        {{yield
          (this.markupOptions (component select.Option selected=@field.value))
        }}
      </FKSelectNative>
    {{else if (and @recipe this.useRecipe)}}
      <@recipe
        class="form-kit__control-select"
        ...attributes
        @ariaLabelledBy={{@field.labelId}}
        @ariaRequired={{if @field.required true false}}
        @clearMode={{this.clearMode}}
        @describedBy={{or @field.describedBy ""}}
        @disabled={{@field.disabled}}
        @id={{@field.id}}
        @invalid={{if @field.error true false}}
        @maximum={{@maximum}}
        @minimum={{@minimum}}
        @multiple={{if @multiple true false}}
        @noneOption={{this.noneOption}}
        @onChange={{this.handleChange}}
        @value={{this.value}}
      />
    {{else if this.useDSelect}}
      <DSelect
        class="form-kit__control-select"
        ...attributes
        @allowCreate={{@allowCreate}}
        @ariaLabelledBy={{@field.labelId}}
        @ariaRequired={{if @field.required true false}}
        @clearMode={{this.clearMode}}
        @createOption={{this.typedRecord}}
        @createUnresolvedRecord={{this.createUnresolvedRecord}}
        @describedBy={{@field.describedBy}}
        @descriptionField={{@descriptionField}}
        @disabled={{@field.disabled}}
        @extraOptions={{@extraOptions}}
        @groupBy={{@groupBy}}
        @iconField={{@iconField}}
        @id={{@field.id}}
        @invalid={{if @field.error true false}}
        @labelField={{this.labelField}}
        @load={{@load}}
        @maximum={{@maximum}}
        @minimum={{@minimum}}
        @multiple={{@multiple}}
        @noneOption={{this.noneOption}}
        @onChange={{this.handleChange}}
        @options={{this.options}}
        @texts={{hash noneLabel=@nonePlaceholder placeholder=@nonePlaceholder}}
        @value={{this.value}}
        @valueField={{this.valueField}}
        @variant={{@variant}}
      />
    {{else if @multiple}}
      <MultiSelect
        class="form-kit__control-select"
        ...attributes
        @content={{this.legacyOptions}}
        @id={{@field.id}}
        @onChange={{this.handleChange}}
        @options={{hash disabled=@field.disabled maximum=@maximum}}
        @value={{this.value}}
      />
    {{else}}
      <FKSelectNative
        aria-describedby={{@field.describedBy}}
        aria-invalid={{if @field.error "true"}}
        aria-labelledby={{@field.labelId}}
        aria-required={{if @field.required "true" "false"}}
        class="form-kit__control-select"
        disabled={{@field.disabled}}
        id={{@field.id}}
        name={{@field.name}}
        ...attributes
        @includeNone={{this.includeNone}}
        @nonePlaceholder={{this.nonePlaceholder}}
        @onChange={{this.handleChange}}
        @value={{this.value}}
        as |select|
      >
        {{#each this.legacyOptions as |option|}}
          <select.Option
            class="form-kit__control-option"
            disabled={{option.disabled}}
            @value={{option.id}}
          >
            {{option.name}}
          </select.Option>
        {{/each}}
      </FKSelectNative>
    {{/if}}
  </template>
}
