import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { setOwner } from "@ember/owner";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import { isBlank } from "@ember/utils";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import { CHAT_INPUT_DELAY } from "discourse/plugins/chat/discourse/lib/chat-constants";

export default class ChatChannelFilterState {
  @service capabilities;
  @service loadingSlider;

  @tracked query = "";
  @tracked results = null;
  @tracked index = 0;
  @tracked term = null;

  #debouncedSearch;
  #request;

  constructor(owner, channel) {
    setOwner(this, owner);
    this.channel = channel;
  }

  get position() {
    return this.index + 1;
  }

  get currentResult() {
    return this.results?.[this.index];
  }

  get hasNoResults() {
    return this.results?.length === 0;
  }

  @action
  highlightTermFor(message) {
    return this.results?.some((result) => result.id === message.id)
      ? this.term
      : null;
  }

  search(query) {
    this.query = query;

    if (isBlank(query)) {
      this.clear();
      return;
    }

    this.#debouncedSearch = discourseDebounce(
      this,
      this.#performSearch,
      query,
      // given we have to blur on iOS, we give more time to the user
      // to avoid bluring in the middle of a query
      this.capabilities.isIOS ? CHAT_INPUT_DELAY * 2 : CHAT_INPUT_DELAY
    );
  }

  @action
  clear() {
    cancel(this.#debouncedSearch);
    this.#request?.abort?.();
    this.query = "";
    this.results = null;
    this.index = 0;
    this.term = null;
  }

  @action
  previous() {
    this.index = (this.index + 1) % this.results.length;
  }

  @action
  next() {
    this.index = (this.index - 1 + this.results.length) % this.results.length;
  }

  async #performSearch(query) {
    this.#request?.abort?.();

    try {
      this.loadingSlider.transitionStarted();
      this.#request = ajax("/chat/api/search", {
        data: {
          query,
          channel_id: this.channel.id,
          exclude_threads: true,
          sort: "latest",
        },
      });

      const response = await this.#request;
      this.index = 0;
      this.term = query;
      this.results = response.messages;
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loadingSlider.transitionEnded();
    }
  }
}
