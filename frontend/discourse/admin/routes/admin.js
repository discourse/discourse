import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminSearchModal from "discourse/admin/components/modal/admin-search";
import { pageForRoute } from "discourse/admin/lib/admin-ia-page";
import DiscourseRoute from "discourse/routes/discourse";
import { PLATFORM_KEY_MODIFIER } from "discourse/services/keyboard-shortcuts";
import { i18n } from "discourse-i18n";

export default class AdminRoute extends DiscourseRoute {
  @service adminFeaturesFavorites;
  @service adminFeaturesHistory;
  @service adminSidebarStateManager;
  @service currentUser;
  @service router;
  @service siteSettings;
  @service keyboardShortcuts;
  @service modal;

  @tracked initialSidebarState;

  // Spike: History and Favorites for the `admin_new_navigation` upcoming change.
  get #usesNewNavigation() {
    return this.siteSettings.admin_new_navigation && this.currentUser?.admin;
  }

  titleToken() {
    return i18n("admin_title");
  }

  activate() {
    if (this.#usesNewNavigation) {
      this.adminFeaturesFavorites.load();
      this.adminFeaturesHistory.load();
    }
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

  recordVisit() {
    if (!this.#usesNewNavigation) {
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
