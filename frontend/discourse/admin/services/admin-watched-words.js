import { getOwner } from "@ember/owner";
import Service from "@ember/service";
import WatchedWordsState from "discourse/admin/lib/watched-words-state";

// One watched words state for all the Moderation › Watched words tabs, so
// "Show words" and the loaded words hold while switching tabs.
export default class AdminWatchedWords extends Service {
  state = new WatchedWordsState(getOwner(this));

  willDestroy() {
    super.willDestroy(...arguments);
    this.state.unsubscribe();
  }
}
