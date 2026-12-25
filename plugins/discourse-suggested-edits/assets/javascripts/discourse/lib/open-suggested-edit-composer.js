import { ajax } from "discourse/lib/ajax";
import {
  fetchSuggestedEdit,
  SUGGEST_EDIT_ACTION,
} from "discourse/plugins/discourse-suggested-edits/discourse/lib/suggested-edits-api";
import { loadDiff } from "./diff-hunks.js";

function buildSuggestedEditDraftKey(postId) {
  // Suggested edits never persist drafts, so use a one-shot key per session.
  return `suggestEdit_${postId}_${Date.now()}`;
}

export async function openSuggestedEditComposer(composer, post) {
  const existingSuggestionId = post.topic?.own_pending_suggested_edit_id;
  const [postResult] = await Promise.all([
    ajax(`/posts/${post.id}.json`),
    loadDiff(),
  ]);
  const originalRaw = postResult.raw;

  const composerOptions = {
    action: SUGGEST_EDIT_ACTION,
    draftKey: buildSuggestedEditDraftKey(post.id),
    draftSequence: 0,
    post,
    topic: post.topic,
    reply: originalRaw,
    warningsDisabled: true,
    metaData: {
      postId: post.id,
      originalRaw,
    },
  };

  if (existingSuggestionId) {
    const result = await fetchSuggestedEdit(existingSuggestionId);
    const suggestion = result.suggested_edit;

    if (suggestion.status === "pending") {
      composerOptions.reply = suggestion.raw_suggestion;
      composerOptions.metaData.existingSuggestionId = suggestion.id;
      composerOptions.metaData.reason = suggestion.reason;
    } else {
      post.topic.set("own_pending_suggested_edit_id", null);
    }
  }

  composerOptions.originalText = composerOptions.reply;
  composerOptions.metaData.originalReason = composerOptions.metaData.reason;

  await composer.open(composerOptions);
}
