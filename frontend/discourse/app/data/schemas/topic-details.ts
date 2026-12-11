import type { LegacyResourceSchema } from "@warp-drive/core/types/schema/fields";
import { attrs, withDefaults } from "./helpers.ts";

// Sub-resource owned by a Topic; identity = parent topic's id. Ships embedded
// in the topic-view payload, not fetched standalone.
//
// `created_by`, `last_poster`, `participants`, `links`, `allowed_users`,
// `allowed_groups` are opaque attributes — their target models aren't migrated.
export const TopicDetailsSchema: LegacyResourceSchema = withDefaults({
  type: "topic-details",
  fields: [
    ...attrs(
      "can_edit",
      "can_move_posts",
      "can_delete",
      "can_permanently_delete",
      "can_recover",
      "can_remove_allowed_users",
      "can_invite_to",
      "can_invite_via_email",
      "can_create_post",
      "can_reply_as_new_topic",
      "can_flag_topic",
      "can_convert_topic",
      "can_review_topic",
      "can_edit_tags",
      "can_publish_page",
      "can_close_topic",
      "can_archive_topic",
      "can_split_merge_topic",
      "can_edit_staff_notes",
      "can_toggle_topic_visibility",
      "can_pin_unpin_topic",
      "can_banner_topic",
      "can_moderate_category",
      "can_remove_self_id",
      "notification_level",
      "notifications_reason_id",
      "created_by",
      "last_poster",
      "participants",
      "links",
      "allowed_users",
      "reply_direct_usernames",
      "reply_unavailable_usernames",
      "allowed_groups"
    ),
  ],
});
