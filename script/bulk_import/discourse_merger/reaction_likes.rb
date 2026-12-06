# frozen_string_literal: true

require_relative "configuration"

module BulkImport::DiscourseMerge
  module ReactionLikes
    TABLES = %w[discourse_reactions_reactions discourse_reactions_reaction_users].freeze

    SQL = <<~SQL
      SELECT r.id AS reaction_id, r.reaction_type, r.reaction_value,
             coalesce(r.reaction_users_count, 0) AS counter,
             r.post_id, t.id AS topic_id, ru.id AS membership_id,
             ru.post_id AS member_post_id, u.id AS user_id, likes.active_likes, likes.like_id
      FROM discourse_reactions_reactions r
      FULL JOIN discourse_reactions_reaction_users ru ON ru.reaction_id = r.id
      LEFT JOIN posts p ON p.id = r.post_id AND p.deleted_at IS NULL
      LEFT JOIN topics t ON t.id = p.topic_id AND t.deleted_at IS NULL
      LEFT JOIN users u ON u.id = ru.user_id
      LEFT JOIN LATERAL (
        SELECT count(*) AS active_likes, min(id) AS like_id
        FROM post_actions
        WHERE post_id = ru.post_id AND user_id = ru.user_id
          AND post_action_type_id = 2 AND deleted_at IS NULL
          AND disagreed_at IS NULL AND deferred_at IS NULL AND agreed_at IS NULL
      ) likes ON true
      ORDER BY r.id, ru.id
    SQL

    def self.capture(connection)
      classify(connection.exec(SQL).to_a)
    end

    def self.classify(rows)
      matches = []
      matched_likes = {}
      inactive = 0
      rows
        .group_by { |row| row.fetch("reaction_id") }
        .each do |id, entries|
          return nil unless id
          members = entries.select { |row| row.fetch("membership_id") }
          return nil unless entries.all? { |row| row.fetch("counter") == members.size.to_s }
          if members.empty?
            inactive += 1
            next
          end

          members.each do |row|
            unless row.fetch("reaction_type") == "0" && row.fetch("reaction_value") == "+1" &&
                     row.fetch("post_id") == row.fetch("member_post_id") &&
                     row.fetch("active_likes") == "1" &&
                     row.values_at("topic_id", "post_id", "user_id", "like_id").all?
              return nil
            end
            like_id = row.fetch("like_id")
            return nil if matched_likes[like_id]
            matched_likes[like_id] = true
            matches << row
              .slice("reaction_id", "membership_id", "topic_id", "post_id", "user_id", "like_id")
              .transform_values { |value| Integer(value) }
          end
        end
      { "inactive" => inactive, "likes" => matches }
    end

    def self.verify_scope!(evidence, source, included_topics)
      users = source.fetch("importable_user_ids").to_set
      matches =
        source
          .fetch("account_matches", [])
          .to_h { |row| row.values_at("source_user_id", "destination_user_id") }
      match_counts = matches.values.tally
      evidence
        .fetch("likes")
        .each do |entry|
          if included_topics.exclude?(entry.fetch("topic_id"))
            raise Error, "An approved +1 is on a topic that will not be imported"
          end
          user_id = entry.fetch("user_id")
          if users.exclude?(user_id)
            raise Error, "An approved +1 is from a user that will not be imported or matched"
          end
          if (destination_id = matches[user_id]) &&
               (destination_id <= 0 || match_counts.fetch(destination_id) > 1)
            raise Error, "An approved +1 is from a user with an ambiguous destination account match"
          end
        end
    end
  end
end
