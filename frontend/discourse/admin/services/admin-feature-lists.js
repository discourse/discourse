import { trackedMap } from "@ember/reactive/collections";
import Service from "@ember/service";

// Spike: how many records a feature's list tabs hold, by `item/tab`, so a
// tab can be named with its count. A feature page loads the counts of its
// lists; a list reports its own again when a record is removed.
export default class AdminFeatureLists extends Service {
  #counts = trackedMap();

  count(key) {
    return this.#counts.get(key);
  }

  setCount(key, count) {
    this.#counts.set(key, count);
  }

  // A count that can't be loaded leaves the tab with its plain name.
  async loadCount(key, loader) {
    try {
      this.setCount(key, await loader());
    } catch {
      this.#counts.delete(key);
    }
  }
}
