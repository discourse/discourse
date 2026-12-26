import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import withEventValue from "discourse/helpers/with-event-value";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import { autoTrackedArray } from "discourse/lib/tracked-tools";
import { applyValueTransformer } from "discourse/lib/transformer";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DStatTiles from "discourse/ui-kit/d-stat-tiles";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import SpamTestModal from "discourse/plugins/discourse-ai/discourse/components/modal/spam-test-modal";

export default class AiSpam extends Component {
  @service toasts;
  @service modal;
  @service siteSettings;

  @tracked
  stats = {
    scanned_count: 0,
    spam_detected: 0,
    false_positives: 0,
    false_negatives: 0,
    daily_data: [],
  };
  @tracked isEnabled = false;
  @tracked selectedLLM = null;
  @tracked selectedDecisionModelId = null;
  @tracked selectedAgentId = null;
  @tracked customInstructions = "";
  @autoTrackedArray errors;

  constructor() {
    super(...arguments);
    this.initializeFromModel();

    if (this.args.model?.spam_scanning_user?.admin === false) {
      this.errors.push({
        message: i18n("discourse_ai.spam.errors.scan_not_admin.message"),
        button: {
          label: i18n("discourse_ai.spam.errors.scan_not_admin.action"),
          action: this.fixScanUserNotAdmin,
        },
      });
    }
  }

  get availableLLMs() {
    return this.args.model?.available_llms || [];
  }

  get availableDecisionModels() {
    return this.args.model?.available_decision_models || [];
  }

  get availableAgents() {
    return this.args.model?.available_agents || [];
  }

  get toggleDisabled() {
    return applyValueTransformer("ai-spam-toggle-disabled", false, {
      spam: this.args.model,
    });
  }

  get llmId() {
    return this.selectedLLM;
  }

  get metrics() {
    const detected = {
      label: i18n("discourse_ai.spam.spam_detected"),
      value: this.stats.spam_detected,
    };

    const falsePositives = {
      label: i18n("discourse_ai.spam.false_positives"),
      value: this.stats.false_positives,
      tooltip: i18n("discourse_ai.spam.stat_tooltips.incorrectly_flagged"),
    };

    const falseNegatives = {
      label: i18n("discourse_ai.spam.false_negatives"),
      value: this.stats.false_negatives,
      tooltip: i18n("discourse_ai.spam.stat_tooltips.missed_spam"),
    };

    if (this.args.model.flagging_username) {
      detected.href = getURL(
        `/review?flagged_by=${this.args.model.flagging_username}&status=all&sort_order=created_at`
      );

      falsePositives.href = getURL(
        `/review?flagged_by=${this.args.model.flagging_username}&status=rejected&sort_order=created_at`
      );

      falseNegatives.href = getURL(
        `/review?status=approved&sort_order=created_at&additional_filters={"ai_spam_false_negative":true}&order=created&score_type=${this.args.model.spam_score_type}`
      );
    }
    return [
      {
        label: i18n("discourse_ai.spam.scanned_count"),
        value: this.stats.scanned_count,
      },
      detected,
      falsePositives,
      falseNegatives,
    ];
  }

  @action
  async fixScanUserNotAdmin() {
    const spamScanningUser = this.args.model.spam_scanning_user;
    if (!spamScanningUser || spamScanningUser.admin) {
      return;
    }
    try {
      const response = await ajax(
        `/admin/plugins/discourse-ai/ai-spam/fix-errors`,
        {
          type: "POST",
          data: {
            error: "spam_scanner_not_admin",
          },
        }
      );

      if (response.success) {
        this.toasts.success({
          data: { message: i18n("discourse_ai.spam.errors.resolved") },
          duration: "short",
        });
      }
    } catch (error) {
      popupAjaxError(error);
    } finally {
      window.location.reload();
    }
  }

  @action
  initializeFromModel() {
    const model = this.args.model;
    this.isEnabled = model.is_enabled;

    this.selectedDecisionModelId = model.decision_model_id;
    if (model.llm_id) {
      this.selectedLLM = model.llm_id;
    } else if (!model.decision_model_id && this.availableLLMs.length) {
      this.selectedLLM = this.availableLLMs[0].id;
      this.autoSelectedLLM = true;
    }
    this.customInstructions = model.custom_instructions;
    this.stats = model.stats;
    this.selectedAgentId = model.ai_agent_id;
  }

  @action
  async toggleEnabled() {
    if (this.toggleDisabled) {
      return;
    }

    this.isEnabled = !this.isEnabled;
    const data = { is_enabled: this.isEnabled };
    if (this.autoSelectedLLM) {
      data.llm_model_id = this.llmId;
    }
    try {
      const response = await ajax("/admin/plugins/discourse-ai/ai-spam.json", {
        type: "PUT",
        data,
      });
      this.autoSelectedLLM = false;
      this.isEnabled = response.is_enabled;
    } catch (error) {
      this.isEnabled = !this.isEnabled;
      popupAjaxError(error);
    }
  }

  @action
  async updateLLM(value) {
    this.selectedLLM = value;
  }

  @action
  async updateDecisionModel(value) {
    this.selectedDecisionModelId = value;
  }

  @action
  async updateAgent(value) {
    this.selectedAgentId = value;
  }

  @action
  async save() {
    try {
      await ajax("/admin/plugins/discourse-ai/ai-spam.json", {
        type: "PUT",
        data: {
          llm_model_id: this.llmId ?? "",
          decision_model_id: this.selectedDecisionModelId ?? "",
          custom_instructions: this.customInstructions,
          ai_agent_id: this.selectedAgentId,
        },
      });
      this.toasts.success({
        data: { message: i18n("discourse_ai.spam.settings_saved") },
        duration: "short",
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  showTestModal() {
    this.modal.show(SpamTestModal, {
      model: {
        customInstructions: this.customInstructions,
        llmId: this.llmId,
        decisionModelId: this.selectedDecisionModelId,
      },
    });
  }

  <template>
    <div class="ai-spam">
      <section class="ai-spam__settings">
        <div class="ai-spam__errors">
          {{#each this.errors as |e|}}
            <div class="alert alert-error">
              {{dIcon "triangle-exclamation"}}
              <p>{{e.message}}</p>
              <DButton
                @action={{e.button.action}}
                @translatedLabel={{e.button.label}}
              />
            </div>
          {{/each}}
        </div>
        <DPageSubheader
          @descriptionLabel={{i18n "discourse_ai.spam.spam_description"}}
          @titleLabel={{i18n "discourse_ai.spam.title"}}
        />
        <div class="control-group ai-spam__enabled">
          <DToggleSwitch
            class="ai-spam__toggle"
            disabled={{this.toggleDisabled}}
            @label="discourse_ai.spam.enable"
            @state={{this.isEnabled}}
            {{on "click" this.toggleEnabled}}
          />
          <DTooltip
            @content={{if
              this.toggleDisabled
              (i18n "discourse_ai.spam.enabled_locked_tip")
              (i18n "discourse_ai.spam.spam_tip")
            }}
            @icon="circle-question"
          />
        </div>

        <div class="ai-spam__llm">
          <label class="ai-spam__llm-label" id="ai-spam-llm-label">
            {{~i18n "discourse_ai.spam.select_llm"~}}
          </label>
          {{#if this.availableLLMs.length}}
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelect
                class="ai-spam__llm-selector"
                @ariaLabelledBy="ai-spam-llm-label"
                @clearMode="button"
                @onChange={{this.updateLLM}}
                @options={{this.availableLLMs}}
                @texts={{hash
                  placeholder=(i18n "discourse_ai.spam.no_llm_selected")
                }}
                @value={{this.selectedLLM}}
              />
            {{else}}
              <ComboBox
                class="ai-spam__llm-selector"
                @content={{this.availableLLMs}}
                @onChange={{this.updateLLM}}
                @options={{hash none="discourse_ai.spam.no_llm_selected"}}
                @value={{this.selectedLLM}}
              />
            {{/if}}
          {{else}}
            <span class="ai-spam__llm-placeholder">
              <LinkTo @route="adminPlugins.show.discourse-ai-models.new">
                {{i18n "discourse_ai.spam.no_llms"}}
              </LinkTo>
            </span>
          {{/if}}
        </div>

        {{#if this.availableDecisionModels.length}}
          <div class="ai-spam__decision-model">
            <label class="ai-spam__decision-model-label">
              {{i18n "discourse_ai.spam.select_decision_model"}}
              <DTooltip
                @content={{i18n "discourse_ai.spam.decision_model_help"}}
                @icon="circle-question"
              />
            </label>
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelect
                class="ai-spam__decision-model-selector"
                @clearMode="button"
                @onChange={{this.updateDecisionModel}}
                @options={{this.availableDecisionModels}}
                @texts={{hash
                  ariaLabel=(i18n "discourse_ai.spam.select_decision_model")
                  placeholder=(i18n
                    "discourse_ai.spam.no_decision_model_selected"
                  )
                }}
                @value={{this.selectedDecisionModelId}}
              />
            {{else}}
              <ComboBox
                class="ai-spam__decision-model-selector"
                @content={{this.availableDecisionModels}}
                @onChange={{this.updateDecisionModel}}
                @options={{hash
                  none="discourse_ai.spam.no_decision_model_selected"
                }}
                @value={{this.selectedDecisionModelId}}
              />
            {{/if}}
          </div>
        {{/if}}

        {{#if this.selectedLLM}}
          <div class="ai-spam__agent">
            <label class="ai-spam__agent-label" id="ai-spam-agent-label">
              {{~i18n "discourse_ai.spam.select_agent"~}}
            </label>
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelect
                class="ai-spam__agent-selector"
                @ariaLabelledBy="ai-spam-agent-label"
                @clearMode="never"
                @onChange={{this.updateAgent}}
                @options={{this.availableAgents}}
                @value={{this.selectedAgentId}}
              />
            {{else}}
              <ComboBox
                class="ai-spam__agent-selector"
                @content={{this.availableAgents}}
                @onChange={{this.updateAgent}}
                @value={{this.selectedAgentId}}
              />
            {{/if}}
          </div>
        {{/if}}

        <div class="ai-spam__instructions">
          <label class="ai-spam__instructions-label">
            {{i18n "discourse_ai.spam.custom_instructions"}}
            <DTooltip
              @content={{i18n "discourse_ai.spam.custom_instructions_help"}}
              @icon="circle-question"
            />
          </label>
          <textarea
            class="ai-spam__instructions-input"
            placeholder={{i18n
              "discourse_ai.spam.custom_instructions_placeholder"
            }}
            {{on "input" (withEventValue (fn (mut this.customInstructions)))}}
          >{{this.customInstructions}}</textarea>
          <DButton
            class="ai-spam__instructions-save btn-primary"
            @action={{this.save}}
            @label="discourse_ai.spam.save_button"
          />
          <DButton
            class="btn-default"
            @action={{this.showTestModal}}
            @label="discourse_ai.spam.test_button"
          />
        </div>
      </section>

      {{! In the new navigation, Spam's Overview has these numbers. }}
      {{#unless this.siteSettings.admin_new_navigation}}
        <AdminConfigAreaCard
          class="ai-spam__stats"
          @heading="discourse_ai.spam.last_seven_days"
        >
          <:content>
            <DStatTiles as |tiles|>
              {{#each this.metrics as |metric|}}
                <tiles.Tile
                  @label={{metric.label}}
                  @tooltip={{metric.tooltip}}
                  @url={{metric.href}}
                  @value={{metric.value}}
                />
              {{/each}}
            </DStatTiles>
          </:content>
        </AdminConfigAreaCard>
      {{/unless}}
    </div>
  </template>
}
