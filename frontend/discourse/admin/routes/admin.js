import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminSearchModal from "discourse/admin/components/modal/admin-search";
import { setAdminIaRouter } from "discourse/admin/lib/admin-ia-routes";
import {
  adminPageRedirectTarget,
  transitionUrl,
} from "discourse/admin/lib/admin-page-redirects";
import { loadAdminFeatureData } from "discourse/lib/admin-ia-plugin-features";
import DiscourseRoute from "discourse/routes/discourse";
import { PLATFORM_KEY_MODIFIER } from "discourse/services/keyboard-shortcuts";
import { i18n } from "discourse-i18n";

export default class AdminRoute extends DiscourseRoute {
  @service adminSidebarStateManager;
  @service currentUser;
  @service keyboardShortcuts;
  @service modal;
  @service router;
  @service siteSettings;

  @tracked initialSidebarState;

  #followingRedirects = false;

  // An old admin URL whose page now lives on a feature tab opens the tab, for
  // admins: moderators may not be served every old page the map lists.
  #followRedirect = (transition) => {
    const name = transition.to?.name;
    if (
      !this.currentUser?.admin ||
      transition.isAborted ||
      !name?.startsWith("admin") ||
      name.startsWith("adminFeatures")
    ) {
      return;
    }
    const url = transitionUrl(this.router, transition);
    const target = url && adminPageRedirectTarget(url, this.currentUser);
    if (target) {
      this.router.transitionTo(target);
    }
  };

  get #newNavigation() {
    return this.siteSettings.admin_new_navigation && this.currentUser?.staff;
  }

  titleToken() {
    return i18n("admin_title");
  }

  // Before the child routes' models, which read the new navigation's registry.
  beforeModel(transition) {
    if (this.#newNavigation) {
      setAdminIaRouter(this.router);
      return loadAdminFeatureData().then(() =>
        this.#followRedirect(transition)
      );
    }
  }

  activate() {
    if (this.#newNavigation) {
      this.#followingRedirects = true;
      this.router.on("routeWillChange", this.#followRedirect);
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
    this.modal.show(AdminSearchModal);
  }
}
