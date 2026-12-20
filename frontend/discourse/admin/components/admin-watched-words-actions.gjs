import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import WatchedWordTestingModal from "discourse/admin/components/modal/watched-word-testing";
import WatchedWordUploader from "discourse/admin/components/watched-word-uploader";
import { ajax } from "discourse/lib/ajax";
import downloadBlob from "discourse/lib/download-blob";
import { attachmentDownloadStrategy } from "discourse/lib/download-strategy";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// A watched word action's page actions: download, upload, test and clear
// its words. `@actions` are DPageSubheader's, `@state` a WatchedWordsState.
export default class AdminWatchedWordsActions extends Component {
  @service dialog;
  @service modal;

  get downloadLink() {
    return `/admin/customize/watched_words/action/${this.args.actionKey}/download`;
  }

  get downloadAction() {
    return attachmentDownloadStrategy() === "native"
      ? undefined
      : this.download;
  }

  get currentAction() {
    return this.args.state.allWatchedWords.find(
      (item) => item.nameKey === this.args.actionKey
    );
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
  async uploadComplete() {
    return this.args.state.updateAllWords();
  }

  @action
  async test() {
    await this.args.state.updateAllWords();
    this.modal.show(WatchedWordTestingModal, {
      model: { watchedWord: this.currentAction },
    });
  }

  @action
  clearAll() {
    const actionKey = this.args.actionKey;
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
          this.args.state.updateFilteredContent();
        }
      },
    });
  }

  <template>
    <@actions.Wrapped as |wrapped|>
      <DButton
        class="btn-default btn-small d-page-action-button download-link
          {{wrapped.buttonClass}}"
        @action={{this.downloadAction}}
        @href={{this.downloadLink}}
        @label="admin.watched_words.download"
      />
    </@actions.Wrapped>
    <@actions.Wrapped as |wrapped|>
      <WatchedWordUploader
        @actionKey={{@actionKey}}
        @buttonClass={{wrapped.buttonClass}}
        @done={{this.uploadComplete}}
      />
    </@actions.Wrapped>
    <@actions.Default
      class="watched-word-test"
      @action={{this.test}}
      @label="admin.watched_words.test.button_label"
    />
    <@actions.Danger
      class="clear-all"
      @action={{this.clearAll}}
      @label="admin.watched_words.clear_all"
    />
  </template>
}
