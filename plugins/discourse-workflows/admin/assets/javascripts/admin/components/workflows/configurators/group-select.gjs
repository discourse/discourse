import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { makeArray } from "discourse/lib/helpers";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DButton from "discourse/ui-kit/d-button";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { i18n } from "discourse-i18n";
import ComboBoxField, { DynamicOptionsComboBox } from "./combo-box.gjs";
import ExpressionWrapper from "./expression-wrapper.gjs";
import OptionsSelect from "./options-select.gjs";

export class DynamicOptionsGroupChooser extends GroupChooser {
  /**
   * TODO (select-kit-replacement-cleanup): Remove once this field moves to the new select
   * controls; until then it is not a third-party render.
   */
  skipLegacyRenderDeprecation = true;

  search(filter) {
    if (this.loadOptions) {
      return Promise.resolve(this.loadOptions(filter)).then((options) => {
        const selectedValues = new Set(
          makeArray(this.selectedContent).map((item) =>
            String(this.getValue(item))
          )
        );

        return options.filter(
          (option) => !selectedValues.has(String(this.getValue(option)))
        );
      });
    }

    return super.search(filter);
  }
}

function groupValuesFromValue(value) {
  return Array.isArray(value) ? value : [];
}

export default class GroupSelect extends ComboBoxField {
  @service router;

  @tracked selectedOptions = [];

  get multiple() {
    return Boolean(this.args.schema?.ui?.multiple);
  }

  get clearable() {
    return !this.args.schema?.required;
  }

  get clearMode() {
    if (this.multiple) {
      return undefined;
    }
    return this.clearable ? "button" : "never";
  }

  get emit() {
    return this.valueProperty === "name" ? "names" : undefined;
  }

  /** The node's groups, which can leave some of the site's out. */
  get groups() {
    return this.options.map((option) => option.original);
  }

  get onPick() {
    return this.multiple ? this.handleMultiChange : this.handleChange;
  }

  get texts() {
    return {
      ariaLabel: this.args.field.title,
      placeholder: this.none ? i18n(this.none) : undefined,
    };
  }

  get hasValue() {
    if (this.multiple) {
      return this.value.length > 0;
    }

    const value = this.args.field.value;
    return value !== null && value !== undefined && value !== "";
  }

  get value() {
    return this.multiple
      ? groupValuesFromValue(this.args.field.value)
      : this.args.field.value;
  }

  get contentOptions() {
    if (!this.usesRemoteOptions) {
      return this.options;
    }

    const optionsByValue = new Map(
      [
        ...this.formatOptions(this.metadataOptions || []),
        ...this.selectedOptions,
      ].map((option) => [String(option.id), option])
    );

    return this.value.map(
      (value) => optionsByValue.get(String(value)) || { id: value, name: value }
    );
  }

  @action
  manageGroups() {
    this.router.transitionTo("groups");
  }

  @action
  handleMultiChange(value, selectedOptions) {
    this.selectedOptions = makeArray(selectedOptions);
    this.args.field.set(value || []);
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
      <div class="workflows-property-engine__select-with-action">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          {{#if this.usesRemoteOptions}}
            <OptionsSelect
              @field={{@field}}
              @load={{this.loadRemoteOptions}}
              @loadContext={{this.optionDependencies}}
              @multiple={{this.multiple}}
              @none={{this.none}}
              @onChange={{this.onPick}}
              @required={{@schema.required}}
              @value={{this.value}}
            />
          {{else}}
            <DSelectGroup
              @ariaRequired={{@field.required}}
              @clearMode={{this.clearMode}}
              @describedBy={{@field.describedBy}}
              @disabled={{@field.disabled}}
              @emit={{this.emit}}
              @id={{@field.id}}
              @invalid={{if @field.error true false}}
              @multiple={{this.multiple}}
              @onChange={{this.onPick}}
              @options={{this.groups}}
              @texts={{this.texts}}
              @value={{if this.hasValue this.value}}
            />
          {{/if}}
        {{else}}
          {{#if this.multiple}}
            <DynamicOptionsGroupChooser
              @content={{this.contentOptions}}
              @loadOptions={{if this.usesRemoteOptions this.loadRemoteOptions}}
              @nameProperty="name"
              @onChange={{this.handleMultiChange}}
              @options={{hash filterable=this.filterable none=this.none}}
              @value={{this.value}}
              @valueProperty="id"
            />
          {{else}}
            <DynamicOptionsComboBox
              @content={{this.options}}
              @loadOptions={{if this.usesRemoteOptions this.loadRemoteOptions}}
              @nameProperty="name"
              @onChange={{this.handleChange}}
              @options={{hash
                filterable=this.filterable
                none=this.none
                castInteger=this.castInteger
                clearable=this.clearable
              }}
              @value={{@field.value}}
              @valueProperty="id"
            />
          {{/if}}
        {{/if}}
        {{#unless this.hasValue}}
          <DButton
            class="btn-default"
            @action={{this.manageGroups}}
            @icon="plus"
            @label="discourse_workflows.group.manage_groups"
          />
        {{/unless}}
      </div>
    </ExpressionWrapper>
  </template>
}
