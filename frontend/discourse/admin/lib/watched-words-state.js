import { tracked } from "@glimmer/tracking";
import EmberObject from "@ember/object";
import { setOwner } from "@ember/owner";
import { trackedArray } from "@ember/reactive/collections";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import WatchedWord from "discourse/admin/models/watched-word";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import { bind } from "discourse/lib/decorators";
import { INPUT_DELAY } from "discourse/lib/environment";
import { autoTrackedArray } from "discourse/lib/tracked-tools";

const MESSAGE_BUS_UPLOAD_PATH = "/watched_words/upload";

// Watched words for all actions, the search filter and the words shown for
// it, for the Moderation › Watched words tabs (one instance, held by the
// admin-watched-words service).
export default class WatchedWordsState {
  @service messageBus;

  @tracked showWords = false;

  @autoTrackedArray allWatchedWords = [];
  @autoTrackedArray filteredWatchedWords = [];

  #subscribed = false;

  @tracked _filter = null;

  constructor(owner) {
    setOwner(this, owner);
  }

  /** @type {string | null} */
  get filter() {
    return this._filter;
  }

  set filter(value) {
    this._filter = value;
    this.filterContent();
  }

  setWords(words) {
    this.allWatchedWords = words;
    this.filteredWatchedWords = words;
    if (this.filter) {
      this.filterContent();
    }
  }

  filterContent() {
    discourseDebounce(this, this.updateFilteredContent, INPUT_DELAY);
  }

  // Uploads report back on the message bus; listen from the first tab on.
  @bind
  subscribe() {
    if (!this.#subscribed) {
      this.#subscribed = true;
      this.messageBus.subscribe(MESSAGE_BUS_UPLOAD_PATH, this._onUploadMessage);
    }
  }

  @bind
  unsubscribe() {
    this.messageBus.unsubscribe(MESSAGE_BUS_UPLOAD_PATH, this._onUploadMessage);
  }

  @bind
  async updateAllWords() {
    this.allWatchedWords = await WatchedWord.findAll();
    this.filterContent();
  }

  @bind
  updateFilteredContent() {
    if (isEmpty(this.allWatchedWords)) {
      return;
    }

    if (!this.filter) {
      this.filteredWatchedWords = this.allWatchedWords;
      return;
    }

    const filter = this.filter.toLowerCase();

    this.filteredWatchedWords = this.allWatchedWords.map((wordsForAction) =>
      EmberObject.create({
        nameKey: wordsForAction.nameKey,
        name: wordsForAction.name,
        words: trackedArray(
          wordsForAction.words.filter((wordRecord) =>
            wordRecord.word.includes(filter)
          )
        ),
      })
    );
  }

  @bind
  async _onUploadMessage(message) {
    if (message.words_updated > 0) {
      await this.updateAllWords();
    }

    if (message.errors?.length) {
      popupAjaxError(message.errors[0]);
    }
  }
}
