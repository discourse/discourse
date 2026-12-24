import { set } from "@ember/object";
import { isPresent } from "@ember/utils";

// The review queue's loading and controller setup, shared by the /review
// route and the admin's Review › Queue tab.
export function loadReviewQueue(store, params) {
  if (params.sort_order === null) {
    if (params.status === "reviewed" || params.status === "all") {
      params.sort_order = "created_at";
    } else {
      params.sort_order = "score";
    }
  }

  return store.findAll("reviewable", params);
}

export function setupReviewQueue(controller, model, currentUser) {
  let meta = model.resultSetMeta;

  // "fast track" to update the current user's reviewable count before the message bus finds out.
  if (meta.reviewable_count !== undefined) {
    currentUser.set("reviewable_count", meta.reviewable_count);
  }
  if (meta.unseen_reviewable_count !== undefined) {
    currentUser.set("unseen_reviewable_count", meta.unseen_reviewable_count);
  }

  const matchedScoreType = isPresent(meta.score_type)
    ? ((meta.score_types || []).find(
        (st) => String(st.id) === String(meta.score_type)
      )?.id ?? meta.score_type)
    : null;

  controller.setProperties({
    reviewables: model,
    type: meta.type,
    filterType: meta.type,
    filterStatus: meta.status,
    filterTopic: meta.topic_id,
    filterCategoryId: meta.category_id,
    filterPriority: meta.priority,
    reviewableTypes: meta.reviewable_types,
    unknownReviewableTypes: meta.unknown_reviewable_types_and_sources,
    scoreTypes: meta.score_types,
    filterScoreType: matchedScoreType,
    filterUsername: meta.username,
    filterReviewedBy: meta.reviewed_by,
    filterClaimedBy: meta.claimed_by,
    filterFlaggedBy: meta.flagged_by,
    filterFromDate: isPresent(meta.from_date) ? moment(meta.from_date) : null,
    filterToDate: isPresent(meta.to_date) ? moment(meta.to_date) : null,
    filterSortOrder: meta.sort_order,
    sort_order: meta.sort_order,
    additionalFilters: meta.additional_filters || {},
  });

  controller.reviewables.content.forEach((reviewable) =>
    set(reviewable, "last_performing_username", null)
  );
}
