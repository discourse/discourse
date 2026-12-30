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
// posts 428 and 436). Going to a feature opens its group, unless the feature is
// a favorite, and closes the one you left. A group's own page opens and closes
// nothing, so its name doesn't either. Its arrow does, in place.
export default class AdminSidebarGroups extends Service {
  @service adminFeaturesFavorites;
  @service router;

  @tracked open = null;

  #currentItem;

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
    const item = activeItemId(currentRoute);
    const isAnother = item !== this.#currentItem;
    this.#currentItem = item;

    const id = activeGroupId(currentRoute);
    // Between a feature's tabs, on Home and on a group's page, nothing moves.
    if (!item || !id || !isAnother || this.open === id) {
      return;
    }
    this.open = this.#isFavorite() ? null : id;
  }

  // A favorite page of cards stands for that page, not for its features.
  #isFavorite() {
    const { router } = this;
    const url = activeFavoriteUrl(this.adminFeaturesFavorites.pages, router);
    return (
      Boolean(url) && Boolean(activePage(router.recognize(getURL(url))).itemId)
    );
  }
}
