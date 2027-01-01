import Controller from "@ember/controller";
import { computed } from "@ember/object";
import { service } from "@ember/service";
import { currentPageClassNames } from "discourse/admin/lib/admin-page-class-names";

export default class AdminController extends Controller {
  @service router;
  @service currentUser;

  @computed("siteSettings.enable_group_directory")
  get showGroups() {
    return !this.siteSettings?.enable_group_directory;
  }

  @computed("siteSettings.enable_badges")
  get showBadges() {
    return this.currentUser.get("admin") && this.siteSettings?.enable_badges;
  }

  @computed("router._router.currentPath", "router.currentRoute")
  get adminContentsClassName() {
    let cssClasses = currentPageClassNames(this.router).join(" ");

    // this is done to avoid breaking css customizations
    if (cssClasses.includes("dashboard")) {
      cssClasses = `${cssClasses} dashboard-next`;
    }

    return cssClasses;
  }
}
