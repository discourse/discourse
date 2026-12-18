import { tracked } from "@glimmer/tracking";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import AdminSearchModal from "discourse/admin/components/modal/admin-search";
import { embeddedTabUrl } from "discourse/admin/lib/admin-ia-feature-route";
import { pageForRoute } from "discourse/admin/lib/admin-ia-page";
import { setAdminIaRouter } from "discourse/admin/lib/admin-ia-routes";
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
    return this.siteSettings.admin_new_navigation && this.currentUser?.staff;
  }

  titleToken() {
    return i18n("admin_title");
  }

  // Before the feature routes build their models, which leave out tabs
  // whose route isn't loaded.
  beforeModel() {
    setAdminIaRouter(this.router);
  }

  activate() {
    if (this.#usesNewNavigation) {
      this.adminFeaturesFavorites.load();
      this.adminFeaturesHistory.load();
    }
    this.router.on("routeDidChange", this, this.recordVisit);
    this.router.on("routeDidChange", this, this.redirectToEmbeddedTab);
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
    this.router.off("routeDidChange", this, this.redirectToEmbeddedTab);
    this.controllerFor("application").set("showTop", true);

    this.keyboardShortcuts.unbind({
      [`${PLATFORM_KEY_MODIFIER}+/`]: this.showAdminSearchModal,
    });

    if (!transition?.to.name.startsWith("admin")) {
      this.adminSidebarStateManager.stopForcingAdminSidebar();
    }
  }

  // Spike: today's page for a tab that embeds it opens inside the tab. After
  // the change, not during it: routes that redirect (e.g. the users list
  // index) would otherwise break the URL update.
  redirectToEmbeddedTab(transition) {
    if (!this.#usesNewNavigation || !this.currentUser.admin) {
      return;
    }
    next(() => {
      const url = embeddedTabUrl(transition.to);
      if (url && this.router.currentRouteName === transition.to.name) {
        this.router.replaceWith(url);
      }
    });
  }

  recordVisit() {
    if (!this.#usesNewNavigation) {
      return;
    }
    const page = pageForRoute(this.router.currentRoute);
    if (page) {
      this.adminFeaturesHistory.record({
        ...page,
        url: this.router.currentURL.replace(/#.*$/, ""),
      });
    }
  }

  showAdminSearchModal(event) {
    event.preventDefault();
    event.stopPropagation();
    this.modal.show(AdminSearchModal);
  }
}
