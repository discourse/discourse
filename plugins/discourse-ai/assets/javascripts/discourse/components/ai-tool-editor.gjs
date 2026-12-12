import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { service } from "@ember/service";
import BackButton from "discourse/components/back-button";
import AiToolEditorForm from "./ai-tool-editor-form.gjs";

export default class AiToolEditor extends Component {
  @service store;

  get selectedPreset() {
    if (!this.args.selectedPreset) {
      return this.args.presets.find((item) => item.preset_id === "empty_tool");
    }

    return this.args.presets.find(
      (item) => item.preset_id === this.args.selectedPreset
    );
  }

  @cached
  get editingModel() {
    if (this.args.model.isNew) {
      return this.store.createRecord("ai-tool", this.selectedPreset);
    } else {
      return this.args.model;
    }
  }

  <template>
    <BackButton
      @label="discourse_ai.tools.back"
      @route="adminPlugins.show.discourse-ai-tools"
    />

    {{#each (array @model) as |model|}}
      {{#each (array this.selectedPreset)}}
        <AiToolEditorForm
          @editingModel={{this.editingModel}}
          @isNew={{@model.isNew}}
          @llms={{@llms}}
          @model={{model}}
          @secrets={{@secrets}}
          @settings={{@settings}}
          @tools={{@tools}}
        />
      {{/each}}
    {{/each}}
  </template>
}
