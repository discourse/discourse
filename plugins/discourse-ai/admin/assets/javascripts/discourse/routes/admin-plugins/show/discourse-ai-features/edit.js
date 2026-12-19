import { service } from "@ember/service";
import SiteSetting, {
  isSettingValueTrue,
} from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { getSettingGroupsForFeature } from "discourse/plugins/discourse-ai/discourse/lib/ai-feature-setting-groups";
import { dedicatedSettingsRoute } from "../../../../lib/ai-feature-settings-route.js";

const AUTOMATION_MODULES = ["automation_reports", "automation_triage"];
const CONDITIONAL_MODULES = AUTOMATION_MODULES;

// `:id` is a module's name; a numeric id (older links) still finds it.
function findModule(modules, id) {
  return modules.find(
    (module) => module.module_name === id || String(module.id) === id
  );
}

export default class AdminPluginsShowDiscourseAiFeaturesEdit extends DiscourseRoute {
  @service router;

  async model(params) {
    const allFeatures = this.modelFor(
      "adminPlugins.show.discourse-ai-features"
    );
    const currentFeature = findModule(allFeatures, params.id);

    if (!currentFeature) {
      // A module that exists only under a condition (the automation modules
      // need Automation on) still has a page for its feature tab to open.
      return CONDITIONAL_MODULES.includes(params.id)
        ? { module_name: params.id, unavailable: true }
        : undefined;
    }

    if (
      currentFeature.module_name !== params.id ||
      dedicatedSettingsRoute(currentFeature.module_name) ||
      AUTOMATION_MODULES.includes(currentFeature.module_name)
    ) {
      return currentFeature;
    }

    const { site_settings } = await ajax("/admin/config/site_settings.json", {
      data: {
        filter_area: `ai-features/${currentFeature.module_name}`,
      },
    });

    currentFeature.feature_settings = site_settings.map((setting) =>
      SiteSetting.create(setting)
    );

    currentFeature.settingGroups = getSettingGroupsForFeature(
      currentFeature.module_name
    );

    currentFeature.formData = {};
    currentFeature.feature_settings.forEach((setting) => {
      let value = setting.value;

      if (setting.type === "bool") {
        value = value === "true" || value === true;
      }

      // With a single option, offer it rather than an empty choice to fill in.
      if (
        setting.type === "enum" &&
        !value &&
        setting.valid_values?.length === 1
      ) {
        value = setting.valid_values[0].value;
      }

      currentFeature.formData[setting.setting] = value;
    });

    if (
      currentFeature.module_name === "review_queue" &&
      isSettingValueTrue(
        currentFeature.formData.ai_reviewable_action_suggestions_enabled
      )
    ) {
      currentFeature.reviewScanSummary = await ajax(
        "/review/bulk/summary.json"
      ).catch(() => null);
    }

    return currentFeature;
  }

  redirect(model, transition) {
    if (!model) {
      this.router.replaceWith("adminPlugins.show.discourse-ai-features");
      return;
    }
    const dedicatedRoute = dedicatedSettingsRoute(model.module_name);
    if (dedicatedRoute) {
      this.router.replaceWith(dedicatedRoute);
    } else if (transition.to.params.id !== model.module_name) {
      // One URL per module: /ai-features/<module name>/edit, which its
      // feature tab owns. Numeric ids from older links land there.
      this.router.replaceWith(
        "adminPlugins.show.discourse-ai-features.edit",
        model.module_name
      );
    }
  }

  setupController(controller, model, transition) {
    super.setupController(...arguments);

    controller.set("settings", model.feature_settings);

    const from = transition.from;
    // Saving refreshes the editor without changing where Back should go.
    if (
      from?.name === this.routeName &&
      from.params.id === transition.to.params.id
    ) {
      return;
    }

    controller.reviewOrigin =
      model.module_name === "review_queue" &&
      ["review.index", "review.bulk"].includes(from?.name)
        ? { route: from.name, query: from.queryParams }
        : null;
    controller.fromFeaturesList =
      from?.name === "adminPlugins.show.discourse-ai-features.index";
  }
}
