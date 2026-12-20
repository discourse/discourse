import { service } from "@ember/service";
import { showsInPlace } from "discourse/admin/lib/admin-ia-destination";
import { findAdminIaItem } from "discourse/admin/lib/admin-ia-registry";
import DiscourseRoute from "discourse/routes/discourse";

// While the new admin navigation is on, admins' review settings are the
// Moderation › Review › Settings feature tab, as long as it shows them.
function settingsTab(user) {
  const item = findAdminIaItem("moderation", "review", user);
  const tab = item?.tabs.find(({ id }) => id === "settings");
  if (tab && showsInPlace(item, tab)) {
    return "/admin/features/moderation/review/settings";
  }
}

export default class ReviewSettings extends DiscourseRoute {
  @service currentUser;
  @service router;
  @service siteSettings;

  beforeModel() {
    if (this.siteSettings.admin_new_navigation && this.currentUser?.admin) {
      const tab = settingsTab(this.currentUser);
      if (tab) {
        this.router.replaceWith(tab);
      }
    }
  }

  model() {
    return this.store.find("reviewable-settings");
  }
}
