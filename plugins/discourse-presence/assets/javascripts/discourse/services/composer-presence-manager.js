import { cancel, debounce } from "@ember/runloop";
import Service, { service } from "@ember/service";
import { isTesting } from "discourse/lib/environment";

const KEEP_ALIVE = 10 * 1000; // 10 seconds

class ComposerPresenceTracker {
  #currentUser;
  #presence;
  #channel;
  #autoLeaveTimer;

  constructor(currentUser, presence) {
    this.#currentUser = currentUser;
    this.#presence = presence;
  }

  notifyState(name, replying = true, keepAlive = KEEP_ALIVE) {
    if (
      !replying ||
      !this.#currentUser ||
      this.#currentUser.user_option.hide_presence
    ) {
      this.leave();
      return;
    }

    if (this.#channel?.name !== name) {
      this.leave();

      this.#channel = this.#presence.getChannel(name);
      this.#channel.enter();
    }

    if (!isTesting()) {
      this.#autoLeaveTimer = debounce(this, this.leave, keepAlive);
    }
  }

  leave() {
    if (this.#autoLeaveTimer) {
      cancel(this.#autoLeaveTimer);
      this.#autoLeaveTimer = null;
    }

    this.#channel?.leave();
    this.#channel = null;
  }
}

export default class ComposerPresenceManager extends Service {
  @service currentUser;
  @service presence;

  #tracker;

  createTracker() {
    return new ComposerPresenceTracker(this.currentUser, this.presence);
  }

  notifyState(...args) {
    (this.#tracker ??= this.createTracker()).notifyState(...args);
  }

  leave() {
    this.#tracker?.leave();
  }
}
