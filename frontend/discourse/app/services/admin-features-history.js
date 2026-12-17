import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import { withinDays } from "discourse/lib/admin-features-pages";

const KEEP_DAYS = 30;
const MAX_VISITS = 500;

// Spike: the admin pages this admin visited, private to this browser.
export default class AdminFeaturesHistory extends Service {
  @service currentUser;
  @service keyValueStore;

  @tracked visits = withinDays(
    this.keyValueStore.getObject(this.#key) ?? [],
    KEEP_DAYS
  );

  get #key() {
    return `admin_features_history_${this.currentUser?.id}`;
  }

  record({ url, title, icon }) {
    if (this.visits.at(-1)?.url === url) {
      return;
    }
    this.visits = [...this.visits, { url, title, icon, at: Date.now() }].slice(
      -MAX_VISITS
    );
    this.keyValueStore.setObject({ key: this.#key, value: this.visits });
  }

  clear() {
    this.visits = [];
    this.keyValueStore.remove(this.#key);
  }
}
