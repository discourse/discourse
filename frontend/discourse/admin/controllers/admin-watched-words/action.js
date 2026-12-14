import { cached, tracked } from "@glimmer/tracking";
import Controller, { inject as controller } from "@ember/controller";
import { action, computed } from "@ember/object";
import { dependentKeyCompat } from "@ember/object/compat";
import { schedule } from "@ember/runloop";
import { service } from "discourse/lib/service";
import { ajax } from "discourse/lib/ajax";
import downloadBlob from "discourse/lib/download-blob";
import { attachmentDownloadStrategy } from "discourse/lib/download-strategy";
import { i18n } from "discourse-i18n";
import DialogService from "discourse/dialog-holder/services/dialog";
import ModalService from "discourse/services/modal";

export default class AdminWatchedWordsActionController extends Controller {
  @service(() => DialogService) dialog;
  @service(() => ModalService) modal;
  @controller adminWatchedWords;

  /** @type {string | null} */
  @tracked actionNameKey = null;

  @dependentKeyCompat
  get downloadLink() {
    return `/admin/customize/watched_words/action/${this.actionNameKey}/download`;
  }

  @computed("adminWatchedWords.showWords", "adminWatchedWords.filter")
  get showWordsList() {
    return this.adminWatchedWords?.showWords || this.adminWatchedWords?.filter;
  }

  get currentAction() {
    return this.adminWatchedWords.allWatchedWords.find(
      (item) => item.nameKey === this.actionNameKey
    );
  }

  get currentActionFiltered() {
    return this.adminWatchedWords.filteredWatchedWords.find(
      (item) => item.nameKey === this.actionNameKey
    );
  }

  @cached
  get regexpErrors() {
    const errors = [];
    const seen = new Set();

    if (!this.currentAction?.words) {
      return errors;
    }

    for (const { regexp, word, id } of this.currentAction.words) {
      if (!regexp) {
        continue;
      }

      try {
        // eslint-disable-next-line no-new
        new RegExp(regexp, "u");
      } catch (e) {
        const key = `${id}:${word}:${e.message}`;
        if (!seen.has(key)) {
          seen.add(key);
          const parts = e.message.split(": ");
          const cleanError = parts[parts.length - 1];
          errors.push({ word, error: cleanError });
        }
      }
    }

    return errors;
  }

  get actionDescription() {
    return i18n(
      `admin.watched_words.action_descriptions.${this.actionNameKey}`
    );
  }

  get downloadAction() {
    return attachmentDownloadStrategy() === "native"
      ? undefined
      : this.download;
  }

  @action
  recordAdded(arg) {
    const currentAction = this.currentAction;
    if (!currentAction) {
      return;
    }

    currentAction.words.unshift(arg);
    schedule("afterRender", () => {
      // remove from other actions lists
      for (const otherAction of this.adminWatchedWords.filteredWatchedWords) {
        if (otherAction.nameKey === this.actionNameKey) {
          continue;
        }

        const matchIndex = otherAction.words.findIndex((w) => w.id === arg.id);
        if (matchIndex !== -1) {
          otherAction.words.splice(matchIndex, 1);
          break;
        }
      }

      this.adminWatchedWords.updateFilteredContent();
    });
  }

  @action
  recordRemoved(arg) {
    if (this.currentAction) {
      const matchIndex = this.currentAction.words.findIndex(
        (w) => w.id === arg.id
      );
      if (matchIndex !== -1) {
        this.currentAction.words.splice(matchIndex, 1);
      }
    }

    this.adminWatchedWords.updateFilteredContent();
  }

  @action
  async uploadComplete() {
    return this.adminWatchedWords.updateAllWords();
  }

  @action
  async download() {
    try {
      await downloadBlob(this.downloadLink);
    } catch {
      this.dialog.alert(i18n("generic_error"));
    }
  }

  @action
  async test() {
    await this.adminWatchedWords.updateAllWords();
    this.modal.show(
      () => import("discourse/admin/components/modal/watched-word-testing"),
      {
        model: { watchedWord: this.currentAction },
      }
    );
  }

  @action
  clearAll() {
    const actionKey = this.actionNameKey;
    this.dialog.yesNoConfirm({
      message: i18n("admin.watched_words.clear_all_confirm", {
        action: i18n(`admin.watched_words.actions.${actionKey}`),
      }),
      didConfirm: async () => {
        await ajax(`/admin/customize/watched_words/action/${actionKey}.json`, {
          type: "DELETE",
        });

        const currentAction = this.currentAction;
        if (currentAction) {
          currentAction.words.length = 0;
          this.adminWatchedWords.updateFilteredContent();
        }
      },
    });
  }
}
