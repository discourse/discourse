import { service } from "@ember/service";
import SiteSetting, {
  isSettingValueTrue,
} from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { getSettingGroupsForFeature } from "discourse/plugins/discourse-ai/discourse/lib/ai-feature-setting-groups";
import { dedicatedSettingsRoute } from "../../../../lib/ai-feature-settings-route.js";

// These exist only while Automation is on, but have a feature tab either way.
const AUTOMATION_MODULES = ["automation_reports", "automation_triage"];

export default class AdminPluginsShowDiscourseAiFeaturesEdit extends DiscourseRoute {
  @service router;
  @service siteSettings;

  async model(params) {
    const allFeatures = this.modelFor(
      "adminPlugins.show.discourse-ai-features"
    );
    const id = parseInt(params.id, 10);
    const currentFeature = allFeatures.find(
      (feature) => feature.module_name === params.id || feature.id === id
    );

    if (!currentFeature) {
      return this.siteSettings.admin_new_navigation &&
        AUTOMATION_MODULES.includes(params.id)
        ? { module_name: params.id, unavailable: true }
        : undefined;
    }
    if (dedicatedSettingsRoute(currentFeature.module_name)) {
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
    } else if (
      this.siteSettings.admin_new_navigation &&
      transition.to.params.id !== model.module_name
    ) {
      // A module's feature tab owns the URL with its name.
      this.router.replaceWith(this.routeName, model.module_name);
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
