/* eslint-disable ember/no-observers */
import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import EmberObject, { action } from "@ember/object";
import { trackedArray } from "@ember/reactive/collections";
import { service } from "discourse/lib/service";
import { isEmpty } from "@ember/utils";
import { observes } from "@ember-decorators/object";
import AdminWatchedWordsActionNav from "discourse/admin/components/admin-watched-words-action-nav";
import WatchedWord from "discourse/admin/models/watched-word";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import { bind } from "discourse/lib/decorators";
import { INPUT_DELAY } from "discourse/lib/environment";
import { autoTrackedArray } from "discourse/lib/tracked-tools";
import CapabilitiesService from "discourse/services/capabilities";
import MessageBusService from "discourse/services/message-bus";
import MenuService from "discourse/float-kit/services/menu";

const MESSAGE_BUS_UPLOAD_PATH = "/watched_words/upload";

export default class AdminWatchedWordsController extends Controller {
  @service(() => CapabilitiesService) capabilities;
  @service(() => MessageBusService) messageBus;
  @service(() => MenuService) menu;

  /** @type {string | null} */
  @tracked filter = null;

  /** @type {HTMLElement | null} */
  menuTrigger = null;

  @autoTrackedArray allWatchedWords;

  @autoTrackedArray filteredWatchedWords;

  showWords = false;

  get showMenuToggle() {
    return !this.capabilities.viewport.sm;
  }

  @observes("allWatchedWords", "filter")
  filterContent() {
    discourseDebounce(this, this.updateFilteredContent, INPUT_DELAY);
  }

  @bind
  subscribe() {
    this.messageBus.subscribe(MESSAGE_BUS_UPLOAD_PATH, this._onUploadMessage);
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
    const filteredWatchedWords = [];

    this.allWatchedWords.forEach((wordsForAction) => {
      const wordRecords = wordsForAction.words.filter((wordRecord) => {
        return wordRecord.word.includes(filter);
      });

      filteredWatchedWords.push(
        EmberObject.create({
          nameKey: wordsForAction.nameKey,
          name: wordsForAction.name,
          words: trackedArray(wordRecords),
        })
      );
    });

    this.filteredWatchedWords = filteredWatchedWords;
  }

  @action
  clearFilter() {
    this.filter = "";
  }

  @action
  registerMenuTrigger(element) {
    this.menuTrigger = element;
  }

  @action
  toggleMenu() {
    this.menu.show(this.menuTrigger, {
      identifier: "admin-watched-words-action-nav",
      component: AdminWatchedWordsActionNav,
      modalForMobile: true,
      data: {
        items: this.filteredWatchedWords,
      },
    });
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
