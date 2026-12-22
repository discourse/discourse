import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DModal from "discourse/ui-kit/d-modal";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import {
  STT_MODELS,
  sttModelLabel,
  sttModelLanguages,
} from "../../lib/live/stt-models.js";

export default class LiveCaptionSettingsModal extends Component {
  @service liveWebrtc;

  get sttModelName() {
    return sttModelLabel(this.liveWebrtc.sttModel);
  }

  get sttModelOptions() {
    return Object.keys(STT_MODELS).map((model) => ({
      id: model,
      name: sttModelLabel(model),
      languages: sttModelLanguages(model),
      selected: model === this.liveWebrtc.sttModel,
    }));
  }

  @action
  async chooseSttModel(model, closeMenu) {
    await closeMenu({ focusTrigger: true });
    this.liveWebrtc.setSttModel(model);
  }

  <template>
    <DModal
      class="live-caption-settings-modal"
      @closeModal={{@closeModal}}
      @title={{i18n "live.caption_settings.title"}}
    >
      <:body>
        <div class="live-caption-settings">
          <p class="live-caption-settings__hint">
            {{i18n "live.caption_settings.description"}}
          </p>

          <div class="live-caption-settings__field">
            <label class="live-caption-settings__label">
              {{i18n "live.caption_settings.model"}}
            </label>
            <DMenu
              @identifier="live-stt-model"
              @matchTriggerWidth={{true}}
              @placement="bottom-start"
              @triggerClass="btn-default live-caption-settings__model-select"
            >
              <:trigger>
                <span class="live-caption-settings__model-name">
                  {{this.sttModelName}}
                </span>
                {{dIcon "angle-down"}}
              </:trigger>
              <:content as |menu|>
                <DDropdownMenu as |dropdown|>
                  {{#each this.sttModelOptions as |model|}}
                    <dropdown.item>
                      <DButton
                        aria-current={{if model.selected "true"}}
                        class={{dConcatClass
                          "live-stt-model-option --with-description"
                          (if model.selected "--selected")
                        }}
                        data-model={{model.id}}
                        @action={{fn this.chooseSttModel model.id menu.close}}
                      >
                        <span class="live-stt-model-option__name">
                          {{model.name}}
                        </span>
                        <span class="live-stt-model-option__languages">
                          {{model.languages}}
                        </span>
                      </DButton>
                    </dropdown.item>
                  {{/each}}
                </DDropdownMenu>
              </:content>
            </DMenu>
            <p class="live-caption-settings__hint">
              {{i18n "live.caption_settings.model_hint"}}
            </p>
          </div>
        </div>
      </:body>
    </DModal>
  </template>
}
