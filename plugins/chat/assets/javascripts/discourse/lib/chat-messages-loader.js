import { tracked } from "@glimmer/tracking";
import { setOwner } from "@ember/owner";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import {
  DEFAULT_MESSAGE_PAGE_SIZE,
  FUTURE,
  PAST,
} from "discourse/plugins/chat/discourse/lib/chat-constants";
import ChatChannel from "discourse/plugins/chat/discourse/models/chat-channel";

export default class ChatMessagesLoader {
  @service chatApi;

  @tracked loading = false;
  @tracked canLoadMorePast = false;
  @tracked canLoadMoreFuture = false;
  @tracked fetchedOnce = false;

  // Edges of what the server has returned, kept apart from the rendered list
  // because it also holds messages that never came from a page.
  #oldestFetchedMessageId = null;
  #newestFetchedMessageId = null;

  #newestLiveMessageId = null;
  #activeRequest = null;
  #requestId = 0;

  constructor(owner, model) {
    setOwner(this, owner);
    this.model = model;
  }

  get loadedPast() {
    return this.canLoadMorePast === false && this.fetchedOnce;
  }

  /**
   * Records a message received live while newer history is still unloaded, so
   * a page that reaches the end of the stream without it is followed by one more.
   *
   * @param {ChatMessage} message
   */
  trackLiveMessage(message) {
    if (!this.canLoadMoreFuture || message.staged) {
      return;
    }

    if (message.id > (this.#newestLiveMessageId ?? 0)) {
      this.#newestLiveMessageId = message.id;
    }
  }

  /**
   * Moves a fetched edge off a message that is about to leave the list. The
   * server ignores a deleted message as a cursor for most users, so paging from
   * it would restart at an end of the stream.
   *
   * @param {ChatMessage} message - Still in the list when this is called
   */
  releaseMessage(message) {
    const shown = this.model.messagesManager.messages.filter(
      (item) => !item.staged
    );
    const index = shown.indexOf(message);
    if (index === -1) {
      return;
    }

    if (message.id === this.#oldestFetchedMessageId) {
      this.#oldestFetchedMessageId = shown[index + 1]?.id ?? message.id;
    }

    if (message.id === this.#newestFetchedMessageId) {
      this.#newestFetchedMessageId = shown[index - 1]?.id ?? message.id;
    }
  }

  async loadMore({ direction } = {}) {
    if (direction === FUTURE && this.canLoadMoreFuture === false) {
      return;
    }

    if (direction === PAST && this.canLoadMorePast === false) {
      return;
    }

    const requestId = ++this.#requestId;
    let result;
    try {
      this.loading = true;
      result = await this.#fetchPage(direction, requestId);
      if (this.#isStaleRequest(requestId) || !result) {
        return;
      }

      if (direction === FUTURE) {
        result = await this.#catchUpWithLiveMessages(result, requestId);
        if (this.#isStaleRequest(requestId)) {
          return;
        }
      }
    } catch (error) {
      if (this.#isStaleRequest(requestId)) {
        return;
      }
      popupAjaxError(error);
    } finally {
      if (!this.#isStaleRequest(requestId)) {
        this.loading = false;
      }
    }

    return result;
  }

  async load(args = {}) {
    const requestId = ++this.#requestId;
    this.canLoadMorePast = true;
    this.canLoadMoreFuture = true;
    this.fetchedOnce = false;
    this.loading = true;
    this.#oldestFetchedMessageId = null;
    this.#newestFetchedMessageId = null;

    args.page_size ??= DEFAULT_MESSAGE_PAGE_SIZE;

    args = this.#cleanArgs(args);

    let result;
    try {
      result = await this.#performRequest(args);
      if (this.#isStaleRequest(requestId)) {
        return;
      }
      this.canLoadMoreFuture = result.meta.can_load_more_future;
      this.canLoadMorePast = result.meta.can_load_more_past;
      this.#extendFetchedWindow(result.messages);
      this.fetchedOnce = true;
      result = await this.#catchUpWithLiveMessages(result, requestId);
      if (this.#isStaleRequest(requestId)) {
        return;
      }
    } catch (error) {
      if (this.#isStaleRequest(requestId)) {
        return;
      }
      popupAjaxError(error);
    } finally {
      if (!this.#isStaleRequest(requestId)) {
        this.loading = false;
      }
    }

    return result;
  }

  cancel() {
    this.#requestId += 1;
    const request = this.#activeRequest;
    this.#activeRequest = null;
    this.loading = false;
    request?.abort?.();
  }

  #apiFunction(args = {}) {
    if (this.model instanceof ChatChannel) {
      return this.chatApi.channelMessages(this.model.id, args);
    } else {
      return this.chatApi.channelThreadMessages(
        this.model.channel.id,
        this.model.id,
        args
      );
    }
  }

  #cleanArgs(args) {
    return Object.keys(args)
      .filter((k) => args[k] != null)
      .reduce((a, k) => ({ ...a, [k]: args[k] }), {});
  }

  async #fetchPage(direction, requestId) {
    const result = await this.#performRequest(
      this.#cleanArgs({
        direction,
        page_size: DEFAULT_MESSAGE_PAGE_SIZE,
        target_message_id:
          direction === PAST
            ? this.#oldestFetchedMessageId
            : this.#newestFetchedMessageId,
      })
    );

    if (this.#isStaleRequest(requestId)) {
      return;
    }

    // A page only tells us about its own direction; the server leaves the
    // other flag null.
    if (direction === FUTURE) {
      this.canLoadMoreFuture = result.meta.can_load_more_future;
    } else if (direction === PAST) {
      this.canLoadMorePast = result.meta.can_load_more_past;
    }

    this.#extendFetchedWindow(result.messages, direction);
    return result;
  }

  // A message can be posted after the server built the last page but reach us
  // before it, while it is held back as pending. One more page picks it up; only
  // one, since a message deleted meanwhile will never arrive.
  async #catchUpWithLiveMessages(result, requestId) {
    if (
      this.canLoadMoreFuture ||
      !(this.#newestLiveMessageId > (this.#newestFetchedMessageId ?? 0))
    ) {
      return result;
    }

    let next;
    try {
      next = await this.#fetchPage(FUTURE, requestId);
    } catch (error) {
      if (this.#isStaleRequest(requestId)) {
        return;
      }
      // keep it reachable once the connection recovers
      this.canLoadMoreFuture = true;
      throw error;
    }

    if (this.#isStaleRequest(requestId) || !next) {
      return;
    }

    this.#newestLiveMessageId = null;

    return { ...result, messages: [...result.messages, ...next.messages] };
  }

  // Pages arrive oldest-first in both directions.
  #extendFetchedWindow(messages = [], direction) {
    if (!messages.length) {
      return;
    }

    if (direction !== FUTURE) {
      this.#oldestFetchedMessageId = messages[0].id;
    }

    if (direction !== PAST) {
      this.#newestFetchedMessageId = messages.at(-1).id;
    }
  }

  #isStaleRequest(requestId) {
    return this.#requestId !== requestId;
  }

  async #performRequest(args) {
    const request = this.#apiFunction(args);
    this.#activeRequest = request;

    try {
      return await request;
    } finally {
      if (this.#activeRequest === request) {
        this.#activeRequest = null;
      }
    }
  }
}
