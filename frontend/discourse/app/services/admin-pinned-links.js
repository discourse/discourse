import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import { DEFAULT_PINNED } from "discourse/lib/sidebar/admin-new-navigation";

// Spike: the links this admin pinned in the admin sidebar, private to this
// browser.
export default class AdminPinnedLinks extends Service {
  @service currentUser;
  @service keyValueStore;

  @tracked names = this.keyValueStore.getObject(this.#key) ?? DEFAULT_PINNED;

  get #key() {
    return `admin_pinned_links_${this.currentUser?.id}`;
  }

  save(names) {
    this.names = names;
    this.keyValueStore.setObject({ key: this.#key, value: names });
  }

  reset() {
    this.names = DEFAULT_PINNED;
    this.keyValueStore.remove(this.#key);
  }
}
