import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { Input } from "@ember/component";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import AdminWatchedWord from "discourse/admin/components/admin-watched-word";
import WatchedWordTestingModal from "discourse/admin/components/modal/watched-word-testing";
import WatchedWordForm from "discourse/admin/components/watched-word-form";
import WatchedWordUploader from "discourse/admin/components/watched-word-uploader";
import { ajax } from "discourse/lib/ajax";
import downloadBlob from "discourse/lib/download-blob";
import { attachmentDownloadStrategy } from "discourse/lib/download-strategy";
import DButton from "discourse/ui-kit/d-button";
import DPageHeaderActions from "discourse/ui-kit/d-page-header-actions";
import dBasePath from "discourse/ui-kit/helpers/d-base-path";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

// The words of one watched word action (`@actionKey`): download, upload, test,
// clear, add and remove. `@state` is a WatchedWordsState; `@downloadUrl`
// replaces today's download link, which misses a subfolder.
export default class AdminWatchedWordsAction extends Component {
  @service dialog;
  @service modal;
  @service siteSettings;

  get downloadLink() {
    return (
      this.args.downloadUrl ??
      `/admin/customize/watched_words/action/${this.args.actionKey}/download`
    );
  }

  get showWordsList() {
    return this.args.state.showWords || this.args.state.filter;
  }

  get currentAction() {
    return this.args.state.allWatchedWords.find(
      (item) => item.nameKey === this.args.actionKey
    );
  }

  get currentActionFiltered() {
    return this.args.state.filteredWatchedWords.find(
      (item) => item.nameKey === this.args.actionKey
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
      `admin.watched_words.action_descriptions.${this.args.actionKey}`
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
      for (const otherAction of this.args.state.filteredWatchedWords) {
        if (otherAction.nameKey === this.args.actionKey) {
          continue;
        }

        const matchIndex = otherAction.words.findIndex((w) => w.id === arg.id);
        if (matchIndex !== -1) {
          otherAction.words.splice(matchIndex, 1);
          break;
        }
      }

      this.args.state.updateFilteredContent();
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

    this.args.state.updateFilteredContent();
  }

  @action
  async uploadComplete() {
    return this.args.state.updateAllWords();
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
    {{#if this.regexpErrors.length}}
      <div class="alert alert-error">
        <strong>{{i18n "admin.watched_words.invalid_regex_multiple"}}</strong>
        <ul class="watched-word-regex-errors">
          {{#each this.regexpErrors as |error|}}
            <li>
              <strong>{{error.word}}</strong>:
              {{error.error}}
            </li>
          {{/each}}
        </ul>
      </div>
    {{/if}}

    <DPageHeaderActions @hasMore={{true}}>
      <:default as |actions|>
        <actions.Default
          class="watched-word-test"
          @action={{this.test}}
          @label="admin.watched_words.test.button_label"
        />
        <actions.Wrapped as |wrapped|>
          <WatchedWordUploader
            @actionKey={{@actionKey}}
            @buttonClass={{dConcatClass
              "d-page-action-button btn-small"
              wrapped.buttonClass
            }}
            @done={{this.uploadComplete}}
          />
        </actions.Wrapped>
      </:default>
      <:more as |actions|>
        <actions.Default
          class="download-link"
          @action={{this.downloadAction}}
          @href={{this.downloadLink}}
          @label="admin.watched_words.download"
        />
        <actions.Danger
          class="clear-all"
          @action={{this.clearAll}}
          @label="admin.watched_words.clear_all"
        />
      </:more>
      <:inPlace>
        <div class="watched-word-controls">
          <DButton
            class="btn-default download-link"
            @action={{this.downloadAction}}
            @href={{this.downloadLink}}
            @icon="download"
            @label="admin.watched_words.download"
          />

          <WatchedWordUploader
            @actionKey={{@actionKey}}
            @done={{this.uploadComplete}}
          />

          <DButton
            class="btn-default watched-word-test"
            @action={{this.test}}
            @icon="far-eye"
            @label="admin.watched_words.test.button_label"
          />

          <DButton
            class="btn-danger clear-all"
            @action={{this.clearAll}}
            @icon="trash-can"
            @label="admin.watched_words.clear_all"
          />
        </div>
      </:inPlace>
    </DPageHeaderActions>

    <p class="about">{{this.actionDescription}}</p>

    {{#if this.siteSettings.watched_words_regular_expressions}}
      <p>
        {{trustHTML
          (i18n "admin.watched_words.regex_warning" basePath=(dBasePath))
        }}
      </p>
    {{/if}}

    <WatchedWordForm
      @action={{this.recordAdded}}
      @actionKey={{@actionKey}}
      @existingWords={{this.currentAction.words}}
    />

    {{#if this.currentActionFiltered.words}}
      <label class="show-words-checkbox">
        <Input @checked={{@state.showWords}} @type="checkbox" />
        {{i18n
          "admin.watched_words.show_words"
          count=this.currentActionFiltered.words.length
        }}
      </label>
    {{/if}}

    {{#if this.showWordsList}}
      <div class="watched-words-list watched-words-{{@actionKey}}">
        {{#each this.currentActionFiltered.words as |word|}}
          <div class="watched-word-box">
            <AdminWatchedWord
              @action={{this.recordRemoved}}
              @actionKey={{@actionKey}}
              @word={{word}}
            />
          </div>
        {{/each}}
      </div>
    {{/if}}
  </template>
}
