import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { makeArray } from "discourse/lib/helpers";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import {
  fieldType,
  formatOptionValue,
  normalizeOptions,
  propertyOptionLabel,
  propertySelectNoneKey,
} from "../../../lib/workflows/property-engine.js";
import ExpressionWrapper from "./expression-wrapper.gjs";
import OptionsSelect from "./options-select.gjs";

export class DynamicOptionsComboBox extends ComboBox {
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

  get hasLoadOptionsDependencies() {
    const dependencies =
      this.args.schema?.type_options?.load_options_depends_on;

    return Array.isArray(dependencies)
      ? dependencies.length > 0
      : Boolean(dependencies);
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
      (!this.localOptions || this.hasLoadOptionsDependencies)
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
  async loadRemoteOptions(filter = null) {
    if (!this.usesRemoteOptions) {
      return null;
    }

    const options = await this.workflowsNodeTypes.loadNodeParameterOptions(
      this.identifier,
      this.methodName,
      this.typeVersion,
      this.remoteOptionsContext(filter)
    );

    return this.formatOptions(options);
  }

  @action
  handleChange(value, selectedItem = null) {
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
        {{#if this.showActionButton}}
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
              @value={{@field.value}}
              @valueProperty="id"
            />
            <DButton
              class="btn-default"
              @action={{this.performAction}}
              @ariaLabel={{this.actionLabel}}
              @icon={{this.actionIcon}}
              @title={{this.actionLabel}}
            />
          </div>
        {{else}}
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
            @value={{@field.value}}
            @valueProperty="id"
          />
        {{/if}}
      {{/if}}
    </ExpressionWrapper>
  </template>
}
