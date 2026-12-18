import { action } from "@ember/object";
import { service } from "@ember/service";
import SiteSettingFilter from "discourse/admin/lib/site-setting-filter";
import SiteSetting from "discourse/admin/models/site-setting";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

/**
 * @typedef {Object} SiteSettingCategory
 * @property {string} nameKey
 * @property {string} name
 * @property {import("discourse/admin/models/site-setting").default[]} siteSettings
 * @property {number | string} [count]
 * @property {boolean} [hasMore]
 * @property {number} [maxResults]
 */
export default class AdminSiteSettingsRoute extends DiscourseRoute {
  @service adminSiteSettingStore;
  @service currentUser;
  @service router;
  @service siteSettingChangeTracker;
  @service siteSettings;

  queryParams = {
    filter: {
      replace: true,
      refreshModel: true,
    },
    onlyOverridden: {
      replace: true,
      refreshModel: true,
    },
    dependsOn: {
      replace: true,
      refreshModel: true,
    },
  };

  #cacheVersion;

  /** @type {SiteSettingCategory[] | null} */
  _siteSettings = null;

  titleToken() {
    return i18n("admin.config.site_settings.title");
  }

  // Spike: with the `admin_new_navigation` upcoming change, links to a setting
  // here (setting descriptions, the plugins list) open All settings with the
  // same filter. The Classic view, opened from All settings, still filters
  // in place.
  beforeModel(transition) {
    const { filter, onlyOverridden, dependsOn } = transition.to.queryParams;
    if (
      filter &&
      !onlyOverridden &&
      !dependsOn &&
      this.siteSettings.admin_new_navigation &&
      this.currentUser?.admin &&
      !transition.from?.name.startsWith("adminSiteSettings")
    ) {
      this.router.replaceWith("adminAllSettings", { queryParams: { filter } });
    }
  }

  async model(params) {
    const cacheVersion = this.adminSiteSettingStore.cacheVersion;
    if (!this._siteSettings || this.#cacheVersion !== cacheVersion) {
      this._siteSettings = await SiteSetting.findAll();
      this.#cacheVersion = cacheVersion;
      this.adminSiteSettingStore.register(
        this._siteSettings.flatMap((category) => category.siteSettings)
      );
    }

    return {
      filteredSettings: this.filterSettings(
        params.filter,
        params.onlyOverridden,
        params.dependsOn
      ),
      filtersApplied:
        params.filter || params.onlyOverridden || params.dependsOn,
      activeFilter: params.filter ?? "",
    };
  }

  @action
  async willTransition(transition) {
    if (
      this.siteSettingChangeTracker.hasUnsavedChanges &&
      transition.from.name !== transition.to.name
    ) {
      transition.abort();
      if (this.siteSettingChangeTracker.isSaving) {
        return;
      }

      await this.siteSettingChangeTracker.confirmTransition();

      transition.retry();
    }
  }

  /** @returns {SiteSettingCategory[]} */
  @action
  filterSettings(filter, onlyOverridden, dependsOn) {
    const settingFilter = new SiteSettingFilter(this._siteSettings);

    return settingFilter.filterSettings(filter, {
      onlyOverridden: onlyOverridden === "true",
      dependsOn,
    });
  }

  resetController(controller, isExiting) {
    if (isExiting) {
      controller.set("filter", "");
    }
  }
}
