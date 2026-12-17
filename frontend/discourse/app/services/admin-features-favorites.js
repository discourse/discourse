import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";

// Spike: the admin pages this admin starred, private to this browser.
export default class AdminFeaturesFavorites extends Service {
  @service currentUser;
  @service keyValueStore;

  @tracked pages = this.keyValueStore.getObject(this.#key) ?? [];

  get #key() {
    return `admin_features_favorites_${this.currentUser?.id}`;
  }

  has(url) {
    return this.pages.some((page) => page.url === url);
  }

  toggle({ url, title, icon }) {
    this.pages = this.has(url)
      ? this.pages.filter((page) => page.url !== url)
      : [...this.pages, { url, title, icon }];
    this.keyValueStore.setObject({ key: this.#key, value: this.pages });
  }
}
