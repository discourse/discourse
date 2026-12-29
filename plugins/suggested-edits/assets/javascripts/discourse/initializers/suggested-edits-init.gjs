import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";
import SuggestEditButton from "discourse/plugins/suggested-edits/discourse/components/suggest-edit-button";
import buildRichEditorExtension from "discourse/plugins/suggested-edits/discourse/lib/rich-editor-extension";
import { SUGGEST_EDIT_ACTION } from "discourse/plugins/suggested-edits/discourse/lib/suggested-edits-api";

function initializePlugin(api) {
  const siteSettings = api.container.lookup("service:site-settings");
  const currentUser = api.getCurrentUser();

  if (currentUser?.admin) {
    api.setAdminPluginIcon("suggested-edits", "suggested-edits");
  }

  if (!siteSettings.suggested_edits_enabled || !currentUser) {
    return;
  }

  api.registerValueTransformer(
    "post-menu-buttons",
    ({ value: dag, context: { post, firstButtonKey } }) => {
      if (post.can_suggest_edit) {
        dag.add("suggest-edit", SuggestEditButton, {
          before: firstButtonKey,
        });
      }
    }
  );

  api.addTrackedTopicProperties(
    "pending_suggested_edit_count",
    "own_pending_suggested_edit_id"
  );

  if (currentUser.can_review_suggested_edits) {
    api.addSearchSuggestion("with:suggested-edits");
  }

  api.registerRichEditorExtension(
    buildRichEditorExtension(({ topicId }) => {
      const model = api.container.lookup("service:composer").model;
      // Other rich editors, such as the one in chat, can be open as well.
      return model?.action === SUGGEST_EDIT_ACTION &&
        model.topic?.id === topicId
        ? { originalRaw: model.metaData.originalRaw, raw: model.reply }
        : null;
    })
  );

  api.customizeComposerText({
    actionTitle(model) {
      if (model.action === SUGGEST_EDIT_ACTION) {
        return i18n("discourse_suggested_edits.composer.action_title");
      }
    },
    saveLabel(model) {
      if (model.action === SUGGEST_EDIT_ACTION) {
        return "discourse_suggested_edits.composer.save_label";
      }
    },
  });

  api.modifyClass("controller:topic", {
    pluginId: "suggested-edits",

    subscribe() {
      this._super();

      if (!this.model?.id) {
        return;
      }

      this._suggestedEditsMessageHandler = (data, _, messageId) => {
        // Subscribing again must not replay messages that were already handled.
        this.model.set("suggested_edits_message_bus_last_id", messageId);

        if (data.type === "suggested_edits_changed") {
          this.model.set("pending_suggested_edit_count", data.pending_count);
        }

        if (
          data.type === "suggested_edit_resolved" &&
          data.suggestion_id === this.model.own_pending_suggested_edit_id
        ) {
          this.model.set("own_pending_suggested_edit_id", null);
        }
      };

      this.messageBus.subscribe(
        `/suggested-edits/topic/${this.model.id}`,
        this._suggestedEditsMessageHandler,
        this.model.suggested_edits_message_bus_last_id
      );
    },

    unsubscribe() {
      this.messageBus.unsubscribe(
        "/suggested-edits/topic/*",
        this._suggestedEditsMessageHandler
      );
      this._super();
    },
  });
}

export default {
  name: "suggested-edits",
  initialize() {
    withPluginApi(initializePlugin);
  },
};
