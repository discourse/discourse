import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/components/admin-feature-breadcrumbs";
import { setupGroup } from "discourse/admin/lib/admin-ia-forms";
import { isSettingValueTrue } from "discourse/admin/models/site-setting";
import { toggleSettingFor } from "discourse/lib/admin-ia-sections";
import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";
import AiMissingChoicesFields from "../../../../components/ai-missing-choices-fields.gjs";
import { missingChoicesLink } from "../../../../lib/missing-choice-links.js";
import {
  findSetting,
  isSettingVisible,
  saveSettings,
} from "../../../../lib/site-settings-form.js";

const SENTIMENT_SETTING_LABELS = {
  ai_sentiment_enabled: "enabled",
  ai_sentiment_emotion_enabled: "enabled",
  ai_sentiment_sentiment_classification_strategy: "backend",
  ai_sentiment_sentiment_agent: "agent",
  ai_sentiment_sentiment_decision_model: "decision_model",
  ai_sentiment_emotion_classification_strategy: "backend",
  ai_sentiment_emotion_agent: "agent",
  ai_sentiment_emotion_decision_model: "decision_model",
  ai_sentiment_backfill_maximum_posts_per_hour: "posts_per_hour",
  ai_sentiment_backfill_post_max_age_days: "post_age_limit",
};

// Modules whose editor is only their settings in groups show them as a simple
// form, like every other settings tab. Review queue and sentiment relabel
// their settings and add guidance, so they keep this editor.
const SIMPLE_FORM_MODULES = [
  "ai_helper",
  "bot",
  "concepts",
  "discord",
  "embeddings",
  "image_caption",
  "search",
  "summarization",
];

// Settings whose choices may not exist yet: their card offers to create one.
const MISSING_CHOICES_SETTINGS = [
  "ai_default_llm_model",
  "ai_embeddings_selected_model",
];
const componentFor = (settings) =>
  settings.some((name) => MISSING_CHOICES_SETTINGS.includes(name))
    ? AiMissingChoicesFields
    : undefined;

export default class AdminPluginsShowDiscourseAiFeaturesEditController extends Controller {
  @service adminFeatureToggles;
  @service currentUser;
  @service toasts;
  @service router;

  @tracked settings = [];
  @tracked reviewOrigin = null;
  @tracked fromFeaturesList = false;

  get backLink() {
    if (this.reviewOrigin) {
      return { ...this.reviewOrigin, label: "review.back_to_queue" };
    }
    return {
      route: "adminPlugins.show.discourse-ai-features",
      label: "discourse_ai.features.back",
    };
  }

  // A feature tab opens this page in the feature's header and tabs, which
  // name it; the page's own title goes, and Back stays only to return to the
  // list it was opened from.
  get inFeature() {
    return Boolean(
      currentFeatureTrail({
        currentUser: this.currentUser,
        router: this.router,
      })
    );
  }

  get showBackLink() {
    return (
      !this.inFeature || Boolean(this.reviewOrigin) || this.fromFeaturesList
    );
  }

  get isAutomation() {
    return ["automation_reports", "automation_triage"].includes(
      this.model?.module_name
    );
  }

  get uncertainCount() {
    return this.model?.reviewScanSummary?.counts?.uncertain ?? 0;
  }

  // The setting the feature's header switch edits, so the editor leaves it out.
  get headerSwitch() {
    const trail = currentFeatureTrail({
      currentUser: this.currentUser,
      router: this.router,
    });
    return trail && toggleSettingFor(trail.item.id);
  }

  // The form's data with the header switch as it is now, for what shows by it.
  @action
  withHeaderSwitch(data) {
    const setting = this.headerSwitch;
    return setting && this.adminFeatureToggles.has(setting)
      ? { ...data, [setting]: this.adminFeatureToggles.isOn(setting) }
      : data;
  }

  @action
  isSettingVisible(setting, data) {
    const toggle = this.headerSwitch;
    return (
      !(toggle && setting?.setting === toggle) &&
      isSettingVisible(this.settings, setting, this.withHeaderSwitch(data))
    );
  }

  // A group whose fields are all hidden has nothing under its title.
  @action
  shownGroups(editor, data) {
    return editor.settingGroups.filter((group) =>
      group.settings.some((name) =>
        this.isSettingVisible(findSetting(editor.feature_settings, name), data)
      )
    );
  }

  // The simple form's cards are the editor's groups.
  @action
  simpleFormFor(editor) {
    if (!SIMPLE_FORM_MODULES.includes(editor?.module_name)) {
      return;
    }
    const toggle = this.headerSwitch;
    const item = currentFeatureTrail({
      currentUser: this.currentUser,
      router: this.router,
    })?.item;
    const setup = item?.setupSettings ?? [];
    const groups = (editor.settingGroups ?? []).map((group) => {
      const settings = group.settings.filter(
        (name) => name !== toggle && !setup.includes(name)
      );
      return {
        id: group.key,
        heading: group.titleKey,
        description: group.descriptionKey,
        settings,
        component: componentFor(settings),
      };
    });
    if (setup.length) {
      groups.unshift(setupGroup(item, { component: componentFor(setup) }));
    }
    const names = groups.flatMap((group) => group.settings);
    return names.length ? { groups, names } : undefined;
  }

  @action
  refreshModule() {
    this.router.refresh("adminPlugins.show.discourse-ai-features");
  }

  @action
  canRescanUncertain(formData) {
    const data = this.withHeaderSwitch(formData);
    return (
      this.model?.module_name === "review_queue" &&
      isSettingValueTrue(data?.ai_reviewable_action_suggestions_enabled) &&
      Boolean(data.ai_reviewable_action_decision_model) &&
      this.uncertainCount > 0 &&
      !this.model?.reviewScanSummary?.blocker
    );
  }

  @action
  onRegisterFormApi(api) {
    this.formApi = api;
  }

  @action
  findSetting(settingName) {
    return findSetting(this.settings, settingName);
  }

  @action
  settingDefinition(setting) {
    if (this.model?.module_name === "review_queue") {
      return {
        ...setting.definition,
        label: i18n(`discourse_ai.features.review_queue.${setting.setting}`),
      };
    }
    const labelKey = SENTIMENT_SETTING_LABELS[setting.setting];
    if (!labelKey) {
      return setting.definition;
    }

    const definition = {
      ...setting.definition,
      label: i18n(`discourse_ai.features.sentiment.${labelKey}`),
    };

    switch (labelKey) {
      case "backend":
        definition.description = undefined;
        definition.valid_values = definition.valid_values.map((choice) => {
          const value = typeof choice === "object" ? choice.value : choice;
          return {
            value,
            name: i18n(`discourse_ai.features.backends.${value}`),
          };
        });
        break;
      case "agent":
        definition.description = undefined;
        break;
      case "decision_model":
        definition.description =
          setting.setting === "ai_sentiment_emotion_decision_model"
            ? i18n("discourse_ai.features.sentiment.emotion_scores")
            : undefined;
        break;
      case "posts_per_hour":
        definition.description = i18n(
          "discourse_ai.features.sentiment.posts_per_hour_description"
        );
        break;
    }

    return definition;
  }

  @action
  sentimentBackendGroup(formData, backend) {
    const data = this.withHeaderSwitch(formData);
    return [
      ["emotion", "ai_sentiment_emotion_enabled"],
      ["sentiment", "ai_sentiment_enabled"],
    ].find(
      ([type, setting]) =>
        isSettingValueTrue(data[setting]) &&
        data[`ai_sentiment_${type}_classification_strategy`] === backend
    )?.[0];
  }

  @action
  missingChoicesLink(setting) {
    return missingChoicesLink(setting);
  }

  @action
  async save(data) {
    const saved = {};
    const success = await saveSettings(
      this.settings,
      data,
      this.formApi,
      (name, value) => (saved[name] = value),
      { isVisible: (setting) => this.isSettingVisible(setting, data) }
    );
    this.adminFeatureToggles.saved(saved);

    if (success) {
      let message = i18n("saved");

      if (data.rescanUncertain && this.canRescanUncertain(data)) {
        try {
          await ajax("/review/bulk/scan.json", {
            type: "POST",
            data: { operation: "rescan" },
          });
          message = i18n("discourse_ai.review_scan.admin.saved_and_rescanning");
        } catch {
          this.toasts.error({
            data: {
              message: i18n("discourse_ai.review_scan.admin.rescan_failed"),
            },
          });
          this.router.refresh("adminPlugins.show.discourse-ai-features");
          return;
        }
      }

      this.toasts.success({
        data: { message },
        duration: "short",
      });

      this.router.refresh("adminPlugins.show.discourse-ai-features");
    } else {
      this.toasts.error({
        data: {
          message: i18n("discourse_ai.features.settings_save_error"),
        },
        duration: "long",
      });
    }
  }
}
