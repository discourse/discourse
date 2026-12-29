import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import AiSecretCreateModal from "./modal/ai-secret-create-modal.gjs";

export default class AiSecretSelector extends Component {
  @service modal;
  @service siteSettings;

  @tracked addedSecrets = [];

  get secretOptions() {
    const seen = new Set();
    const options = [];
    for (const s of [...(this.args.secrets || []), ...this.addedSecrets]) {
      if (!seen.has(s.id)) {
        seen.add(s.id);
        options.push({ id: s.id, name: s.name });
      }
    }
    return options;
  }

  get hasSecrets() {
    return this.secretOptions.length > 0;
  }

  @action
  onSelectSecret(secretId) {
    this.args.onChange?.(secretId);
  }

  @action
  openCreateModal() {
    this.modal.show(AiSecretCreateModal, {
      model: {
        onSave: (newSecret) => {
          this.addedSecrets = [...this.addedSecrets, newSecret];
          this.args.secrets?.push(newSecret);
          this.args.onChange?.(newSecret.id);
        },
      },
    });
  }

  <template>
    <div class="ai-secret-selector">
      {{#if this.hasSecrets}}
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            class="ai-secret-selector__dropdown"
            @ariaLabelledBy={{@field.labelId}}
            @ariaRequired={{if @field.required true false}}
            @clearMode={{if @field.required "never" "button"}}
            @describedBy={{@field.describedBy}}
            @id={{@field.id}}
            @invalid={{if @field.error true false}}
            @onChange={{this.onSelectSecret}}
            @options={{this.secretOptions}}
            @texts={{hash
              placeholder=(i18n
                (or @placeholder "discourse_ai.secrets.select_secret")
              )
            }}
            @value={{@value}}
          />
        {{else}}
          <ComboBox
            class="ai-secret-selector__dropdown"
            @content={{this.secretOptions}}
            @onChange={{this.onSelectSecret}}
            @options={{hash
              filterable=true
              none=(or @placeholder "discourse_ai.secrets.select_secret")
            }}
            @value={{@value}}
          />
        {{/if}}
        <DButton
          class="btn-default ai-secret-selector__add-btn"
          @action={{this.openCreateModal}}
          @icon="plus"
          @label={{@createLabel}}
          @title={{unless @createLabel "discourse_ai.secrets.create_new"}}
        />
      {{else}}
        <DButton
          class="btn-default ai-secret-selector__add-btn"
          @action={{this.openCreateModal}}
          @icon="plus"
          @label={{or @createLabel "discourse_ai.secrets.add_secret"}}
        />
      {{/if}}
    </div>
  </template>
}
