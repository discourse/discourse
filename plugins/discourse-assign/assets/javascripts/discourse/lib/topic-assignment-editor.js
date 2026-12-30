import { i18n } from "discourse-i18n";
import { Assignment } from "../models/assignment.js";

export function useTopicMultiAssignments(siteSettings, topic) {
  return (
    siteSettings.assign_allow_multiple_topic_assignees ||
    topic?.topic_assignments?.length > 1
  );
}

export function topicAssignmentTitle(topic) {
  return i18n(
    topic.assigned_to_user ||
      topic.assigned_to_group ||
      topic.topic_assignments?.length ||
      Object.keys(topic.indirectly_assigned_to ?? {}).length
      ? "edit_assignments_modal.title"
      : "discourse_assign.assign_modal.title"
  );
}

export function singleAssigneeAssignments(topic) {
  if (typeof topic.assignments === "function") {
    return topic.assignments();
  }

  return [
    Assignment.fromTopic(topic),
    ...Object.entries(topic.indirectly_assigned_to ?? {}).map(
      ([postId, assignment]) => Assignment.fromPost({ ...assignment, postId })
    ),
  ];
}
