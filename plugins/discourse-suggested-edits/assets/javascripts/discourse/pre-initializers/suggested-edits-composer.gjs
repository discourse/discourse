import DiscardDraftModal from "discourse/components/modal/discard-draft";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";
import {
  createSuggestedEdit,
  SUGGEST_EDIT_ACTION,
  updateSuggestedEdit,
} from "discourse/plugins/discourse-suggested-edits/discourse/lib/suggested-edits-api";

function isSuggestedEditAction(action) {
  return action === SUGGEST_EDIT_ACTION;
}

function isSuggestedEditModel(model) {
  return isSuggestedEditAction(model?.action);
}

// `anyDirty` can't be used, as it is always true for a composer with metadata.
function hasUnsavedChanges(model) {
  const { reason, originalReason } = model.metaData;
  return model.replyDirty || (reason || "") !== (originalReason || "");
}

export default {
  name: "discourse-suggested-edits-composer",

  // The composer service must be modified before any initializer can look it up.
  before: "inject-discourse-objects",

  initialize() {
    withPluginApi((api) => {
      api.modifyClass("service:composer", {
        pluginId: "discourse-suggested-edits",

        async open(opts = {}) {
          // `_super` is only set until the first await.
          const openComposer = this._super;

          // Suggestions have no draft to restore, and their composer model must
          // not be reused, as it has drafts disabled.
          if (
            isSuggestedEditModel(this.model) &&
            !opts.ignoreIfChanged &&
            !(await this._discardSuggestedEdit())
          ) {
            return;
          }

          await openComposer.call(this, opts);

          if (isSuggestedEditModel(this.model)) {
            this.model.setProperties({
              disableDrafts: true,
              draftStatus: null,
              draftConflictUser: null,
            });
          }
        },

        cancelComposer(opts) {
          if (isSuggestedEditModel(this.model)) {
            return this._discardSuggestedEdit();
          }
          return this._super(opts);
        },

        saveAndCloseComposer() {
          if (isSuggestedEditModel(this.model)) {
            return this._discardSuggestedEdit();
          }
          return this._super();
        },

        // Resolves to whether the suggestion was closed.
        async _discardSuggestedEdit() {
          if (
            hasUnsavedChanges(this.model) &&
            !(await this._confirmDiscardingSuggestedEdit())
          ) {
            return false;
          }

          this.skipAutoSave = true;
          this.close();
          this.skipAutoSave = false;
          this.appEvents.trigger("composer:cancelled");
          return true;
        },

        _confirmDiscardingSuggestedEdit() {
          return new Promise((resolve) => {
            this.modal.show(DiscardDraftModal, {
              model: {
                confirmMessageKey: "post.cancel_composer.confirm_edit",
                discardButtonKey: "post.cancel_composer.discard_edit",
                onDestroyDraft: () => resolve(true),
                onCancelDiscard: () => resolve(false),
              },
            });
          });
        },

        destroyDraft() {
          if (isSuggestedEditModel(this.model)) {
            return Promise.resolve();
          }
          return this._super();
        },

        _saveDraft(showToast = false) {
          if (isSuggestedEditModel(this.model)) {
            return Promise.resolve();
          }

          return this._super(showToast);
        },

        save(force, options = {}) {
          if (isSuggestedEditModel(this.model)) {
            return this._saveSuggestedEdit();
          }
          return this._super(force, options);
        },

        async _saveSuggestedEdit() {
          if (this.disableSubmit) {
            return;
          }

          const model = this.model;
          const meta = model.metaData || {};

          if (model.reply?.trim() === meta.originalRaw?.trim()) {
            this.toasts.error({
              data: {
                message: i18n("discourse_suggested_edits.composer.no_changes"),
              },
              duration: "short",
            });
            return;
          }

          this.disableSubmit = true;
          try {
            if (meta.existingSuggestionId) {
              await updateSuggestedEdit(meta.existingSuggestionId, {
                raw: model.reply,
                originalText: meta.originalRaw,
                reason: meta.reason,
              });
              this.toasts.success({
                data: {
                  message: i18n("discourse_suggested_edits.toast.updated"),
                },
                duration: "short",
              });
            } else {
              const result = await createSuggestedEdit({
                postId: meta.postId,
                raw: model.reply,
                originalText: meta.originalRaw,
                reason: meta.reason,
              });
              if (model.topic) {
                model.topic.set(
                  "own_pending_suggested_edit_id",
                  result.suggested_edit.id
                );
              }
              this.toasts.success({
                data: {
                  message: i18n("discourse_suggested_edits.toast.created"),
                },
                duration: "short",
              });
            }

            if (this.model === model) {
              this.close();
            }
          } catch (e) {
            popupAjaxError(e);
          } finally {
            this.disableSubmit = false;
          }
        },
      });
    });
  },
};
