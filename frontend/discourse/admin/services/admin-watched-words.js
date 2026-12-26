import { getOwner } from "@ember/owner";
import Service from "@ember/service";
import WatchedWordsState from "discourse/admin/lib/watched-words-state";

// One watched words state for all the Moderation › Watched words tabs, so
// "Show words", the filter and the loaded words hold while switching tabs.
export default class AdminWatchedWords extends Service {
  state = new WatchedWordsState(getOwner(this));

  #subscribed = false;

  willDestroy() {
    super.willDestroy(...arguments);
    if (this.#subscribed) {
      this.state.unsubscribe();
    }
  }

  // Uploads report back on the message bus; listen from the first tab on,
  // since each tab change replaces the tab's component.
  subscribe() {
    if (!this.#subscribed) {
      this.#subscribed = true;
      this.state.subscribe();
    }
  }
}
