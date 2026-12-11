# frozen_string_literal: true

module DiscourseAi
  module AiBot
    ForumReplyAudience =
      Data.define(
        :user_ids,
        :group_ids,
        :staff_access,
        :group_member_ids,
        :staff_member_ids,
        :fingerprint,
        :delivery_user_ids,
      ) do
        def self.find(topic_id, track_readers: false, previous: nil)
          flags =
            ActiveRecord::Base.uncached do
              Topic.has_flag_scope.where("reviewables.topic_id = topics.id").select(:id).to_sql
            end
          sql = <<~SQL
            WITH pm AS (
              SELECT
                ARRAY(SELECT user_id FROM topic_allowed_users WHERE topic_id = topics.id ORDER BY user_id) AS user_ids,
                ARRAY(SELECT group_id FROM topic_allowed_groups WHERE topic_id = topics.id ORDER BY group_id) AS group_ids,
                (subtype = :warning OR EXISTS (#{flags})) IS TRUE AS staff_access
              FROM topics
              WHERE id = :topic_id AND deleted_at IS NULL AND archetype = :archetype
            ), readers AS MATERIALIZED (
              SELECT pm.*,
                ARRAY(
                  SELECT DISTINCT user_id FROM group_users
                  WHERE :track_readers AND group_id = ANY(pm.group_ids)
                  ORDER BY user_id
                ) AS group_member_ids,
                ARRAY(
                  SELECT id FROM users WHERE :track_readers AND :admin_access AND admin
                  UNION
                  SELECT id FROM users WHERE :track_readers AND pm.staff_access AND moderator
                  ORDER BY id
                ) AS staff_member_ids
              FROM pm
            ), signed AS (
              SELECT encode(sha256(convert_to(readers::text, 'UTF8')), 'hex') AS fingerprint
              FROM readers
            )
            SELECT signed.fingerprint, changed.*
            FROM signed
            LEFT JOIN readers AS changed ON signed.fingerprint IS DISTINCT FROM :previous_fingerprint
          SQL
          row =
            DB.query(
              sql,
              topic_id:,
              archetype: Archetype.private_message,
              warning: TopicSubtype.moderator_warning,
              previous_fingerprint: previous&.fingerprint,
              track_readers:,
              admin_access: !SiteSetting.suppress_secured_categories_from_admin,
            ).first
          if row
            return previous if row.fingerprint == previous&.fingerprint

            new(
              user_ids: row.user_ids,
              group_ids: row.group_ids,
              staff_access: row.staff_access,
              group_member_ids: row.group_member_ids,
              staff_member_ids: row.staff_member_ids,
              fingerprint: row.fingerprint,
              delivery_user_ids: row.user_ids | row.group_member_ids,
            )
          end
        end

        def bounded_member_ids
          user_ids if !staff_access && group_ids.empty?
        end

        def includes_reader?(id)
          user_ids.include?(id) || group_member_ids.include?(id) || staff_member_ids.include?(id)
        end

        def subset_of?(previous)
          (!staff_access || previous.staff_access) && (user_ids - previous.user_ids).empty? &&
            (group_ids - previous.group_ids).empty? &&
            (group_member_ids - previous.group_member_ids).empty? &&
            (staff_member_ids - previous.staff_member_ids).empty?
        end
      end
  end
end
