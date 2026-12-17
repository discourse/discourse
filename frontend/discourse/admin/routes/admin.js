import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminSearchModal from "discourse/admin/components/modal/admin-search";
import { pageForRoute } from "discourse/admin/lib/admin-ia-page";
import DiscourseRoute from "discourse/routes/discourse";
import { PLATFORM_KEY_MODIFIER } from "discourse/services/keyboard-shortcuts";
import { i18n } from "discourse-i18n";

export default class AdminRoute extends DiscourseRoute {
  @service adminFeaturesHistory;
  @service adminSidebarStateManager;
  @service currentUser;
  @service router;
  @service siteSettings;
  @service keyboardShortcuts;
  @service modal;

  @tracked initialSidebarState;

  titleToken() {
    return i18n("admin_title");
  }

  activate() {
    this.router.on("routeDidChange", this, this.recordVisit);
    this.keyboardShortcuts.addShortcut(
      `${PLATFORM_KEY_MODIFIER}+/`,
      (event) => this.showAdminSearchModal(event),
      {
        global: true,
      }
    );

    this.adminSidebarStateManager.maybeForceAdminSidebar({
      onlyIfAlreadyActive: false,
    });

    this.controllerFor("application").setProperties({
      showTop: false,
    });
  }

  deactivate(transition) {
    this.router.off("routeDidChange", this, this.recordVisit);
    this.controllerFor("application").set("showTop", true);

    this.keyboardShortcuts.unbind({
      [`${PLATFORM_KEY_MODIFIER}+/`]: this.showAdminSearchModal,
    });

    if (!transition?.to.name.startsWith("admin")) {
      this.adminSidebarStateManager.stopForcingAdminSidebar();
    }
  }

  // Spike: history for the `admin_new_navigation` upcoming change.
  recordVisit() {
    if (!this.siteSettings.admin_new_navigation || !this.currentUser?.admin) {
      return;
    }
    const page = pageForRoute(this.router.currentRoute);
    if (page) {
      this.adminFeaturesHistory.record({
        ...page,
        url: this.router.currentURL,
      });
    }
  }

  showAdminSearchModal(event) {
    event.preventDefault();
    event.stopPropagation();
    this.modal.show(AdminSearchModal);
  }
}
