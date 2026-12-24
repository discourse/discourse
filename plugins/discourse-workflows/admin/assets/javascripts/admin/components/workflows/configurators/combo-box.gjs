import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action, computed, get } from "@ember/object";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { makeArray } from "discourse/lib/helpers";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import {
  fieldType,
  formatOptionValue,
  isExpression,
  normalizeOptions,
  propertyOptionLabel,
  propertySelectNoneKey,
} from "../../../lib/workflows/property-engine.js";
import ExpressionWrapper from "./expression-wrapper.gjs";
import OptionsSelect from "./options-select.gjs";

export class DynamicOptionsComboBox extends ComboBox {
  @computed("content.[]", "selectedOption", "selectKit.noneItem", "value")
  get selectedContent() {
    return this.selectedOption ?? super.selectedContent;
  }

  search(filter) {
    if (this.loadOptions) {
      return this.loadOptions(filter);
    }

    return super.search(filter);
  }
}

function optionValue(option, valueProperty) {
  return option[valueProperty] ?? option.id ?? option.value;
}

function optionName(option, nameProperty) {
  return option[nameProperty] ?? option.name ?? option.label;
}

function hasValue(value) {
  return value !== null && value !== undefined && value !== "";
}

function usesFieldValue(model) {
  return model?.source === "field_value";
}

export default class ComboBoxField extends Component {
  @service router;
  @service siteSettings;
  @service workflowsNodeTypes;

  loadSelectedOption = modifier((_element, [key, value]) => {
    if (!key || this.selectedOption) {
      return;
    }

    let active = true;
    this.loadRemoteOptions(String(value), { showError: false }).then(
      (options) => {
        if (!active || key !== this.selectedOptionKey) {
          return;
        }

        const option = options?.find(
          (item) => String(item.id) === String(value)
        );
        if (option) {
          this.#selectedOption.value = { key, option };
        }
      }
    );

    return () => {
      active = false;
    };
  });

  #selectedOption = tracked(null);

  get methodName() {
    return this.args.schema?.type_options?.load_options_method;
  }

  get identifier() {
    return (
      this.args.nodeDefinition?.name || this.args.nodeDefinition?.identifier
    );
  }

  get typeVersion() {
    return this.args.nodeDefinition?.version || this.args.node?.typeVersion;
  }

  get localOptions() {
    return (
      this.args.metadata?.[this.methodName] ||
      this.args.nodeDefinition?.metadata?.[this.methodName]
    );
  }

  get loadOptionsDependencies() {
    return makeArray(this.args.schema?.type_options?.load_options_depends_on);
  }

  /** The parameters the remote options depend on, so a change to one asks again. */
  get optionDependencies() {
    const parameters = this.args.nodeParameters || this.args.configuration;
    return Object.fromEntries(
      makeArray(this.args.schema?.type_options?.load_options_depends_on).map(
        (name) => [name, parameters?.[name]]
      )
    );
  }

  get usesRemoteOptions() {
    return Boolean(
      this.methodName &&
      this.identifier &&
      (!this.localOptions || this.loadOptionsDependencies.length > 0)
    );
  }

  get metadataOptions() {
    if (!this.methodName) {
      return null;
    }
    if (this.localOptions) {
      return this.localOptions;
    }
    return [];
  }

  get controlOptions() {
    return this.args.schema?.control_options || {};
  }

  get none() {
    return (
      this.controlOptions.none ||
      propertySelectNoneKey(this.args.nodeDefinition, this.args.fieldName)
    );
  }

  get translatedNone() {
    const labelField = this.controlOptions.none_label_field;
    const labelKey = this.controlOptions.none_label_i18n_key;

    if (!labelField || !labelKey) {
      return null;
    }

    const value =
      (this.args.nodeParameters || this.args.configuration || {})[labelField] ||
      null;

    return value ? i18n(labelKey, { value }) : null;
  }

  get filterable() {
    return Boolean(this.controlOptions.filterable);
  }

  get valueProperty() {
    return this.controlOptions.value_property || "id";
  }

  get nameProperty() {
    return this.controlOptions.name_property || "name";
  }

  get setFromOption() {
    return this.controlOptions.set_from_option || {};
  }

  get resets() {
    return this.controlOptions.resets || [];
  }

  get castInteger() {
    return fieldType(this.args.schema) === "integer";
  }

  get actionRoute() {
    return this.controlOptions.action_route;
  }

  get actionRouteModels() {
    const models = this.controlOptions.action_route_models;

    if (!models) {
      return [];
    }

    return (Array.isArray(models) ? models : [models]).map((model) =>
      usesFieldValue(model) ? this.args.field.value : model
    );
  }

  get actionIcon() {
    return this.controlOptions.action_icon || "plus";
  }

  get actionLabel() {
    return this.controlOptions.action_label;
  }

  get actionRequiresValue() {
    const models = this.controlOptions.action_route_models;

    return (Array.isArray(models) ? models : [models]).some(usesFieldValue);
  }

  get showActionButton() {
    return (
      this.actionRoute &&
      (!this.actionRequiresValue || hasValue(this.args.field.value))
    );
  }

  get options() {
    if (this.metadataOptions) {
      return this.formatOptions(this.metadataOptions);
    }

    const optionFormat = this.controlOptions.option_format;
    return normalizeOptions(this.args.schema.options).map((option) => ({
      id: option.value,
      name: optionFormat
        ? formatOptionValue(option.value, optionFormat)
        : propertyOptionLabel(
            this.args.nodeDefinition,
            this.args.fieldName,
            option
          ),
      original: option,
    }));
  }

  get selectedOptionKey() {
    return this.#keyForSelectedOption(this.args.field.value);
  }

  get selectedOption() {
    const selected = this.#selectedOption.value;
    return selected && selected.key === this.selectedOptionKey
      ? selected.option
      : null;
  }

  formatOptions(options) {
    return options.map((option) => ({
      id: optionValue(option, this.valueProperty),
      name:
        optionName(option, this.nameProperty) ||
        optionValue(option, this.valueProperty),
      original: option,
    }));
  }

  remoteOptionsContext(filter = null) {
    const context = {
      path: this.args.fieldName,
      currentNodeParameters:
        this.args.nodeParameters || this.args.configuration || {},
      credentials: this.args.credentials || {},
      node: this.args.node,
      filter,
    };

    return this.args.session?.nodeParameterOptionsContext(context) || context;
  }

  @action
  async loadRemoteOptions(filter = null, requestOptions) {
    if (!this.usesRemoteOptions) {
      return null;
    }

    const options = await this.workflowsNodeTypes.loadNodeParameterOptions(
      this.identifier,
      this.methodName,
      this.typeVersion,
      this.remoteOptionsContext(filter),
      requestOptions
    );

    return this.formatOptions(options);
  }

  /**
   * Names saved values that the remote list's first page may leave out, by searching for each.
   * A failed search leaves the value unnamed without an error dialog.
   *
   * @param {Array<string|number>} values - The saved values to name.
   * @returns {Promise<Array<Object>>} The options whose ids match the values.
   */
  @action
  async resolveSavedOptions(values) {
    const ids = values.map(String);
    const answers = await Promise.all(
      ids.map((id) => this.loadRemoteOptions(id, { showError: false }))
    );
    return answers
      .flat()
      .filter((option) => option && ids.includes(String(option.id)));
  }

  @action
  handleChange(value, selectedItem = null) {
    if (selectedItem) {
      const key = this.#keyForSelectedOption(value);
      if (key) {
        this.#selectedOption.value = { key, option: selectedItem };
      }
    }
    this.args.field.set(value);

    const selectedOption =
      selectedItem ||
      this.options.find((option) => String(option.id) === String(value)) ||
      null;

    for (const [fieldName, propertyName] of Object.entries(
      this.setFromOption
    )) {
      const selectedOptionValue =
        selectedOption?.original?.[propertyName] ??
        selectedOption?.[propertyName] ??
        "";
      this.args.formApi?.set(fieldName, selectedOptionValue);
    }

    const schema = this.args.nodeDefinition?.properties || {};
    for (const fieldName of this.resets) {
      const type = fieldType(schema[fieldName]);
      let resetValue = null;
      if (type === "array" || type === "collection") {
        resetValue = [];
      } else if (type === "object") {
        resetValue = {};
      }
      this.args.formApi?.set(fieldName, resetValue);
    }
  }

  @action
  performAction() {
    if (!this.showActionButton) {
      return;
    }

    this.router.transitionTo(this.actionRoute, ...this.actionRouteModels);
  }

  #keyForSelectedOption(value) {
    if (
      !this.controlOptions.load_selected_option ||
      !this.usesRemoteOptions ||
      !hasValue(value) ||
      isExpression(value) ||
      this.options.some((option) => String(option.id) === String(value))
    ) {
      return null;
    }

    const parameters =
      this.args.nodeParameters || this.args.configuration || {};
    const dependencies = this.loadOptionsDependencies.map((name) =>
      get(parameters, name)
    );
    if (dependencies.some(isExpression)) {
      return null;
    }

    return JSON.stringify([
      this.identifier,
      this.typeVersion,
      this.methodName,
      String(value),
      dependencies,
    ]);
  }

  <template>
    <ExpressionWrapper
      @dynamicValueHint={{@dynamicValueHint}}
      @field={{@field}}
      @placeholder={{@placeholder}}
      @schema={{@schema}}
      @session={{@session}}
      @supportsExpression={{@supportsExpression}}
    >
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <div class="workflows-property-engine__select-with-action">
          <OptionsSelect
            @field={{@field}}
            @fixed={{not this.methodName}}
            @load={{if this.usesRemoteOptions this.loadRemoteOptions}}
            @loadContext={{this.optionDependencies}}
            @none={{this.none}}
            @noneLabel={{this.translatedNone}}
            @onChange={{this.handleChange}}
            @options={{this.options}}
            @required={{@schema.required}}
            @resolveValues={{if
              this.controlOptions.load_selected_option
              this.resolveSavedOptions
            }}
            @value={{@field.value}}
          />
          {{#if this.showActionButton}}
            <DButton
              class="btn-default"
              @action={{this.performAction}}
              @ariaLabel={{this.actionLabel}}
              @icon={{this.actionIcon}}
              @title={{this.actionLabel}}
            />
          {{/if}}
        </div>
      {{else}}
        <div class="workflows-property-engine__select-with-action">
          <DynamicOptionsComboBox
            @content={{this.options}}
            @loadOptions={{if this.usesRemoteOptions this.loadRemoteOptions}}
            @nameProperty="name"
            @onChange={{this.handleChange}}
            @options={{hash
              filterable=this.filterable
              none=this.none
              translatedNone=this.translatedNone
              castInteger=this.castInteger
            }}
            @selectedOption={{this.selectedOption}}
            @value={{@field.value}}
            @valueProperty="id"
            {{this.loadSelectedOption this.selectedOptionKey @field.value}}
          />
          {{#if this.showActionButton}}
            <DButton
              class="btn-default"
              @action={{this.performAction}}
              @ariaLabel={{this.actionLabel}}
              @icon={{this.actionIcon}}
              @title={{this.actionLabel}}
            />
          {{/if}}
        </div>
      {{/if}}
    </ExpressionWrapper>
  </template>
}
