import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { next, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import AdminSearchModal from "discourse/admin/components/modal/admin-search";
import { titleInFeature } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { currentFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";
import { pageForRoute } from "discourse/admin/lib/admin-ia-page";
import { loadAdminFeatureData } from "discourse/admin/lib/admin-ia-plugin-features";
import { setAdminIaRouter } from "discourse/admin/lib/admin-ia-routes";
import {
  adminPageRedirectTarget,
  isUnderHiddenTab,
  transitionUrl,
} from "discourse/admin/lib/admin-page-redirects";
import { loadAdminNewNavigation } from "discourse/lib/sidebar/admin-sidebar";
import DiscourseRoute from "discourse/routes/discourse";
import { PLATFORM_KEY_MODIFIER } from "discourse/services/keyboard-shortcuts";
import { i18n } from "discourse-i18n";

const TAB_LINK = ".admin-feature-item__tab a";

export default class AdminRoute extends DiscourseRoute {
  @service adminFeaturesFavorites;
  @service adminFeaturesHistory;
  @service adminSidebarStateManager;
  @service commandCenter;
  @service currentUser;
  @service keyboardShortcuts;
  @service modal;
  @service router;
  @service siteSettings;

  @tracked initialSidebarState;

  #searchKeysBound = false;
  #followingRedirects = false;
  #watchingRoutes = false;
  #tabChosenByKeyboard = false;

  #noteTabFocus = () => {
    this.#tabChosenByKeyboard = !!document.activeElement?.matches(
      `${TAB_LINK}:focus-visible`
    );
  };

  // Links lose focus once their page opens, and a plugin's page brings its own
  // copy of the tabs. Someone choosing tabs by keyboard stays on the tabs
  // instead of starting over at the top of the page.
  #keepTabFocus = (transition) => {
    if (!this.#tabChosenByKeyboard || transition.isAborted) {
      return;
    }
    next(() => {
      if (document.activeElement === document.body) {
        document
          .querySelector(".admin-feature-item__tab.active a")
          ?.focus({ preventScroll: true });
      }
    });
  };

  // An old admin URL whose page now lives on a feature tab opens the tab, for
  // admins: moderators may not be served every old page the map lists.
  // Theirs go back to the features they have from a page under a tab they
  // don't, as the tab itself does.
  #followRedirect = (transition) => {
    const name = transition.to?.name;
    if (
      transition.isAborted ||
      !name?.startsWith("admin") ||
      name.startsWith("adminFeatures")
    ) {
      return;
    }
    const url = transitionUrl(this.router, transition);
    const target = url && this.#redirectFor(url);
    if (target) {
      // After the old route's own query param changes, which may refresh it
      // and would take the tab's query params from the old URL.
      schedule("actions", this.router, "transitionTo", target);
    }
  };

  // The History page lists the others, so it isn't one of them.
  #recordVisit = async () => {
    if (this.router.currentRouteName === "adminHistory") {
      return;
    }
    const url = this.router.currentURL;
    const page = await pageForRoute(this.router.currentRoute);
    if (page && !this.isDestroying) {
      this.adminFeaturesHistory.record({ ...page, url });
    }
  };

  get #newNavigation() {
    return this.siteSettings.admin_new_navigation && this.currentUser?.staff;
  }

  // A feature's tab opens before its page has loaded.
  buildRouteInfoMetadata() {
    return { restoreScrollOnceLoaded: Boolean(this.#newNavigation) };
  }

  titleToken() {
    return i18n("admin_title");
  }

  // Before the child routes' models, which read the new navigation's registry.
  beforeModel(transition) {
    if (this.#newNavigation) {
      setAdminIaRouter(this.router);
      return Promise.all([
        loadAdminFeatureData(),
        loadAdminNewNavigation(),
      ]).then(() => {
        // From here on, as a page that doesn't exist sends its visitor on
        // before the admin has activated.
        if (!this.#followingRedirects) {
          this.#followingRedirects = true;
          this.router.on("routeWillChange", this.#followRedirect);
        }
        this.#followRedirect(transition);
      });
    }
  }

  activate() {
    if (this.#newNavigation) {
      this.adminFeaturesFavorites.load();
      this.#watchingRoutes = true;
      this.router.on("routeWillChange", this.#noteTabFocus);
      this.router.on("routeDidChange", this.#keepTabFocus);
      this.router.on("routeDidChange", this.#recordVisit);
      this.#bindSearchKeys();
    }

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
    if (this.#watchingRoutes) {
      this.#watchingRoutes = false;
      this.router.off("routeWillChange", this.#noteTabFocus);
      this.router.off("routeDidChange", this.#keepTabFocus);
      this.router.off("routeDidChange", this.#recordVisit);
    }

    if (this.#followingRedirects) {
      this.#followingRedirects = false;
      this.router.off("routeWillChange", this.#followRedirect);
    }

    this.controllerFor("application").set("showTop", true);

    this.keyboardShortcuts.unbind({
      [`${PLATFORM_KEY_MODIFIER}+/`]: this.showAdminSearchModal,
    });

    if (!transition?.to.name.startsWith("admin")) {
      this.adminSidebarStateManager.stopForcingAdminSidebar();
    }
  }

  showAdminSearchModal(event) {
    event.preventDefault();
    event.stopPropagation();
    if (this.siteSettings.enable_command_center) {
      this.commandCenter.open({
        scope: this.#newNavigation ? "admin" : null,
      });
      return;
    }

    this.modal.show(AdminSearchModal);
  }

  // The keys on Home's search box, for the whole admin. They stay bound: outside
  // the admin they do what they did before.
  #bindSearchKeys() {
    if (this.#searchKeysBound) {
      return;
    }
    this.#searchKeysBound = true;
    this.keyboardShortcuts.addShortcut(
      `${PLATFORM_KEY_MODIFIER}+k`,
      (event) => {
        event.preventDefault();
        event.stopPropagation();
        this.adminSidebarStateManager.toggleSearch();
      },
      { global: true, context: (event) => this.#keysOpenSearch(event.target) }
    );
  }

  // Not where the keys insert a link, or in another dialog's fields.
  #keysOpenSearch(target) {
    if (
      !this.router.currentRouteName?.startsWith("admin") ||
      !this.adminSidebarStateManager.canSearch
    ) {
      return false;
    }
    if (this.adminSidebarStateManager.searchOpen) {
      return true;
    }
    return target.matches?.("input")
      ? !target.closest(".d-modal")
      : !target.closest?.("textarea, select, [contenteditable='true']");
  }

  #redirectFor(url) {
    const target = adminPageRedirectTarget(url, this.currentUser, this.router);
    if (target || this.currentUser?.admin) {
      return target;
    }
    return isUnderHiddenTab(url, this.currentUser) ? "/admin/features" : null;
  }

  // A page under a feature's tab (a webhook, a permalink) that has no title of
  // its own is named by the tab. A page named like its tab is named once.
  // A phone's header names a tab's feature, as its tabs name the tab.
  @action
  _collectTitleTokens(tokens) {
    if (this.#newNavigation) {
      const trail = currentFeatureTrail(this);
      const names = new Set(
        trail && !tokens.length ? titleInFeature(trail) : tokens
      );
      tokens.splice(0, tokens.length, ...names);
      if (trail?.ownPage) {
        tokens.pageTitle = trail.item.name;
      }
    }
    return super._collectTitleTokens(tokens);
  }
}
