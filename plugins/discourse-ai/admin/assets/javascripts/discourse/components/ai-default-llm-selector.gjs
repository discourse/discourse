import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import ComboBox from "discourse/select-kit/components/combo-box";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const SETTING = "ai_default_llm_model";

export default class AiDefaultLlmSelector extends Component {
  @service adminFeatureToggles;
  @service siteSettings;
  @service toasts;

  @tracked llmModels = [];
  @tracked selectedValue = "";
  @tracked isLoading = true;
  @tracked isSaving = false;

  constructor() {
    super(...arguments);
    this.#loadData();
  }

  get content() {
    const noneOption = {
      id: "none",
      name: i18n("discourse_ai.llm_selector.none"),
    };
    return [noneOption, ...this.llmModels];
  }

  /** The held model's id, or null for none. */
  get heldModel() {
    return this.selectedValue === "none" ? null : this.selectedValue || null;
  }

  @action
  async onChange(value) {
    const previousValue = this.selectedValue;
    this.selectedValue = value;
    this.isSaving = true;

    try {
      try {
        const backendValue = this.heldModel ?? "";
        await ajax(`/admin/site_settings/${SETTING}`, {
          type: "PUT",
          data: { [SETTING]: backendValue },
        });
      } catch (error) {
        this.selectedValue = previousValue;
        popupAjaxError(error);
        return;
      }

      // Most AI features need a default LLM before they can be turned on.
      this.adminFeatureToggles.recheckSetup();
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n("discourse_ai.llm_selector.saved"),
        },
      });

      try {
        await this.args.onChange?.();
      } catch (error) {
        popupAjaxError(error);
      }
    } finally {
      this.isSaving = false;
    }
  }

  async #loadData() {
    try {
      const { site_settings } = await ajax("/admin/config/site_settings.json", {
        data: {
          plugin: "discourse-ai",
          filter_names: [SETTING],
        },
      });
      const [defaultLlmSetting] = site_settings;

      this.llmModels = (defaultLlmSetting?.valid_values || [])
        .map((model) => ({ id: String(model.value), name: model.name }))
        .sort((a, b) => a.name.localeCompare(b.name));

      const rawValue = defaultLlmSetting?.value;
      this.selectedValue =
        rawValue === null || rawValue === undefined || rawValue === ""
          ? "none"
          : String(rawValue);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.isLoading = false;
    }
  }

  <template>
    <div class="ai-configure-default-llm">
      <h3 class="ai-configure-default-llm__title" id="ai-default-llm-title">
        {{i18n "discourse_ai.default_llm.title"}}
      </h3>

      <div class="ai-configure-default-llm__setting">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            @ariaLabelledBy="ai-default-llm-title"
            @clearMode="button"
            @disabled={{or this.isLoading this.isSaving}}
            @onChange={{this.onChange}}
            @options={{this.llmModels}}
            @texts={{hash
              placeholder=(unless
                this.isLoading (i18n "discourse_ai.llm_selector.none")
              )
            }}
            @value={{this.heldModel}}
          />
        {{else}}
          <ComboBox
            @content={{this.content}}
            @nameProperty="name"
            @onChange={{this.onChange}}
            @options={{hash disabled=this.isSaving}}
            @value={{this.selectedValue}}
            @valueProperty="id"
          />
        {{/if}}
        <DConditionalLoadingSpinner
          @condition={{this.isSaving}}
          @size="small"
        />
      </div>

      <p class="ai-configure-default-llm__description">
        {{i18n "discourse_ai.default_llm.description"}}
      </p>
    </div>
  </template>
}
