import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { makeArray } from "discourse/lib/helpers";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DButton from "discourse/ui-kit/d-button";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { i18n } from "discourse-i18n";
import ComboBoxField, { DynamicOptionsComboBox } from "./combo-box.gjs";
import ExpressionWrapper from "./expression-wrapper.gjs";

export class DynamicOptionsGroupChooser extends GroupChooser {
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
  @service site;

  @tracked loadedOptions = null;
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

  /**
   * The groups the node answers, which can leave some of the site's out, as the site knows them.
   * Every group of the site, until a node that asks the server has its answer.
   */
  get groups() {
    if (this.usesRemoteOptions && !this.loadedOptions) {
      return this.site.groups;
    }
    const known = new Map(this.site.groups.map((group) => [group.id, group]));
    return (this.loadedOptions ?? this.options).map(
      ({ original }) => known.get(original.id) ?? original
    );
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
  async loadGroups() {
    try {
      this.loadedOptions = await this.loadRemoteOptions();
    } catch (error) {
      popupAjaxError(error);
    }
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
            {{didInsert this.loadGroups}}
          />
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
