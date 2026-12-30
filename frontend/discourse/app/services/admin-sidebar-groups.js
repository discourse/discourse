import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import getURL from "discourse/lib/get-url";
import { activeFavoriteUrl } from "discourse/lib/sidebar/admin-active-favorite";
import {
  activeGroupId,
  activeItemId,
  activePage,
} from "discourse/lib/sidebar/admin-active-page";

// Spike: which of the admin sidebar's groups is open, one at a time (PM 420271
// post 428). Going into a group opens it, unless a favorite led there, and
// closes the one you left. Its arrow opens and closes it in place.
export default class AdminSidebarGroups extends Service {
  @service adminFeaturesFavorites;
  @service router;

  @tracked open = null;

  #current;
  #viaFavorite = false;

  constructor() {
    super(...arguments);
    this.router.on("routeDidChange", this, this.followRoute);
    this.followRoute();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.router.off("routeDidChange", this, this.followRoute);
  }

  get #onAdminPage() {
    return this.router.currentRouteName?.startsWith("admin");
  }

  toggle(id) {
    this.open = this.open === id ? null : id;
  }

  async followRoute() {
    if (!this.#onAdminPage) {
      return;
    }
    await this.adminFeaturesFavorites.load();
    if (!this.isDestroying && this.#onAdminPage) {
      this.#follow();
    }
  }

  #follow() {
    const { currentRoute } = this.router;
    const id = activeGroupId(currentRoute);
    if (!id) {
      this.#current = null; // Home: whatever is open stays open
      return;
    }

    const viaFavorite = this.#isFavorite();
    const isAnother = id !== this.#current;
    if (viaFavorite) {
      if (isAnother && this.open !== id) {
        this.open = null;
      }
    } else if (isAnother || this.#viaFavorite || !activeItemId(currentRoute)) {
      this.open = id;
    }
    this.#current = id;
    this.#viaFavorite = viaFavorite;
  }

  // A favorite page of cards stands for that page, not for its features.
  #isFavorite() {
    const { router } = this;
    const url = activeFavoriteUrl(this.adminFeaturesFavorites.pages, router);
    return (
      Boolean(url) &&
      (url === router.currentURL ||
        Boolean(activePage(router.recognize(getURL(url))).itemId))
    );
  }
}
