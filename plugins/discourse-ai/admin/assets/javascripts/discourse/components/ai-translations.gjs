import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import moment from "moment";
import SiteSetting from "discourse/admin/models/site-setting";
import Form from "discourse/components/form";
import PluginOutlet from "discourse/components/plugin-outlet";
import SettingDefinitionField from "discourse/components/setting-definition-field";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import MultiSelect from "discourse/select-kit/components/multi-select";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DButton from "discourse/ui-kit/d-button";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import { i18n } from "discourse-i18n";
import {
  TRANSLATION_SETTING_GROUPS,
  translationSettingDefinition,
  translationSettingVisible,
} from "../lib/ai-translation-settings.js";
import { findSetting, saveSettings } from "../lib/site-settings-form.js";
import AiTranslationModelProgressDetailCard from "./ai-translation-model-progress-detail-card.gjs";
import AiTranslationModelProgressOverviewCard from "./ai-translation-model-progress-overview-card.gjs";
import AiTranslationModelProgressOverviewSkeleton from "./ai-translation-model-progress-overview-skeleton.gjs";

export const PROGRESS_POLL_INTERVAL_MS = 15_000;
export const MAX_PROGRESS_POLL_ATTEMPTS = 20;

class ProgressPoll {
  #timer;
  #attempts = 0;

  schedule(callback) {
    if (this.#attempts >= MAX_PROGRESS_POLL_ATTEMPTS) {
      return false;
    }

    this.#timer = setTimeout(() => {
      this.#attempts++;
      callback();
    }, PROGRESS_POLL_INTERVAL_MS);
    return true;
  }

  reset() {
    clearTimeout(this.#timer);
    this.#attempts = 0;
  }
}

export default class AiTranslations extends Component {
  @service adminFeatureToggles;
  @service aiCredits;
  @service router;
  @service siteSettingChangeTracker;
  @service siteSettings;
  @service toasts;

  @tracked overviewGeneration = 0;
  @tracked overviewPollExhausted = false;
  @tracked expandedTargetType = null;
  @tracked isLoadingExpandedTargetDetails = false;
  @tracked hasExpandedTargetDetailError = false;
  @tracked displayedTargetDetails = null;
  @tracked optimisticState = null;
  @tracked formData;
  @tracked isTogglingTranslation = false;
  @tracked creditStatus = null;

  settingGroups = TRANSLATION_SETTING_GROUPS;
  #formApi;
  #overviewPoll = new ProgressPoll();
  #detailPoll = new ProgressPoll();
  #targetDetails = new Map();
  #detailRequest;

  constructor() {
    super(...arguments);
    // Preserve drafts and inline errors when readiness refreshes replace the route model.
    this.formData = this.args.model.formData;
    this._checkCredits();
  }

  // Readiness is the server's call (AI enabled, a model is available, locales
  // are saved), so it is only overridden until a refresh replaces the model.
  get #optimistic() {
    return this.optimisticState?.model === this.args.model
      ? this.optimisticState
      : null;
  }

  get creditLimitReached() {
    return this.creditStatus?.hard_limit_reached === true;
  }

  get maxLocaleToast() {
    const max = this.siteSettings.content_localization_max_locales;
    return {
      duration: "short",
      data: {
        message: i18n("discourse_ai.translations.max_locales_reached", {
          max,
        }),
      },
    };
  }

  get creditLimitWarningMessage() {
    if (!this.creditLimitReached) {
      return null;
    }
    const resetTime =
      this.creditStatus?.reset_time_formatted ||
      this.creditStatus?.reset_time_absolute;
    if (resetTime) {
      return trustHTML(
        i18n("discourse_ai.translations.credit_limit_warning", {
          reset_time: resetTime,
        })
      );
    }
    return trustHTML(
      i18n("discourse_ai.translations.credit_limit_warning_no_time")
    );
  }

  get enabled() {
    return this.#optimistic?.enabled ?? this.args.model.enabled;
  }

  get translationEnabled() {
    return (
      this.#optimistic?.translationEnabled ??
      this.args.model.translation_enabled
    );
  }

  get hasSavedLocales() {
    return Boolean(this.siteSettings.content_localization_supported_locales);
  }

  get isToggleDisabled() {
    return (
      this.isTogglingTranslation ||
      (!this.translationEnabled && !this.hasSavedLocales)
    );
  }

  get toggleDisabledReason() {
    if (!this.translationEnabled && !this.hasSavedLocales) {
      return i18n(
        "discourse_ai.translations.admin_actions.enable_translations_disabled"
      );
    }
  }

  get waitingForLanguages() {
    return this.translationEnabled && !this.hasSavedLocales;
  }

  get hiddenFromReaders() {
    return (
      this.translationEnabled &&
      this.hasSavedLocales &&
      !this.siteSettings.content_localization_enabled
    );
  }

  get hiddenFromReadersMessage() {
    return trustHTML(i18n("discourse_ai.translations.hidden_from_readers"));
  }

  get localeDefinition() {
    return translationSettingDefinition(
      this.findSetting("content_localization_supported_locales")
    );
  }

  get isDetailStateOverlay() {
    return Boolean(
      this.displayedTargetDetails &&
      (this.isLoadingExpandedTargetDetails || this.hasExpandedTargetDetailError)
    );
  }

  get expandedTargetTitle() {
    if (!this.expandedTargetType) {
      return null;
    }

    return i18n(
      `discourse_ai.translations.model_progress.targets.${this.expandedTargetType}.title`
    );
  }

  @bind
  async loadProgress(_generation, { signal } = {}) {
    const response = await ajax(
      "/admin/plugins/discourse-ai/ai-translations/progress.json"
    );

    if (this.isDestroying || signal?.aborted || !this.enabled) {
      return response;
    }

    if (response?.status === "computing") {
      this.overviewPollExhausted = !this.#overviewPoll.schedule(() => {
        this.overviewGeneration++;
      });
    } else {
      this.#overviewPoll.reset();
    }

    return response;
  }

  @action
  findSetting(name) {
    return findSetting(this.args.model.settings, name);
  }

  @action
  isSettingVisible(setting, data) {
    return translationSettingVisible(this.args.model.settings, setting, data);
  }

  localeValues(value) {
    return value ? value.split("|").filter(Boolean) : [];
  }

  @action
  localeCount(value) {
    return this.localeValues(value).length;
  }

  @action
  updateLocales(field, locales) {
    const max = this.siteSettings.content_localization_max_locales;
    if (max && locales.length > max) {
      this.toasts.error(this.maxLocaleToast);
      return;
    }
    field.set(locales.join("|"));
  }

  @action
  registerFormApi(api) {
    this.#formApi = api;
  }

  @action
  async save(data) {
    const settings = this.args.model.settings;
    const allowed = findSetting(settings, "allowed_user_locales");
    if (
      allowed.value !== data.allowed_user_locales &&
      !(await this.siteSettingChangeTracker.confirmChanges(
        allowed,
        data.allowed_user_locales
      ))
    ) {
      return;
    }
    const saved = {};
    const success = await saveSettings(
      settings,
      data,
      this.#formApi,
      (key, value) => {
        saved[key] = value;
        if (key in this.siteSettings) {
          this.siteSettings[key] = value;
        }
      },
      { isVisible: (setting) => this.isSettingVisible(setting, data) }
    );
    this.adminFeatureToggles.saved(saved);

    if (success) {
      this.toasts.success({
        data: { message: i18n("saved") },
        duration: "short",
      });
    } else {
      this.toasts.error({
        data: {
          message: i18n("discourse_ai.translations.settings_save_error"),
        },
        duration: "long",
      });
    }

    // Some settings save even when others fail.
    await this.#refreshModel();

    this.retryOverviewProgress();
    this.#targetDetails.clear();
    if (this.enabled && this.expandedTargetType) {
      this.retryTargetDetails();
    }
  }

  @action
  async toggleTranslationEnabled() {
    if (this.isToggleDisabled) {
      return;
    }

    this.isTogglingTranslation = true;
    try {
      const value = !this.translationEnabled;
      await SiteSetting.update("ai_translation_enabled", value);
      this.siteSettings.ai_translation_enabled = value;
      this.adminFeatureToggles.saved({ ai_translation_enabled: value });
      // Readiness stays false until the server confirms it for the new value.
      this.optimisticState = {
        model: this.args.model,
        translationEnabled: value,
        enabled: false,
      };
      if (!value) {
        this.resetProgress();
      }
      await this.#refreshModel();
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.isTogglingTranslation = false;
    }
  }

  @bind
  backfillStatusMessage(targets) {
    const { backfill_enabled, backfill_start_date } = this.args.model;

    if (!backfill_enabled) {
      return i18n("discourse_ai.translations.stats.backfill_disabled");
    }

    const posts = targets?.find(({ target_type }) => target_type === "post");
    const totalRemaining = posts
      ? posts.total_count - posts.translated_count
      : 0;

    if (!backfill_start_date || totalRemaining <= 0) {
      return null;
    }

    const formattedDate = new Date(backfill_start_date).toLocaleDateString(
      undefined,
      {
        year: "numeric",
        month: "long",
        day: "numeric",
        timeZone: "UTC",
      }
    );

    return trustHTML(
      i18n("discourse_ai.translations.stats.backfill_message", {
        date: formattedDate,
        settingsUrl: "#ai-translations-backfill",
      })
    );
  }

  @bind
  cachedResultsNotice(cachedAt) {
    if (!cachedAt) {
      return null;
    }

    return i18n("discourse_ai.translations.cached_results_notice", {
      relative_time: moment(cachedAt).fromNow(),
    });
  }

  @action
  toggleTarget(targetType) {
    this.#detailPoll.reset();
    this.#detailRequest = null;
    if (this.expandedTargetType === targetType) {
      this.expandedTargetType = null;
      this.displayedTargetDetails = null;
      return;
    }

    this.expandedTargetType = targetType;
    this.#loadTargetDetails();
  }

  @action
  retryOverviewProgress() {
    this.#overviewPoll.reset();
    this.overviewPollExhausted = false;
    this.overviewGeneration++;
  }

  @action
  retryTargetDetails() {
    this.#detailPoll.reset();
    this.#loadTargetDetails();
  }

  @action
  resetProgress() {
    this.#overviewPoll.reset();
    this.#detailPoll.reset();
    this.#detailRequest = null;
    this.#targetDetails.clear();
    this.expandedTargetType = null;
    this.displayedTargetDetails = null;
    this.overviewPollExhausted = false;
  }

  async #refreshModel() {
    const previousData = this.args.model.formData;
    try {
      await this.router.refresh();
      for (const [name, value] of Object.entries(this.args.model.formData)) {
        if (
          value !== previousData[name] &&
          this.#formApi?.get(name) === previousData[name]
        ) {
          await this.#formApi.set(name, value);
          this.#formApi.commitField(name);
        }
      }
    } catch {
      // The settings were saved; a failed refresh only leaves stale readiness.
    }
  }

  async #loadTargetDetails() {
    const targetType = this.expandedTargetType;
    this.hasExpandedTargetDetailError = false;
    if (this.#targetDetails.has(targetType)) {
      this.displayedTargetDetails = this.#targetDetails.get(targetType);
      this.isLoadingExpandedTargetDetails = false;
      return;
    }

    this.isLoadingExpandedTargetDetails = true;
    const request = ajax(
      `/admin/plugins/discourse-ai/ai-translations/progress/${targetType}.json`
    );
    this.#detailRequest = request;
    try {
      const response = await request;
      if (this.#detailRequest !== request) {
        return;
      }
      if (response.status === "computing") {
        if (this.#detailPoll.schedule(() => this.#loadTargetDetails())) {
          return;
        }
        this.hasExpandedTargetDetailError = true;
      } else {
        this.#targetDetails.set(targetType, response);
        this.displayedTargetDetails = response;
      }
    } catch {
      if (this.#detailRequest !== request) {
        return;
      }
      this.hasExpandedTargetDetailError = true;
    }
    this.isLoadingExpandedTargetDetails = false;
  }

  async _checkCredits() {
    try {
      this.creditStatus =
        await this.aiCredits.getFeatureCreditStatus("locale_detector");
    } catch {
      this.creditStatus = null;
    }
  }

  <template>
    <div class="ai-translations admin-detail">
      <DPageSubheader
        @actionsInPlace={{true}}
        @descriptionLabel={{i18n "discourse_ai.translations.description"}}
        @learnMoreUrl="https://meta.discourse.org/t/-/370969"
        @titleLabel={{i18n "discourse_ai.translations.title"}}
      >
        <:actions as |actions|>
          <actions.Wrapped>
            <div class="ai-translations__toggle-container">
              <DToggleSwitch
                aria-describedby={{if
                  this.toggleDisabledReason
                  "ai-translations-toggle-hint"
                }}
                disabled={{this.isToggleDisabled}}
                @label="discourse_ai.translations.admin_actions.enabled"
                @state={{this.translationEnabled}}
                {{on "click" this.toggleTranslationEnabled}}
              />
            </div>
          </actions.Wrapped>
        </:actions>
      </DPageSubheader>

      {{#if this.creditLimitReached}}
        <div class="alert alert-warning ai-translations__credit-warning">
          {{dIcon "triangle-exclamation"}}
          <span>{{this.creditLimitWarningMessage}}</span>
        </div>
      {{/if}}

      {{#if this.toggleDisabledReason}}
        <p
          class="ai-translations__toggle-hint"
          id="ai-translations-toggle-hint"
        >
          {{this.toggleDisabledReason}}
        </p>
      {{/if}}

      {{#if this.waitingForLanguages}}
        <div class="alert alert-warning ai-translations__languages-notice">
          {{i18n "discourse_ai.translations.waiting_for_languages"}}
        </div>
      {{/if}}

      {{#if this.hiddenFromReaders}}
        <div class="alert alert-info ai-translations__readers-notice">
          {{this.hiddenFromReadersMessage}}
        </div>
      {{/if}}

      <Form
        class="ai-translations__settings-panel"
        @data={{this.formData}}
        @onRegisterApi={{this.registerFormApi}}
        @onSubmit={{this.save}}
        as |form data|
      >
        <form.Section
          @title={{i18n "discourse_ai.translations.sections.languages"}}
        >
          <form.Field
            class="ai-translations__locales"
            @description={{this.localeDefinition.description}}
            @format="large"
            @labelFormat="full"
            @name="content_localization_supported_locales"
            @title={{this.localeDefinition.label}}
            @type="custom"
            as |field|
          >
            <field.Control>
              {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
              {{#if this.siteSettings.enable_new_select_controls}}
                <DSelectLocale
                  @multiple={{true}}
                  @onChange={{fn this.updateLocales field}}
                  @value={{this.localeValues field.value}}
                />
              {{else}}
                <MultiSelect
                  @content={{this.siteSettings.available_locales}}
                  @nameProperty="name"
                  @onChange={{fn this.updateLocales field}}
                  @options={{hash allowAny=false}}
                  @value={{this.localeValues field.value}}
                  @valueProperty="value"
                />
              {{/if}}
            </field.Control>
          </form.Field>
          <div class="ai-translations__locale-info">
            {{#if this.siteSettings.content_localization_max_locales}}
              <p class="ai-translations__locale-count">
                {{i18n
                  "discourse_ai.translations.locale_count"
                  count=(this.localeCount
                    data.content_localization_supported_locales
                  )
                  max=this.siteSettings.content_localization_max_locales
                }}
              </p>
            {{/if}}
            <PluginOutlet
              @name="ai-translations-locale-info"
              @outletArgs={{lazyHash
                localesCount=(this.localeCount
                  data.content_localization_supported_locales
                )
                maxLocales=this.siteSettings.content_localization_max_locales
              }}
            />
          </div>
        </form.Section>
        {{#each this.settingGroups as |group|}}
          {{#unless (eq group.key "languages")}}
            {{#if (eq group.key "agents")}}
              <details class="ai-translations__agents">
                <summary>{{i18n
                    "discourse_ai.translations.sections.agents"
                  }}</summary>
                <form.Section>
                  {{#each group.settings as |name|}}
                    {{#let (this.findSetting name) as |setting|}}
                      {{#if (this.isSettingVisible setting data)}}
                        <SettingDefinitionField
                          @definition={{translationSettingDefinition setting}}
                          @disabled={{setting.disabled}}
                          @form={{form}}
                        />
                      {{/if}}
                    {{/let}}
                  {{/each}}
                </form.Section>
              </details>
            {{else}}
              <form.Section
                id={{concat "ai-translations-" group.key}}
                @title={{i18n
                  (concat "discourse_ai.translations.sections." group.key)
                }}
              >
                {{#each group.settings as |name|}}
                  {{#let (this.findSetting name) as |setting|}}
                    {{#if (this.isSettingVisible setting data)}}
                      <SettingDefinitionField
                        @definition={{translationSettingDefinition setting}}
                        @disabled={{setting.disabled}}
                        @form={{form}}
                      />
                    {{/if}}
                  {{/let}}
                {{/each}}
                {{#if (eq group.key "readers")}}
                  <LinkTo
                    class="ai-translations__more-settings"
                    @route="adminConfig.localization.settings"
                  >
                    {{i18n "discourse_ai.translations.more_language_settings"}}
                  </LinkTo>
                {{/if}}
              </form.Section>
            {{/if}}
          {{/unless}}
        {{/each}}
        <form.Actions><form.Submit @label="save" /></form.Actions>
      </Form>

      {{#if this.enabled}}
        <div
          class="ai-translations__overview"
          {{willDestroy this.resetProgress}}
        >
          <DAsyncContent
            @asyncData={{this.loadProgress}}
            @context={{this.overviewGeneration}}
            @errorMode="popup"
            @retainWhileReloading={{true}}
          >
            <:loading>
              <AiTranslationModelProgressOverviewSkeleton />
            </:loading>
            <:content as |progress|>
              {{#if (eq progress.status "computing")}}
                <div class="ai-translations__computing-state">
                  <div class="ai-translations__progress-meta">
                    <span class="ai-translations__computing-notice">
                      {{i18n
                        (if
                          this.overviewPollExhausted
                          "discourse_ai.translations.model_progress.timeout"
                          "discourse_ai.translations.model_progress.loading"
                        )
                      }}
                    </span>
                    {{#if this.overviewPollExhausted}}
                      <DButton
                        class="btn-default"
                        @action={{this.retryOverviewProgress}}
                        @icon="rotate"
                        @label="discourse_ai.translations.model_progress.detail.retry"
                      />
                    {{/if}}
                  </div>
                  {{#unless this.overviewPollExhausted}}
                    <AiTranslationModelProgressOverviewSkeleton />
                  {{/unless}}
                </div>
              {{else}}
                <div class="ai-translations__progress-meta">
                  {{#let
                    (this.backfillStatusMessage progress.targets)
                    as |backfillStatusMessage|
                  }}
                    {{#if backfillStatusMessage}}
                      <div class="ai-translations__stat-item">
                        <span class="ai-translations__stat-label">
                          {{backfillStatusMessage}}
                        </span>
                      </div>
                    {{/if}}
                  {{/let}}
                  {{#let
                    (this.cachedResultsNotice progress.cached_at)
                    as |cachedResultsNotice|
                  }}
                    {{#if cachedResultsNotice}}
                      <div class="ai-translations__cached-results">
                        {{dIcon "clock-rotate-left"}}
                        <span>{{cachedResultsNotice}}</span>
                      </div>
                    {{/if}}
                  {{/let}}
                </div>

                <div
                  aria-label={{i18n
                    "discourse_ai.translations.model_progress.overview_label"
                  }}
                  class="ai-translations__overview-grid"
                >
                  {{#each progress.targets as |target|}}
                    <AiTranslationModelProgressOverviewCard
                      @expanded={{eq
                        this.expandedTargetType
                        target.target_type
                      }}
                      @onToggle={{this.toggleTarget}}
                      @target={{target}}
                    />
                  {{/each}}
                </div>
                {{#if this.expandedTargetType}}
                  <div class="ai-translation-model-progress-detail-region">
                    {{#if this.displayedTargetDetails}}
                      <div aria-hidden={{this.isDetailStateOverlay}}>
                        <AiTranslationModelProgressDetailCard
                          @data={{this.displayedTargetDetails}}
                        />
                      </div>
                    {{/if}}
                    {{#if this.isLoadingExpandedTargetDetails}}
                      <div
                        class="ai-translation-model-progress-detail-state
                          {{if this.isDetailStateOverlay '--overlay'}}"
                        role="status"
                      >
                        {{i18n
                          "discourse_ai.translations.model_progress.detail.loading"
                          target=this.expandedTargetTitle
                        }}
                      </div>
                    {{else if this.hasExpandedTargetDetailError}}
                      <div
                        class="ai-translation-model-progress-detail-state --error
                          {{if this.isDetailStateOverlay '--overlay'}}"
                        role="alert"
                      >
                        <span>
                          {{i18n
                            "discourse_ai.translations.model_progress.detail.load_error"
                            target=this.expandedTargetTitle
                          }}
                        </span>
                        <DButton
                          class="btn-default"
                          @action={{this.retryTargetDetails}}
                          @icon="rotate"
                          @label="discourse_ai.translations.model_progress.detail.retry"
                        />
                      </div>
                    {{/if}}
                  </div>
                {{/if}}
              {{/if}}
            </:content>
          </DAsyncContent>
        </div>
      {{/if}}

    </div>
  </template>
}
