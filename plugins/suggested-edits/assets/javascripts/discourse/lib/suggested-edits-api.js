import { ajax } from "discourse/lib/ajax";

export const SUGGEST_EDIT_ACTION = "suggestEdit";

const BASE = "/suggested-edits/suggestions";

export function createSuggestedEdit({ postId, raw, originalText, reason }) {
  return ajax(BASE, {
    type: "POST",
    data: { post_id: postId, raw, original_text: originalText, reason },
  });
}

export function updateSuggestedEdit(id, { raw, originalText, reason }) {
  return ajax(`${BASE}/${id}`, {
    type: "PUT",
    data: { raw, original_text: originalText, reason },
  });
}

export function deleteSuggestedEdit(id) {
  return ajax(`${BASE}/${id}`, {
    type: "DELETE",
  });
}

export function fetchSuggestedEdits(postId, { afterId } = {}) {
  return ajax(BASE, {
    data: { post_id: postId, after_id: afterId },
  });
}

export function fetchSuggestedEdit(
  id,
  { includeRenderedPreview = false, timeout } = {}
) {
  if (includeRenderedPreview) {
    // A timed-out request is left unsent, which only rejects with
    // `ignoreUnsent` off.
    return ajax(`${BASE}/${id}`, {
      data: { include_rendered_preview: true },
      ignoreUnsent: false,
      timeout,
    });
  }

  return ajax(`${BASE}/${id}`);
}

export function applySuggestedEdit(
  id,
  acceptedChangeIds,
  changeOverrides = {}
) {
  const data = { accepted_change_ids: acceptedChangeIds };
  if (Object.keys(changeOverrides).length > 0) {
    data.change_overrides = changeOverrides;
  }
  return ajax(`${BASE}/${id}/apply`, {
    type: "PUT",
    data,
  });
}

export function dismissSuggestedEdit(id) {
  return ajax(`${BASE}/${id}/dismiss`, {
    type: "PUT",
  });
}
