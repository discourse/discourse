import { cached, tracked } from "@glimmer/tracking";
import { trackedArray, trackedObject } from "@ember/reactive/collections";
import Service from "discourse/lib/service";
import { isSkinTonableEmoji, normalizeEmoji } from "pretty-text/emoji";
import { ajax } from "discourse/lib/ajax";
import KeyValueStore from "discourse/lib/key-value-store";

export const SKIN_TONE_STORE_KEY = "emojiSelectedDiversity";
export const STORE_NAMESPACE = "discourse_emoji_reaction_";
export const USER_EMOJIS_STORE_KEY = "emojiUsage";
export const MAX_DISPLAYED_EMOJIS = 20;
export const MAX_TRACKED_EMOJIS = MAX_DISPLAYED_EMOJIS * 2;
export const DEFAULT_DIVERSITY = 1;

export default class EmojiStore extends Service {
  @tracked list;

  store = new KeyValueStore(STORE_NAMESPACE);

  contexts = trackedObject();

  #listPromise;

  @tracked _diversity;

  get diversity() {
    return this._diversity ?? this.store.getObject(SKIN_TONE_STORE_KEY) ?? 1;
  }

  set diversity(value) {
    this._diversity = value;
    this.store.setObject({ key: SKIN_TONE_STORE_KEY, value });
  }

  @cached
  get animatedEmojis() {
    return new Set(
      Object.values(this.list ?? {})
        .flat()
        .filter((emoji) => emoji.animated)
        .map((emoji) => emoji.name)
    );
  }

  loadList() {
    this.#listPromise ??= ajax("/emojis.json").then(
      (list) => (this.list = list),
      (error) => {
        this.#listPromise = null;
        throw error;
      }
    );
    return this.#listPromise;
  }

  // The list names each emoji once, under its main name; tones share it.
  isAnimated(code) {
    const name = normalizeEmoji(code.replace(/:t\d$/, ""));
    return this.animatedEmojis.has(name);
  }

  trackEmojiForContext(emoji, context) {
    const recentEmojis = this.#addEmojiToContext(emoji, context);
    this.contexts[context] = trackedArray(recentEmojis);
    this.#persistRecentEmojisForContext(recentEmojis, context);
    return recentEmojis;
  }

  favoritesForContext(context) {
    const data = this.#sortEmojisByFrequency(
      this.#recentEmojisForContext(context)
    )
      .slice(0, MAX_DISPLAYED_EMOJIS)
      .map((emoji) => {
        if (
          this.diversity === DEFAULT_DIVERSITY ||
          !isSkinTonableEmoji(emoji)
        ) {
          return emoji;
        }

        return `${emoji}:t${this.diversity}`;
      });

    return data;
  }

  reset() {
    Object.keys(this.contexts).forEach((context) => {
      this.resetContext(context);
    });
    this.diversity = DEFAULT_DIVERSITY;
  }

  resetContext(context) {
    this.contexts[context] = [];
    this.#persistRecentEmojisForContext([], context);
  }

  #recentEmojisForContext(context) {
    return (
      this.contexts[context] ??
      this.store.getObject(this.#emojisStorekeyForContext(context)) ??
      []
    );
  }

  #addEmojiToContext(emoji, context) {
    const recentEmojis = this.#recentEmojisForContext(context);
    recentEmojis.unshift(this.#normalizeEmojiCode(emoji));
    recentEmojis.length = Math.min(recentEmojis.length, MAX_TRACKED_EMOJIS);
    return recentEmojis;
  }

  #persistRecentEmojisForContext(recentEmojis, context) {
    const key = this.#emojisStorekeyForContext(context);
    this.store.setObject({ key, value: recentEmojis });
  }

  #normalizeEmojiCode(code) {
    return code.replace(/(^:)|(:$)/g, "");
  }

  #emojisStorekeyForContext(context) {
    return `${context}_${USER_EMOJIS_STORE_KEY}`;
  }

  #sortEmojisByFrequency(emojis = []) {
    const counters = emojis.reduce((obj, val) => {
      obj[val] = (obj[val] || 0) + 1;
      return obj;
    }, {});
    return Object.keys(counters).sort((a, b) => counters[b] - counters[a]);
  }
}
