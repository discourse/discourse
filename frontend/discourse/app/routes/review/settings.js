import { service } from "@ember/service";
import loadAdminModule from "discourse/lib/load-admin-module";
import DiscourseRoute from "discourse/routes/discourse";

// While the new admin navigation is on, admins' review settings are the
// Moderation › Review › Settings feature tab, as long as it shows them. The
// admin bundle is loaded on demand, so it stays out of the initial load.
async function settingsTab(user) {
  const [{ showsInPlace }, { findAdminIaItem }] = await Promise.all([
    loadAdminModule("lib/admin-ia-destination"),
    loadAdminModule("lib/admin-ia-registry"),
  ]);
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

  async beforeModel() {
    if (this.siteSettings.admin_new_navigation && this.currentUser?.admin) {
      const tab = await settingsTab(this.currentUser);
      if (tab) {
        this.router.replaceWith(tab);
      }
    }
  }

  model() {
    return this.store.find("reviewable-settings");
  }
}
