import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import { currentFeatureTrail } from "discourse/admin/components/admin-feature-breadcrumbs";
import { titleInFeature } from "discourse/admin/lib/admin-ia-breadcrumbs";
import {
  embeddedTabUrl,
  isUnderHiddenTab,
} from "discourse/admin/lib/admin-ia-feature-route";
import { pageForRoute } from "discourse/admin/lib/admin-ia-page";
import { setAdminIaRouter } from "discourse/admin/lib/admin-ia-routes";
import { loadAdminFeatureData } from "discourse/lib/admin-ia-plugin-features";
import DiscourseRoute from "discourse/routes/discourse";
import { PLATFORM_KEY_MODIFIER } from "discourse/services/keyboard-shortcuts";
import { i18n } from "discourse-i18n";

export default class AdminRoute extends DiscourseRoute {
  @service adminFeaturesFavorites;
  @service adminFeaturesHistory;
  @service adminSidebarStateManager;
  @service currentUser;
  @service router;
  @service keyboardShortcuts;
  @service commandCenter;

  @tracked initialSidebarState;

  get #usesNewNavigation() {
    return this.currentUser?.staff;
  }

  titleToken() {
    return i18n("admin_title");
  }

  // Before the child routes' models, which read the registry on a first visit.
  async beforeModel() {
    setAdminIaRouter(this.router);
    if (this.#usesNewNavigation) {
      await loadAdminFeatureData();
    }
  }

  activate() {
    if (this.#usesNewNavigation) {
      this.adminFeaturesFavorites.load();
      this.adminFeaturesHistory.load();
    }
    this.router.on("routeDidChange", this, this.recordVisit);
    this.router.on("routeDidChange", this, this.redirectToOwnPage);
    this.keyboardShortcuts.addShortcut(
      `${PLATFORM_KEY_MODIFIER}+/`,
      (event) => this.openAdminSearch(event),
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
    this.router.off("routeDidChange", this, this.redirectToOwnPage);
    this.controllerFor("application").set("showTop", true);

    this.keyboardShortcuts.unbind({
      [`${PLATFORM_KEY_MODIFIER}+/`]: this.openAdminSearch,
    });

    if (!transition?.to.name.startsWith("admin")) {
      this.adminSidebarStateManager.stopForcingAdminSidebar();
    }
  }

  // Spike: today's page for a tab that embeds it opens inside the tab; for
  // moderators, a page under an admin-only tab (a new API key) opens Home, as
  // the tab does. After the change, not during it: routes that redirect (e.g.
  // the users list index) would otherwise break the URL update.
  redirectToOwnPage(transition) {
    if (!this.#usesNewNavigation) {
      return;
    }
    next(() => {
      const url = this.currentUser.admin
        ? embeddedTabUrl(transition.to)
        : isUnderHiddenTab(this.router.currentURL, this.currentUser) &&
          "/admin";
      if (url && this.router.currentRouteName === transition.to.name) {
        this.router.replaceWith(url);
      }
    });
  }

  async recordVisit() {
    if (!this.#usesNewNavigation) {
      return;
    }
    const url = this.router.currentURL;
    const page = await pageForRoute(this.router.currentRoute);
    if (page && !this.isDestroying) {
      this.adminFeaturesHistory.record({ ...page, url });
    }
  }

  openAdminSearch(event) {
    event.preventDefault();
    event.stopPropagation();
    this.commandCenter.open({ scope: "admin" });
  }

  // A page under a feature's tab (a webhook, a permalink) that has no title of
  // its own is named by the tab. A page named like its tab is named once.
  @action
  _collectTitleTokens(tokens) {
    const trail = !tokens.length && currentFeatureTrail(this);
    const names = new Set(trail ? titleInFeature(trail) : tokens);
    tokens.splice(0, tokens.length, ...names);
    return super._collectTitleTokens(tokens);
  }
}
