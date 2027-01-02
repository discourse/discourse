import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminAllSettingsRoute extends AdminNewNavigationRoute {
  @service siteSettingChangeTracker;

  queryParams = { filter: { replace: true } };

  titleToken() {
    return i18n("admin.new_navigation.all_settings.title");
  }

  // Leaving the page with unsaved settings asks first.
  @action
  async willTransition(transition) {
    if (
      this.siteSettingChangeTracker.hasUnsavedChanges &&
      transition.from?.name !== transition.to?.name
    ) {
      transition.abort();
      if (this.siteSettingChangeTracker.isSaving) {
        return;
      }

      if (await this.siteSettingChangeTracker.confirmTransition()) {
        transition.retry();
      }
    }
  }
}
