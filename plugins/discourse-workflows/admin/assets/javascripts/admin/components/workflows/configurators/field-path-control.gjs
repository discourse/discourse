import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { makeArray } from "discourse/lib/helpers";
import ComboBox from "discourse/select-kit/components/combo-box";
import MultiSelect from "discourse/select-kit/components/multi-select";
import { inputFieldPathsForNode } from "../../../lib/workflows/input-fields.js";
import OptionsSelect from "./options-select.gjs";

export default class FieldPathControl extends Component {
  @service siteSettings;

  get multiple() {
    return Boolean(this.args.schema?.ui?.multiple);
  }

  get selected() {
    return String(this.args.field?.value ?? "").trim();
  }

  get selectedPaths() {
    return String(this.args.field?.value ?? "")
      .split(",")
      .map((path) => path.trim())
      .filter(Boolean);
  }

  get availablePaths() {
    return inputFieldPathsForNode(this.args.node, {
      nodes: this.args.nodes,
      connections: this.args.connections,
      session: this.args.session,
    });
  }

  get content() {
    const paths = this.availablePaths.map((entry) => entry.path);

    const missing = (
      this.multiple ? this.selectedPaths : [this.selected]
    ).filter((path) => path && !paths.includes(path));

    return [...paths, ...missing].map((path) => ({ id: path, name: path }));
  }

  get noneLabel() {
    return this.args.schema?.control_options?.none_label_i18n_key;
  }

  @action
  handleChange(value) {
    if (this.multiple) {
      this.args.field.set(makeArray(value).join(", "));
    } else {
      this.args.field.set(value ?? "");
    }
  }

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <OptionsSelect
        class="workflows-field-path"
        @allowCreate={{true}}
        @field={{@field}}
        @multiple={{this.multiple}}
        @none={{this.noneLabel}}
        @onChange={{this.handleChange}}
        @options={{this.content}}
        @value={{if this.multiple this.selectedPaths this.selected}}
      />
    {{else}}
      {{#if this.multiple}}
        <MultiSelect
          class="workflows-field-path"
          @content={{this.content}}
          @nameProperty="name"
          @onChange={{this.handleChange}}
          @options={{hash allowAny=true filterable=true none=this.noneLabel}}
          @value={{this.selectedPaths}}
          @valueProperty="id"
        />
      {{else}}
        <ComboBox
          class="workflows-field-path"
          @content={{this.content}}
          @nameProperty="name"
          @onChange={{this.handleChange}}
          @options={{hash allowAny=true filterable=true clearable=true}}
          @value={{this.selected}}
          @valueProperty="id"
        />
      {{/if}}
    {{/if}}
  </template>
}
